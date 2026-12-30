use std::path::Path;

use serde_json::json;

use std::collections::BTreeMap;
use std::path::PathBuf;

use crate::*;

const FULL: &str = r#"{
  "version": 1,
  "name": "Faces",
  "python": { "interpreter": ".venv/bin/python" },
  "sandbox": { "network": true, "readable": ["data", "/opt/shared"] }
}"#;

#[test]
fn a_full_manifest_is_read() {
    let m = parse(FULL).unwrap();
    assert_eq!(m.name, "Faces");
    assert!(m.sandbox.as_ref().unwrap().network);
    assert_eq!(
        m.sandbox.as_ref().unwrap().readable,
        vec!["data", "/opt/shared"]
    );
    assert_eq!(
        m.interpreter(Path::new("/p")).unwrap(),
        Path::new("/p/.venv/bin/python")
    );
}

#[test]
fn only_name_and_version_are_needed() {
    let m = parse("{\"version\": 1, \"name\": \"x\"}").unwrap();
    assert!(m.python.is_none() && m.sandbox.is_none());
    assert!(m.interpreter(Path::new("/p")).is_none());
}

#[test]
fn a_typo_is_an_error_with_its_line_not_a_silent_default() {
    let e =
        parse("{\n  \"version\": 1,\n  \"name\": \"x\",\n  \"sandbox\": { \"netwrok\": true }\n}")
            .unwrap_err();
    assert!(e.message.contains("netwrok"), "{e}");
    assert_eq!(e.line, Some(4));
    assert!(e.to_string().starts_with("line 4"), "{e}");
    let top =
        parse("{\n  \"version\": 1,\n  \"name\": \"x\",\n  \"flavour\": \"odd\"\n}").unwrap_err();
    assert!(top.message.contains("flavour"), "{top}");
}

#[test]
fn wrong_types_and_bad_json_say_where() {
    let e = parse(
        "{\n  \"version\": 1,\n  \"name\": \"x\",\n  \"sandbox\": { \"network\": \"maybe\" }\n}",
    )
    .unwrap_err();
    assert_eq!(e.line, Some(4), "{e}");
    let broken = parse("{\n  \"version\": 1,\n  \"name\": [unclosed\n}").unwrap_err();
    assert!(broken.line.is_some(), "{broken}");
    assert!(parse("").is_err());
    assert!(parse("[1, 2]").is_err());
}

#[test]
fn values_are_checked() {
    for (text, part) in [
        ("{\"version\": 2, \"name\": \"x\"}", "version"),
        ("{\"version\": 1, \"name\": \"\"}", "name"),
        (
            "{\"version\": 1, \"name\": \"x\", \"python\": {\"interpreter\": \"\"}}",
            "interpreter",
        ),
        (
            "{\"version\": 1, \"name\": \"x\", \"sandbox\": {\"readable\": [\"\"]}}",
            "readable",
        ),
        // The datasets are under `mounts` now: naming them at the top is an unknown key, said with its line.
        (
            "{\"version\": 1, \"name\": \"x\", \"datasets\": {\"d\": \"data\"}}",
            "datasets",
        ),
    ] {
        let e = parse(text).unwrap_err();
        assert!(e.message.contains(part), "{text:?} -> {e}");
    }
}

#[test]
fn what_is_written_reads_back_the_same() {
    let mut m = Manifest::new("Round trip");
    m.sandbox = Some(SandboxSection {
        network: false,
        readable: vec!["data".into()],
    });
    m.artifacts = Some(ArtifactsSection {
        models: vec!["artifacts/models/net.onnx".into()],
        weights: vec![],
    });
    let text = to_json(&m);
    assert!(
        text.starts_with("{\n  \"version\": 1,\n  \"name\": \"Round trip\""),
        "{text}"
    );
    assert!(
        !text.contains("null") && !text.contains("weights"),
        "what is unset is left out:\n{text}"
    );
    assert_eq!(parse(&text).unwrap(), m);
}

