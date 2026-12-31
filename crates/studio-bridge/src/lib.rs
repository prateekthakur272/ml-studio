//! The C interface to `studio-host`: what the Flutter app calls through `dart:ffi`.
//!
//! One callback receives everything the host says, as JSON text:
//!
//! - `{"t":"reply","id":N,"ok":<json>}` or `{"t":"reply","id":N,"error":<AppError>}`: the end of call `N`.
//! - `{"t":"channel","id":N,"item":<json>}`: one item of a streaming call `N` (terminal output, kernel output, ...).
//!   Items before the reply belong to the call; a terminal or a language server goes on sending after it, until the
//!   UI calls `mls_close_channel(host, N)`.
//! - `{"t":"event","name":"projects://changed","payload":<json>}`: the host tells the UI something happened.
//!
//! Each message is a heap string handed to the callback, which may run on any thread; the receiver owns it and gives it
//! back with `mls_free_message` (a Dart `NativeCallable.listener` runs after the callback returned, so it must be owned).
//! A call's arguments are a JSON
//! object with camelCase keys (`studio_host::api` lists the commands).

use std::collections::HashSet;
use std::ffi::{c_char, c_void, CStr, CString};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use serde_json::{json, Value};
use studio_host::{App, Platform};
use studio_mcp::Mcp;

type Callback = extern "C" fn(message: *const c_char, user: *mut c_void);

#[derive(Clone, Copy)]
struct Notify {
    callback: Callback,
    user: usize,
}

/// The calls whose streams the UI has closed (call ids are the UI's, so they are kept per host).
type Closed = Arc<Mutex<HashSet<u64>>>;

impl Notify {
    fn send(&self, message: Value) {
        if let Ok(text) = CString::new(message.to_string()) {
            (self.callback)(text.into_raw(), self.user as *mut c_void);
        }
    }
}

struct Embedder {
    notify: Notify,
    resources: Option<PathBuf>,
}

impl Platform for Embedder {
    fn emit(&self, event: &str, payload: Value) {
        self.notify
            .send(json!({"t": "event", "name": event, "payload": payload}));
    }

    fn resource_dir(&self) -> Option<PathBuf> {
        self.resources.clone()
    }
}

/// What `mls_start` returns: the running host and the runtime that drives it.
pub struct Host {
    runtime: tokio::runtime::Runtime,
    app: App,
    /// The agents' server (Model Context Protocol), which the app switches on and off.
    mcp: Mcp,
    notify: Notify,
    closed: Closed,
}

thread_local! {
    static LAST_ERROR: std::cell::RefCell<CString> = std::cell::RefCell::new(CString::default());
}

fn fail(message: impl Into<String>) -> *mut Host {
    let text = CString::new(message.into().replace('\0', " ")).unwrap_or_default();
    LAST_ERROR.with(|e| *e.borrow_mut() = text);
    std::ptr::null_mut()
}

/// Why the last `mls_start` on this thread returned null. Valid until the next call on this thread.
#[no_mangle]
pub extern "C" fn mls_last_error() -> *const c_char {
    LAST_ERROR.with(|e| e.borrow().as_ptr())
}

/// Starts the host: opens the app folder `data_dir`, and begins reporting to `callback`. `resources` (may be null)
/// is the folder with the app's bundled `runtime/` and `python/`. Returns null on failure (see `mls_last_error`).
///
/// # Safety
/// `data_dir` and `resources` are NUL-terminated text (or null for `resources`); `callback` stays valid and callable
/// from any thread until `mls_shutdown` returns.
#[no_mangle]
pub unsafe extern "C" fn mls_start(
    data_dir: *const c_char,
    resources: *const c_char,
    callback: Callback,
    user: *mut c_void,
) -> *mut Host {
    if data_dir.is_null() {
        return fail("no data folder given");
    }
    let Ok(data_dir) = CStr::from_ptr(data_dir).to_str().map(PathBuf::from) else {
        return fail("the data folder is not text");
    };
    let resources = (!resources.is_null())
        .then(|| CStr::from_ptr(resources).to_str().ok().map(PathBuf::from))
        .flatten();
    let notify = Notify {
        callback,
        user: user as usize,
    };
    let runtime = match tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .thread_name("mlstudio-host")
        .build()
    {
        Ok(runtime) => runtime,
        Err(error) => return fail(error.to_string()),
    };
    let platform = Arc::new(Embedder { notify, resources });
    match runtime.block_on(App::start(&data_dir, platform)) {
        Ok(app) => {
            let mcp = Mcp::new(app.clone(), &data_dir);
            runtime.block_on(mcp.start_if_enabled());
            Box::into_raw(Box::new(Host {
                runtime,
                app,
                mcp,
                notify,
                closed: Closed::default(),
            }))
        }
        Err(message) => fail(message),
    }
}

