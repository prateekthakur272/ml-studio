//! The bridge as the Flutter app uses it: through the C functions, with JSON in and out.

use std::ffi::{c_char, c_void, CStr, CString};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use mlstudio_bridge::{mls_call, mls_last_error, mls_shutdown, mls_start};
use serde_json::{json, Value};

fn log() -> &'static Mutex<Vec<Value>> {
    static LOG: OnceLock<Mutex<Vec<Value>>> = OnceLock::new();
    LOG.get_or_init(Default::default)
}

extern "C" fn collect(message: *const c_char, _user: *mut c_void) {
    let text = unsafe { CStr::from_ptr(message) }.to_str().unwrap();
    log()
        .lock()
        .unwrap()
        .push(serde_json::from_str(text).unwrap());
}

fn call(host: *mut mlstudio_bridge::Host, id: u64, command: &str, args: Value) -> Value {
    let (command, args) = (
        CString::new(command).unwrap(),
        CString::new(args.to_string()).unwrap(),
    );
    unsafe { mls_call(host, id, command.as_ptr(), args.as_ptr()) };
    let deadline = Instant::now() + Duration::from_secs(20);
    loop {
        if let Some(reply) = log()
            .lock()
            .unwrap()
            .iter()
            .find(|m| m["t"] == "reply" && m["id"] == id)
        {
            return reply.clone();
        }
        assert!(Instant::now() < deadline, "no reply to {id}");
        std::thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn commands_run_by_name_and_the_host_reports_what_happens() {
    let data = tempfile::tempdir().unwrap();
    let place = tempfile::tempdir().unwrap();
    let dir = CString::new(data.path().to_str().unwrap()).unwrap();
    let host = unsafe {
        mls_start(
            dir.as_ptr(),
            std::ptr::null(),
            collect,
            std::ptr::null_mut(),
        )
    };
    assert!(!host.is_null(), "{:?}", unsafe {
        CStr::from_ptr(mls_last_error())
    });

    // Nothing yet.
    assert_eq!(call(host, 1, "list_projects", json!({}))["ok"], json!([]));

    // Camel-case arguments, as the TypeScript UI sends them; the host makes `<location>/<name>`.
    let made = call(
        host,
        2,
        "create_project",
        json!({"name": "Faces", "location": place.path().to_str().unwrap()}),
    );
    assert_eq!(made["ok"]["name"], "Faces", "{made}");
    assert!(place.path().join("Faces/projectspec.json").is_file());
    assert_eq!(
        call(host, 3, "list_projects", json!({}))["ok"][0]["name"],
        "Faces"
    );
    assert!(
        log()
            .lock()
            .unwrap()
            .iter()
            .any(|m| m["t"] == "event" && m["name"] == "projects://changed"),
        "the host says the list changed"
    );

    // Errors keep their shape, and a bad request is told as one.
    let missing = call(host, 4, "open_project", json!({"id": "nope"}));
    assert!(missing["error"]["message"].is_string(), "{missing}");
    let bad = call(host, 5, "create_project", json!({"name": 3}));
    assert!(bad["error"]["message"]
        .as_str()
        .unwrap()
        .contains("not valid"));
    let unknown = call(host, 6, "no_such_command", json!({}));
    assert!(unknown["error"]["message"]
        .as_str()
        .unwrap()
        .contains("no_such_command"));

    // A streaming command sends its items on the call's channel before its reply.
    let project = made["ok"]["id"].as_str().unwrap().to_string();
    let terminal = call(
        host,
        7,
        "open_terminal",
        json!({"projectId": project, "rows": 24, "cols": 80}),
    );
    assert!(terminal["ok"].is_string(), "{terminal}");
    let deadline = Instant::now() + Duration::from_secs(10);
    while !log()
        .lock()
        .unwrap()
        .iter()
        .any(|m| m["t"] == "channel" && m["id"] == 7)
    {
        assert!(Instant::now() < deadline, "the terminal sent nothing");
        std::thread::sleep(Duration::from_millis(20));
    }
    let id = terminal["ok"].as_str().unwrap();
    call(host, 8, "kill_process", json!({"id": id}));

    unsafe { mls_shutdown(host) };
}

#[test]
fn the_agents_server_is_switched_on_by_a_command_and_comes_back_after_a_restart() {
    let data = tempfile::tempdir().unwrap();
    let dir = CString::new(data.path().to_str().unwrap()).unwrap();
    let start = || unsafe {
        mls_start(
            dir.as_ptr(),
            std::ptr::null(),
            collect,
            std::ptr::null_mut(),
        )
    };
    let host = start();
    assert!(!host.is_null());
    let off = call(host, 100, "mcp_status", json!({}));
    assert_eq!(
        off["ok"]["enabled"], false,
        "off until the person turns it on"
    );
    let on = call(host, 101, "mcp_set", json!({"enabled": true}));
    assert_eq!(on["ok"]["enabled"], true, "{on}");
    let url = on["ok"]["url"].as_str().unwrap().to_string();
    assert!(url.starts_with("http://127.0.0.1:"), "{url}");
    let token = on["ok"]["token"].as_str().unwrap().to_string();
    assert_eq!(token.len(), 64);
    unsafe { mls_shutdown(host) };

    // Left on: it is on again, with the same token.
    let host = start();
    let again = call(host, 102, "mcp_status", json!({}));
    assert_eq!(again["ok"]["enabled"], true, "{again}");
    assert_eq!(again["ok"]["token"], token.as_str());
    let off = call(host, 103, "mcp_set", json!({"enabled": false}));
    assert_eq!(off["ok"]["enabled"], false);
    unsafe { mls_shutdown(host) };
    let host = start();
    assert_eq!(
        call(host, 104, "mcp_status", json!({}))["ok"]["enabled"],
        false
    );
    unsafe { mls_shutdown(host) };
}