#[test]
fn create_never_replaces_a_manifest_and_load_tells_missing_from_broken() {
    let dir = tempfile::tempdir().unwrap();
    assert_eq!(load(dir.path()).unwrap(), None);
    assert!(create(dir.path(), &Manifest::new("first")).unwrap());
    let mine = "{ \"version\": 1, \"name\": \"mine\" }";
    std::fs::write(dir.path().join(FILE), mine).unwrap();
    assert!(!create(dir.path(), &Manifest::new("second")).unwrap());
    assert_eq!(
        std::fs::read_to_string(dir.path().join(FILE)).unwrap(),
        mine
    );
    assert_eq!(load(dir.path()).unwrap().unwrap().name, "mine");
    std::fs::write(
        dir.path().join(FILE),
        "{ \"version\": 1, \"name\": \"x\", \"bad\": 1 }",
    )
    .unwrap();
    assert!(load(dir.path()).unwrap_err().message.contains("bad"));
}

#[test]
fn paths_are_relative_to_the_project_and_folded() {
    let root = Path::new("/home/me/proj");
    assert_eq!(
        resolve(root, "data/faces"),
        Path::new("/home/me/proj/data/faces")
    );
    assert_eq!(
        resolve(root, "./data/../data/faces"),
        Path::new("/home/me/proj/data/faces")
    );
    assert_eq!(resolve(root, "../shared"), Path::new("/home/me/shared"));
    assert_eq!(resolve(root, "/abs/x"), Path::new("/abs/x"));
}

/// Windows writes full paths with `\\`; the tests compare them with `/`.
fn slashes(path: &str) -> String {
    path.replace('\\', "/")
}

#[test]
fn a_steps_dataset_name_and_paths_become_full_paths_and_other_keys_are_untouched() {
    let root = Path::new("/p");
    let datasets = BTreeMap::from([("faces".to_string(), PathBuf::from("/mnt/data/faces"))]);
    let train = resolve_config(
        "train",
        &json!({"dataset": "faces", "model": "resnet18", "weights": "w/init.pth", "epochs": 3}),
        root,
        &datasets,
    );
    assert_eq!(train["dataset"], "/mnt/data/faces");
    assert_eq!(slashes(train["weights"].as_str().unwrap()), "/p/w/init.pth");
    assert_eq!(
        train["model"], "resnet18",
        "for a training, model is an architecture"
    );
    assert_eq!(train["epochs"], 3);
    let eval = resolve_config(
        "evaluate",
        &json!({"model": "models/m.onnx", "dataset": "data/other"}),
        root,
        &datasets,
    );
    assert_eq!(
        (
            slashes(eval["model"].as_str().unwrap()).as_str(),
            slashes(eval["dataset"].as_str().unwrap()).as_str()
        ),
        ("/p/models/m.onnx", "/p/data/other")
    );
    let chained = resolve_config(
        "evaluate",
        &json!({"model": {"from": "train"}, "dataset": "faces"}),
        root,
        &datasets,
    );
    assert_eq!(chained["model"], json!({"from": "train"}));
    assert_eq!(chained["dataset"], "/mnt/data/faces");
    let convert = resolve_config(
        "convert",
        &json!({"source": "models/m.pt"}),
        root,
        &datasets,
    );
    assert_eq!(convert["source"], "/p/models/m.pt");
    // No names mounted: a name is just a relative path, a full path stays.
    let none = BTreeMap::new();
    assert_eq!(
        resolve_config("train", &json!({"dataset": "faces"}), root, &none)["dataset"],
        "/p/faces"
    );
    assert_eq!(
        resolve_config("train", &json!({"dataset": "/abs"}), root, &none)["dataset"],
        "/abs"
    );
}

#[test]
fn a_manifest_that_only_names_things_asks_for_nothing() {
    let m = parse("{\"version\": 1, \"name\": \"x\", \"sandbox\": {\"network\": false}}").unwrap();
    assert!(m.grants().is_empty());
    assert!(Manifest::new("x").grants().is_empty());
}

