use std::path::Path;

use crate::*;

fn policy(work: &Path) -> Policy {
    Policy {
        work: work.to_path_buf(),
        services: true,
        local_sockets: true,
        ..Policy::default()
    }
}

#[test]
fn the_fingerprint_follows_the_policy_and_not_the_order_of_its_lists() {
    let a = Policy {
        readable: vec!["/b".into(), "/a".into(), "/a".into()],
        ..Policy::default()
    };
    let b = Policy {
        readable: vec!["/a".into(), "/b".into()],
        ..Policy::default()
    };
    assert_eq!(a.fingerprint(), b.fingerprint());
    for changed in [
        Policy {
            network: true,
            ..b.clone()
        },
        Policy {
            readable: vec!["/a".into()],
            ..b.clone()
        },
        Policy {
            writable: vec!["/w".into()],
            ..b.clone()
        },
        Policy {
            protected: vec!["/p".into()],
            ..b.clone()
        },
        Policy {
            work: "/other".into(),
            ..b.clone()
        },
    ] {
        assert_ne!(changed.fingerprint(), b.fingerprint());
    }
    assert_eq!(a.fingerprint().len(), 64);
}

#[test]
fn without_a_work_folder_nothing_is_confined_and_it_says_why() {
    let wrapped = wrap(
        "/bin/true",
        &["x".into()],
        &policy(Path::new("/no/such/folder")),
    );
    assert!(!wrapped.confined);
    assert_eq!(
        (wrapped.program.as_str(), wrapped.args.clone()),
        ("/bin/true", vec!["x".to_string()])
    );
    assert!(wrapped.note.contains("work folder"), "{}", wrapped.note);
}

#[cfg(target_os = "macos")]
mod macos {
    use std::os::unix::net::UnixListener;
    use std::path::{Path, PathBuf};
    use std::process::{Command, Output};

    use super::*;

    fn run(policy: &Policy, script: &str) -> Output {
        let wrapped = wrap("/bin/sh", &["-c".into(), script.into()], policy);
        Command::new(&wrapped.program)
            .args(&wrapped.args)
            .output()
            .unwrap()
    }

    fn ok(out: &Output) -> bool {
        out.status.success()
    }

    /// A folder inside the home folder, which the sandbox hides unless it is listed.
    fn in_home() -> tempfile::TempDir {
        let home = PathBuf::from(std::env::var("HOME").unwrap());
        tempfile::Builder::new()
            .prefix(".mlstudio-sandbox-test-")
            .tempdir_in(home)
            .unwrap()
    }

    #[test]
    fn it_writes_only_where_it_may() {
        let (work, extra, outside) = (
            tempfile::tempdir().unwrap(),
            tempfile::tempdir().unwrap(),
            tempfile::tempdir().unwrap(),
        );
        let mut p = policy(work.path());
        p.writable = vec![extra.path().to_path_buf()];
        let script = format!(
            "echo a > '{w}/a' && echo b > '{e}/b'; echo c > '{o}/c'",
            w = work.path().display(),
            e = extra.path().display(),
            o = outside.path().display()
        );
        assert!(!ok(&run(&p, &script)), "the last write is refused");
        assert!(work.path().join("a").is_file() && extra.path().join("b").is_file());
        assert!(!outside.path().join("c").exists());
        // The command really ran confined (a control that would otherwise pass trivially).
        assert!(wrap("/bin/sh", &[], &p).confined);
    }

    #[test]
    fn coreml_gets_its_own_temporary_files_and_no_others() {
        let out = Command::new("/usr/bin/getconf")
            .arg("DARWIN_USER_TEMP_DIR")
            .output()
            .unwrap();
        let temp = PathBuf::from(String::from_utf8(out.stdout).unwrap().trim());
        let work = tempfile::tempdir().unwrap();
        let id = std::process::id();
        let model = temp.join(format!("onnxruntime-test-{id}"));
        let other = temp.join(format!("another-app-{id}"));
        let touch =
            |p: &Policy, path: &Path| ok(&run(p, &format!("echo a > '{}'", path.display())));
        assert!(touch(&policy(work.path()), &model));
        assert!(!touch(&policy(work.path()), &other));
        let mut without = policy(work.path());
        without.services = false;
        std::fs::remove_file(&model).unwrap();
        assert!(!touch(&without, &model), "only for ML runtimes");
    }

    #[test]
    fn it_cannot_read_the_home_folder_except_what_is_listed() {
        let work = tempfile::tempdir().unwrap();
        let (secret, shared) = (in_home(), in_home());
        std::fs::write(secret.path().join("key"), "secret").unwrap();
        std::fs::write(shared.path().join("model"), "weights").unwrap();
        let mut p = policy(work.path());
        p.readable = vec![shared.path().to_path_buf()];
        let read = |dir: &Path, file: &str| run(&p, &format!("cat '{}/{file}'", dir.display()));
        let denied = read(secret.path(), "key");
        assert!(!ok(&denied) && denied.stdout.is_empty(), "{denied:?}");
        let allowed = read(shared.path(), "model");
        assert!(ok(&allowed) && allowed.stdout == b"weights");
        // Without any grant the shared folder is hidden as well.
        let none = run(
            &policy(work.path()),
            &format!("cat '{}/model'", shared.path().display()),
        );
        assert!(!ok(&none));
        // The system stays readable, so programs can run.
        assert!(ok(&run(&p, "/bin/ls /usr/bin > /dev/null")));
    }