/// Runs command `command` with `args` (a JSON object) and answers through the callback with `id`. Returns at once.
///
/// # Safety
/// `host` is from `mls_start` and not yet shut down; `command` and `args` are NUL-terminated text.
#[no_mangle]
pub unsafe extern "C" fn mls_call(
    host: *mut Host,
    id: u64,
    command: *const c_char,
    args: *const c_char,
) {
    let host = &*host;
    let notify = host.notify;
    let command = CStr::from_ptr(command).to_string_lossy().into_owned();
    let args = CStr::from_ptr(args).to_string_lossy().into_owned();
    let app = host.app.clone();
    let mcp = host.mcp.clone();
    let closed = host.closed.clone();
    host.runtime.spawn(async move {
        let reply = run(&app, &mcp, &command, &args, id, notify, closed).await;
        notify.send(match reply {
            Ok(value) => json!({"t": "reply", "id": id, "ok": value}),
            Err(error) => json!({"t": "reply", "id": id, "error": error}),
        });
    });
}

async fn run(
    app: &App,
    mcp: &Mcp,
    command: &str,
    args: &str,
    id: u64,
    notify: Notify,
    closed: Closed,
) -> Result<Value, Value> {
    let args: Value = if args.trim().is_empty() {
        json!({})
    } else {
        serde_json::from_str(args)
            .map_err(|e| error_json(format!("The request is not valid JSON: {e}")))?
    };
    if command.starts_with("mcp_") {
        return match mcp.command(command, args).await {
            Some(Ok(value)) => Ok(value),
            Some(Err(error)) => Err(serde_json::to_value(error).unwrap_or(Value::Null)),
            None => Err(error_json(format!("There is no command named {command}."))),
        };
    }
    let sink: studio_host::api::Sink = Arc::new(move |item| {
        if closed.lock().unwrap().contains(&id) {
            return false;
        }
        notify.send(json!({"t": "channel", "id": id, "item": item}));
        true
    });
    match studio_host::api::call(app, command, args, sink).await {
        Some(Ok(value)) => Ok(value),
        Some(Err(error)) => Err(serde_json::to_value(error).unwrap_or(Value::Null)),
        None => Err(error_json(format!("There is no command named {command}."))),
    }
}

fn error_json(message: String) -> Value {
    serde_json::to_value(studio_host::deps::studio_core::AppError::invalid(message))
        .unwrap_or(Value::Null)
}

/// Stops what the host started and frees it. `host` must not be used afterwards.
///
/// # Safety
/// `host` is from `mls_start` and is shut down once.
#[no_mangle]
pub unsafe extern "C" fn mls_shutdown(host: *mut Host) {
    let host = Box::from_raw(host);
    host.runtime.block_on(host.mcp.shutdown());
    host.runtime.block_on(host.app.shutdown());
    host.runtime
        .shutdown_timeout(std::time::Duration::from_secs(2));
}

/// Frees a message the callback was given.
///
/// # Safety
/// `message` came from the callback and is freed once.
#[no_mangle]
pub unsafe extern "C" fn mls_free_message(message: *mut c_char) {
    if !message.is_null() {
        drop(CString::from_raw(message));
    }
}

/// The UI is done with the stream of call `id` of this host: the host stops sending to it (and what was sending ends).
///
/// # Safety
/// `host` is from `mls_start` and not yet shut down.
#[no_mangle]
pub unsafe extern "C" fn mls_close_channel(host: *mut Host, id: u64) {
    (*host).closed.lock().unwrap().insert(id);
}