#[test]
fn each_kind_of_request_is_a_grant() {
    let net = parse("{\"version\": 1, \"name\": \"x\", \"sandbox\": {\"network\": true}}")
        .unwrap()
        .grants();
    assert!(!net.is_empty() && net.network);
    let read = parse(
        "{\"version\": 1, \"name\": \"x\", \"sandbox\": {\"readable\": [\"b\", \"a\", \"a\"]}}",
    )
    .unwrap()
    .grants();
    assert_eq!(read.readable, vec!["a", "b"], "sorted, once each");
    let py =
        parse("{\"version\": 1, \"name\": \"x\", \"python\": {\"interpreter\": \"bin/run.sh\"}}")
            .unwrap()
            .grants();
    assert_eq!(py.interpreter.as_deref(), Some("bin/run.sh"));
    assert!(!py.is_empty());
}

#[test]
fn the_fingerprint_changes_with_anything_asked_and_with_nothing_else() {
    let base =
        parse("{\"version\": 1, \"name\": \"x\", \"sandbox\": {\"network\": true, \"readable\": [\"a\", \"b\"]}}").unwrap();
    let same = parse(
        "{\"version\": 1, \"name\": \"other name\", \"sandbox\": {\"readable\": [\"b\", \"a\"], \"network\": true}}",
    )
    .unwrap();
    assert_eq!(
        base.grants().fingerprint(),
        same.grants().fingerprint(),
        "name, comments and order do not matter"
    );
    for other in [
        "{\"version\": 1, \"name\": \"x\", \"sandbox\": {\"network\": false, \"readable\": [\"a\", \"b\"]}}",
        "{\"version\": 1, \"name\": \"x\", \"sandbox\": {\"network\": true, \"readable\": [\"a\", \"b\", \"c\"]}}",
        "{\"version\": 1, \"name\": \"x\", \"sandbox\": {\"network\": true, \"readable\": [\"a\", \"b\"]}, \"python\": {\"interpreter\": \"x\"}}",
        "{\"version\": 1, \"name\": \"x\", \"sandbox\": {\"network\": true, \"readable\": [\"a\", \"bb\"]}}",
    ] {
        assert_ne!(base.grants().fingerprint(), parse(other).unwrap().grants().fingerprint(), "{other}");
    }
    assert_eq!(base.grants().fingerprint().len(), 64);
}

#[test]
fn a_project_name_becomes_a_safe_folder_name() {
    assert_eq!(folder_name("Faces").unwrap(), "Faces");
    assert_eq!(folder_name("  My Faces 2  ").unwrap(), "My Faces 2");
    assert_eq!(
        folder_name("a/b\\c:d*e?f\"g<h>i|j").unwrap(),
        "a-b-c-d-e-f-g-h-i-j"
    );
    assert_eq!(folder_name("..hidden..").unwrap(), "hidden");
    assert_eq!(folder_name("cats & dogs").unwrap(), "cats & dogs");
    assert_eq!(folder_name("con").unwrap(), "con_");
    assert_eq!(folder_name("名前").unwrap(), "名前");
    assert_eq!(folder_name(&"x".repeat(150)).unwrap().len(), 100);
    for bad in ["", "   ", "...", "///", "-"] {
        assert!(folder_name(bad).is_err(), "{bad:?}");
    }
    assert_eq!(folder_name("../../etc").unwrap(), "etc");
    assert_eq!(
        folder_name("a/../b").unwrap(),
        "a-..-b",
        "one safe component, not a path"
    );
}

#[test]
fn init_makes_the_folder_and_starts_the_project_in_it() {
    let dir = tempfile::tempdir().unwrap();
    let root = init(dir.path(), "Face Finder").unwrap();
    assert_eq!(root, dir.path().join("Face Finder"));
    assert_eq!(load(&root).unwrap().unwrap().name, "Face Finder");
    assert!(root.join("workflows").is_dir());
    let ignore = std::fs::read_to_string(root.join(".gitignore")).unwrap();
    assert!(ignore.contains(".venv/") && !ignore.contains("runs/"));
    assert!(
        !ignore.contains(".mlstudio"),
        "the project's configuration is kept; what this machine remembers about it is not shared"
    );
}