    #[test]
    fn it_cannot_use_the_network_unless_allowed() {
        let work = tempfile::tempdir().unwrap();
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let connect = format!("/usr/bin/nc -z -w 2 127.0.0.1 {port}");
        assert!(
            !ok(&run(&policy(work.path()), &connect)),
            "closed by default"
        );
        let mut open = policy(work.path());
        open.network = true;
        assert!(ok(&run(&open, &connect)), "allowed when the policy says so");
    }

    #[test]
    fn loopback_lets_a_debugger_listen_and_connect_here_and_nothing_further() {
        let work = tempfile::tempdir().unwrap();
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let connect = format!("/usr/bin/nc -z -w 2 127.0.0.1 {port}");
        assert!(
            !ok(&run(&policy(work.path()), &connect)),
            "closed by default"
        );
        let mut loopback = policy(work.path());
        loopback.loopback = true;
        assert!(ok(&run(&loopback, &connect)), "this computer is reachable");
        // It can also listen on it, as a debugger does, and be reached from outside the sandbox.
        let script = "/usr/bin/python3 -I -c \"import socket; s=socket.socket(); s.bind(('127.0.0.1',0)); s.listen(1); print(s.getsockname()[1])\"";
        let out = run(&loopback, script);
        assert!(ok(&out), "{out:?}");
        assert!(
            !ok(&run(&policy(work.path()), script)),
            "and not without it"
        );
        // A real outside address is refused outright (the sandbox, not a timeout: it answers at once).
        let started = std::time::Instant::now();
        let outside = run(&loopback, "/usr/bin/nc -z -w 5 93.184.216.34 80");
        assert!(!ok(&outside));
        assert!(
            started.elapsed() < std::time::Duration::from_secs(4),
            "refused by the sandbox, not by waiting"
        );
    }

    #[test]
    fn it_can_talk_to_its_parent_over_a_unix_socket_without_the_network() {
        let work = tempfile::tempdir().unwrap();
        let path = work.path().join("s.sock");
        let _listener = UnixListener::bind(&path).unwrap();
        let connect = format!("/usr/bin/nc -U -w 2 '{}' < /dev/null", path.display());
        assert!(ok(&run(&policy(work.path()), &connect)));
        let mut closed = policy(work.path());
        closed.local_sockets = false;
        assert!(
            !ok(&run(&closed, &connect)),
            "refused when sockets are not allowed"
        );
    }

    #[test]
    fn a_protected_place_inside_a_writable_folder_stays_read_only() {
        let (work, project) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
        std::fs::create_dir_all(project.path().join(".venv")).unwrap();
        let mut p = policy(work.path());
        p.writable = vec![project.path().to_path_buf()];
        p.protected = vec![project.path().join(".venv")];
        let dir = project.path().display();
        assert!(ok(&run(&p, &format!("echo x > '{dir}/data.txt'"))));
        assert!(!ok(&run(&p, &format!("echo x > '{dir}/.venv/bin'"))));
        assert!(!project.path().join(".venv/bin").exists());
    }

    #[test]
    fn a_confined_process_cannot_confine_its_child_again_which_is_why_children_inherit() {
        let work = tempfile::tempdir().unwrap();
        let inner = "/usr/bin/sandbox-exec -p '(version 1)(allow default)' /usr/bin/true";
        assert!(
            !ok(&run(&policy(work.path()), inner)),
            "macOS refuses a second sandbox"
        );
        assert_eq!(ENV_MARKER, "MLSTUDIO_CONFINED");
    }

    #[test]
    fn what_it_is_given_may_be_a_single_file() {
        let work = tempfile::tempdir().unwrap();
        let (dir, other) = (in_home(), in_home());
        std::fs::write(dir.path().join("a.onnx"), "A").unwrap();
        std::fs::write(dir.path().join("b.onnx"), "B").unwrap();
        std::fs::write(other.path().join("c"), "C").unwrap();
        let mut p = policy(work.path());
        p.readable = vec![dir.path().join("a.onnx")];
        assert!(ok(&run(
            &p,
            &format!("cat '{}/a.onnx'", dir.path().display())
        )));
        assert!(
            !ok(&run(&p, &format!("cat '{}/b.onnx'", dir.path().display()))),
            "its neighbour is still hidden"
        );
        assert!(!ok(&run(
            &p,
            &format!("cat '{}/c'", other.path().display())
        )));
    }
}