#[test]
fn init_never_mixes_with_what_is_already_there() {
    let dir = tempfile::tempdir().unwrap();
    let taken = dir.path().join("Faces");
    std::fs::create_dir_all(&taken).unwrap();
    std::fs::write(taken.join("mine.txt"), "keep me").unwrap();
    let e = init(dir.path(), "Faces").unwrap_err();
    assert!(e.message.contains("not an empty folder"), "{e}");
    assert_eq!(
        std::fs::read_to_string(taken.join("mine.txt")).unwrap(),
        "keep me"
    );
    assert!(!taken.join(FILE).exists());
    // A file with the name.
    std::fs::write(dir.path().join("Plain"), "x").unwrap();
    assert!(init(dir.path(), "Plain").is_err());
    // An empty folder is used.
    let empty = dir.path().join("Empty");
    std::fs::create_dir_all(&empty).unwrap();
    assert_eq!(init(dir.path(), "Empty").unwrap(), empty);
    assert!(empty.join(FILE).is_file());
    // The same name twice: the second finds a project there.
    assert!(init(dir.path(), "Empty").is_err());
}

#[test]
fn init_needs_a_real_location_and_a_usable_name() {
    let dir = tempfile::tempdir().unwrap();
    assert!(
        init(&dir.path().join("no/such/place"), "x")
            .unwrap_err()
            .message
            .contains("does not exist")
            || init(&dir.path().join("no/such/place"), "x").is_err()
    );
    assert!(!dir.path().join("no").exists(), "no parents are invented");
    assert!(init(Path::new("relative/dir"), "x")
        .unwrap_err()
        .message
        .contains("full path"));
    assert!(init(dir.path(), "///").is_err());
    assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 0);
}

#[test]
fn a_name_that_tries_to_leave_the_location_stays_inside_it() {
    let dir = tempfile::tempdir().unwrap();
    let root = init(dir.path(), "../escape").unwrap();
    assert_eq!(root.parent().unwrap(), dir.path(), "{root:?}");
    assert!(root.starts_with(dir.path()));
}

#[test]
fn a_mount_outside_the_project_is_a_request_to_read_it_and_one_inside_is_not() {
    let spec = Manifest::new("x");
    let inside = mounts::Mounts {
        datasets: BTreeMap::from([("a".into(), "data/a".into()), ("b".into(), "./b".into())]),
        directories: BTreeMap::new(),
    };
    assert!(
        grants_of(Some(&spec), &inside).is_empty(),
        "named, inside the project: nothing asked"
    );
    let outside = mounts::Mounts {
        datasets: BTreeMap::from([
            ("a".into(), "/mnt/faces".into()),
            ("b".into(), "../shared/cars".into()),
            ("c".into(), "data/c".into()),
        ]),
        directories: BTreeMap::from([("samples".into(), "/home/me/samples".into())]),
    };
    let g = grants_of(Some(&spec), &outside);
    assert_eq!(g.datasets, vec!["../shared/cars", "/mnt/faces"]);
    assert_eq!(g.directories, vec!["/home/me/samples"]);
    assert!(!g.is_empty());
    assert_ne!(
        g.fingerprint(),
        grants_of(Some(&spec), &inside).fingerprint()
    );
    // Another place, or the same place as a directory instead of a dataset, is another request.
    let moved = mounts::Mounts {
        datasets: BTreeMap::from([("a".into(), "/mnt/other".into())]),
        directories: BTreeMap::new(),
    };
    assert_ne!(
        grants_of(Some(&spec), &moved).fingerprint(),
        g.fingerprint()
    );
    let as_directory = mounts::Mounts {
        datasets: BTreeMap::new(),
        directories: BTreeMap::from([("a".into(), "/mnt/other".into())]),
    };
    assert_ne!(
        grants_of(Some(&spec), &moved).fingerprint(),
        grants_of(Some(&spec), &as_directory).fingerprint()
    );
    assert!(
        leaves_the_project("/abs")
            && leaves_the_project("a/../../b")
            && !leaves_the_project("a/b/c")
    );
}

#[test]
fn mounts_are_read_from_the_spec_named_resolved_and_checked() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    assert_eq!(
        mounts::load(root).unwrap(),
        mounts::Mounts::default(),
        "no project file: nothing mounted"
    );
    let spec = |mounts: serde_json::Value| {
        std::fs::write(
            root.join(FILE),
            json!({"version": 1, "name": "x", "mounts": mounts}).to_string(),
        )
        .unwrap();
    };
    spec(json!({
        "datasets": [
            "/data/coco", "data/local", "../shared",
            {"name": "faces", "path": "/data/some-faces-v2"}, "/other/coco"
        ],
        "dir": ["/home/me/samples"]
    }));
    let found = mounts::load(root).unwrap();
    // A name is the folder's name unless the entry gives one; a second folder of the same name is numbered in list order.
    assert_eq!(
        found.datasets.keys().cloned().collect::<Vec<_>>(),
        ["coco", "coco-2", "faces", "local", "shared"]
    );
    assert_eq!(found.datasets["coco-2"], "/other/coco");
    assert_eq!(found.datasets["faces"], "/data/some-faces-v2");
    assert_eq!(found.directories["samples"], "/home/me/samples");
    let paths = found.dataset_paths(Path::new("/home/me/p"));
    assert_eq!(paths["local"], Path::new("/home/me/p/data/local"));
    assert_eq!(paths["shared"], Path::new("/home/me/shared"));
    for (mounts, part) in [
        (
            json!({"datasets": [{"name": "bad name", "path": "a"}]}),
            "1 to 40",
        ),
        (json!({"datasets": [""]}), "needs a path"),
        (
            json!({"datasets": [{"name": "a", "path": "x"}, {"name": "a", "path": "y"}]}),
            "used twice",
        ),
        (
            json!({"datasets": [{"name": "a"}]}),
            "a `name` and a `path`",
        ),
        (json!({"datasetz": ["a"]}), "datasetz"),
        (
            json!({"dir": [{"name": "x/y", "path": "a"}]}),
            "directory name",
        ),
    ] {
        spec(mounts.clone());
        let e = load(root).unwrap_err();
        assert!(e.message.contains(part), "{mounts} -> {e}");
    }
}

#[test]
fn what_the_app_writes_reads_back_with_the_same_names_and_the_rest_of_the_file_stays() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    // A folder with no project file gets one, named by the folder.
    mounts::write_datasets(
        root,
        &BTreeMap::from([("coco".to_string(), "/data/coco".to_string())]),
    )
    .unwrap();
    assert!(load(root).unwrap().is_some());
    let spec = update(root, |m| m.description = Some("keep me".into())).unwrap();
    assert_eq!(spec.description.as_deref(), Some("keep me"));
    let datasets = BTreeMap::from([
        ("coco".to_string(), "/data/coco".to_string()),
        ("faces".to_string(), "/data/v2".to_string()), // a name that is not its folder's
        ("coco-2".to_string(), "/other/coco".to_string()),
    ]);
    mounts::write_datasets(root, &datasets).unwrap();
    mounts::write_directories(
        root,
        &BTreeMap::from([("s".to_string(), "samples".to_string())]),
    )
    .unwrap();
    let again = mounts::load(root).unwrap();
    assert_eq!(again.datasets, datasets);
    assert_eq!(again.directories["s"], "samples");
    let text = std::fs::read_to_string(root.join(FILE)).unwrap();
    assert!(
        text.contains("\"/data/coco\","),
        "a path alone when the name is its folder's:\n{text}"
    );
    assert!(text.contains("\"name\": \"faces\""), "{text}");
    assert_eq!(
        load(root).unwrap().unwrap().description.as_deref(),
        Some("keep me")
    );
    // Taking them all away leaves no empty section.
    mounts::write_datasets(root, &BTreeMap::new()).unwrap();
    mounts::write_directories(root, &BTreeMap::new()).unwrap();
    assert!(!std::fs::read_to_string(root.join(FILE))
        .unwrap()
        .contains("mounts"));
    assert!(!root.join(format!(".{FILE}.part")).exists());
}

#[test]
fn a_new_project_has_the_spec_and_the_artifact_folders() {
    let dir = tempfile::tempdir().unwrap();
    let root = init(dir.path(), "Faces").unwrap();
    for file in ["projectspec.json", ".gitignore"] {
        assert!(root.join(file).is_file(), "{file}");
    }
    for folder in [
        "artifacts/models",
        "artifacts/weights",
        "workflows/presets/train",
        "workflows/presets/evaluate",
        "workflows/presets/convert",
        "notebooks",
    ] {
        assert!(root.join(folder).is_dir(), "{folder}");
    }
    assert!(!root.join("mounts").exists(), "mounts are in the spec");
    assert_eq!(load(&root).unwrap().unwrap().name, "Faces");
    assert_eq!(mounts::load(&root).unwrap(), mounts::Mounts::default());
}

#[test]
fn a_spec_holds_the_projects_preferences_and_python_version() {
    let m = parse(
        "{\"version\": 1, \"name\": \"Faces\", \"description\": \"Finds faces\", \"python\": {\"version\": \"3.11\"}, \"preferences\": {\"default_format\": \"safetensors\", \"show_warnings\": false, \"auto_fit_on_open\": true, \"copy_external_data\": true}}",
    )
    .unwrap();
    assert_eq!(m.description.as_deref(), Some("Finds faces"));
    assert_eq!(m.python.unwrap().version.as_deref(), Some("3.11"));
    let prefs = m.preferences.unwrap();
    assert_eq!(prefs.default_format.as_deref(), Some("safetensors"));
    assert_eq!(
        (
            prefs.show_warnings,
            prefs.auto_fit_on_open,
            prefs.copy_external_data
        ),
        (Some(false), Some(true), Some(true))
    );
}

#[test]
fn preferences_are_checked_and_never_ask_for_approval() {
    for bad in [
        "{\"version\": 1, \"name\": \"x\", \"python\": {\"version\": \"2.7\"}}",
        "{\"version\": 1, \"name\": \"x\", \"python\": {\"version\": \"3.\"}}",
        "{\"version\": 1, \"name\": \"x\", \"python\": {\"version\": \"3.12.1\"}}",
        "{\"version\": 1, \"name\": \"x\", \"preferences\": {\"default_format\": \"on nx\"}}",
        "{\"version\": 1, \"name\": \"x\", \"preferences\": {\"unknown_option\": 1}}",
        "{\"version\": 1, \"name\": \"x\", \"description\": \"two\\nlines\"}",
    ] {
        assert!(parse(bad).is_err(), "{bad}");
    }
    let plain = parse("{\"version\": 1, \"name\": \"x\"}").unwrap();
    let with = parse("{\"version\": 1, \"name\": \"x\", \"description\": \"d\", \"python\": {\"version\": \"3.11\"}, \"preferences\": {\"show_warnings\": false}}").unwrap();
    assert_eq!(
        plain.grants().fingerprint(),
        with.grants().fingerprint(),
        "preferences are not a request: changing them is nothing to approve"
    );
}

#[test]
fn the_app_changes_only_what_it_is_asked_to_and_writes_whole_or_nothing() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    std::fs::write(
        root.join(FILE),
        "{\"version\": 1, \"name\": \"Faces\", \"sandbox\": {\"network\": true, \"readable\": [\"/data\"]}}",
    )
    .unwrap();
    let before = load(root).unwrap().unwrap().grants();
    let saved = update(root, |m| {
        m.description = Some("Finds faces".into());
        m.python = Some(PythonSection {
            version: Some("3.11".into()),
            interpreter: None,
        });
        m.preferences = Some(Preferences {
            default_format: Some("onnx".into()),
            show_warnings: Some(false),
            ..Default::default()
        });
    })
    .unwrap();
    let again = load(root).unwrap().unwrap();
    assert_eq!(again, saved);
    assert_eq!(
        again.grants(),
        before,
        "what the project asks for did not change"
    );
    assert!(!root.join(format!(".{FILE}.part")).exists());
    // Something that is not a valid file is refused and the file is as it was.
    let text = std::fs::read_to_string(root.join(FILE)).unwrap();
    assert!(update(root, |m| m.description = Some("a\nb".into())).is_err());
    assert_eq!(std::fs::read_to_string(root.join(FILE)).unwrap(), text);
    // A project with no file, or one that cannot be read, is not given one by a guess.
    let empty = tempfile::tempdir().unwrap();
    assert!(update(empty.path(), |_| {}).is_err());
    std::fs::write(empty.path().join(FILE), "{ nope").unwrap();
    assert!(update(empty.path(), |m| m.description = Some("x".into())).is_err());
    assert_eq!(
        std::fs::read_to_string(empty.path().join(FILE)).unwrap(),
        "{ nope"
    );
}
