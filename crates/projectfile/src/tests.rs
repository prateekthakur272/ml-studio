use std::path::Path;

use serde_json::json;

use std::collections::BTreeMap;
use std::path::PathBuf;

use crate::*;

const FULL: &str = "\
version: 1
name: Faces
python:
  interpreter: .venv/bin/python
sandbox:
  network: true
  readable: [data, /opt/shared]
datasets:
  faces: data/faces
  other: ../shared/other
";

#[test]
fn a_full_manifest_is_read() {
    let m = parse(FULL).unwrap();
    assert_eq!(m.name, "Faces");
    assert!(m.sandbox.as_ref().unwrap().network);
    assert_eq!(
        m.sandbox.as_ref().unwrap().readable,
        vec!["data", "/opt/shared"]
    );
    assert_eq!(m.datasets["faces"], "data/faces");
    assert_eq!(
        m.interpreter(Path::new("/p")).unwrap(),
        Path::new("/p/.venv/bin/python")
    );
}

#[test]
fn only_name_and_version_are_needed() {
    let m = parse("version: 1\nname: x\n").unwrap();
    assert!(m.python.is_none() && m.sandbox.is_none() && m.datasets.is_empty());
    assert!(m.interpreter(Path::new("/p")).is_none());
}

#[test]
fn a_typo_is_an_error_with_its_line_not_a_silent_default() {
    let e = parse("version: 1\nname: x\nsandbox:\n  netwrok: true\n").unwrap_err();
    assert!(e.message.contains("netwrok"), "{e}");
    assert_eq!(e.line, Some(4));
    assert!(e.to_string().starts_with("line 4"), "{e}");
    let top = parse("version: 1\nname: x\nflavour: odd\n").unwrap_err();
    assert!(
        top.message.contains("flavour") && top.line == Some(3),
        "{top}"
    );
}

#[test]
fn wrong_types_and_bad_yaml_say_where() {
    let e = parse("version: 1\nname: x\nsandbox:\n  network: maybe\n").unwrap_err();
    assert_eq!(e.line, Some(4), "{e}");
    let broken = parse("version: 1\nname: [unclosed\n").unwrap_err();
    assert!(broken.line.is_some(), "{broken}");
    assert!(parse("").is_err());
    assert!(parse("- a\n- b\n").is_err());
}

#[test]
fn values_are_checked() {
    for (text, part) in [
        ("version: 2\nname: x\n", "version"),
        ("version: 1\nname: ''\n", "name"),
        (
            "version: 1\nname: x\npython:\n  interpreter: ''\n",
            "interpreter",
        ),
        (
            "version: 1\nname: x\nsandbox:\n  readable: ['']\n",
            "readable",
        ),
        (
            "version: 1\nname: x\ndatasets:\n  'bad name': a\n",
            "dataset name",
        ),
        ("version: 1\nname: x\ndatasets:\n  ok: ''\n", "needs a path"),
    ] {
        let e = parse(text).unwrap_err();
        assert!(e.message.contains(part), "{text:?} -> {e}");
    }
}

#[test]
fn what_is_written_reads_back_the_same() {
    let mut m = Manifest::new("Round trip");
    m.datasets.insert("d".into(), "data/d".into());
    m.sandbox = Some(SandboxSection {
        network: false,
        readable: vec!["data".into()],
    });
    let text = to_yaml(&m);
    assert!(text.starts_with("# "));
    assert_eq!(parse(&text).unwrap(), m);
}

#[test]
fn create_never_replaces_a_manifest_and_load_tells_missing_from_broken() {
    let dir = tempfile::tempdir().unwrap();
    assert_eq!(load(dir.path()).unwrap(), None);
    assert!(create(dir.path(), &Manifest::new("first")).unwrap());
    let mine = "version: 1\nname: mine  # my comment\n";
    std::fs::write(dir.path().join(FILE), mine).unwrap();
    assert!(!create(dir.path(), &Manifest::new("second")).unwrap());
    assert_eq!(
        std::fs::read_to_string(dir.path().join(FILE)).unwrap(),
        mine,
        "comments survive"
    );
    assert_eq!(load(dir.path()).unwrap().unwrap().name, "mine");
    std::fs::write(dir.path().join(FILE), "version: 1\nname: x\nbad: 1\n").unwrap();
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
    assert_eq!(train["weights"], "/p/w/init.pth");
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
        (eval["model"].as_str(), eval["dataset"].as_str()),
        (Some("/p/models/m.onnx"), Some("/p/data/other"))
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
    let m =
        parse("version: 1\nname: x\ndatasets:\n  d: data\nsandbox:\n  network: false\n").unwrap();
    assert!(m.grants().is_empty());
    assert!(Manifest::new("x").grants().is_empty());
}

#[test]
fn each_kind_of_request_is_a_grant() {
    let net = parse("version: 1\nname: x\nsandbox:\n  network: true\n")
        .unwrap()
        .grants();
    assert!(!net.is_empty() && net.network);
    let read = parse("version: 1\nname: x\nsandbox:\n  readable: [b, a, a]\n")
        .unwrap()
        .grants();
    assert_eq!(read.readable, vec!["a", "b"], "sorted, once each");
    let py = parse("version: 1\nname: x\npython:\n  interpreter: bin/run.sh\n")
        .unwrap()
        .grants();
    assert_eq!(py.interpreter.as_deref(), Some("bin/run.sh"));
    assert!(!py.is_empty());
}

#[test]
fn the_fingerprint_changes_with_anything_asked_and_with_nothing_else() {
    let base =
        parse("version: 1\nname: x\nsandbox:\n  network: true\n  readable: [a, b]\n").unwrap();
    let same = parse("# comment\nversion: 1\nname: other name\ndatasets:\n  d: data\nsandbox:\n  readable: [b, a]\n  network: true\n").unwrap();
    assert_eq!(
        base.grants().fingerprint(),
        same.grants().fingerprint(),
        "name, datasets, comments and order do not matter"
    );
    for other in [
        "version: 1\nname: x\nsandbox:\n  network: false\n  readable: [a, b]\n",
        "version: 1\nname: x\nsandbox:\n  network: true\n  readable: [a, b, c]\n",
        "version: 1\nname: x\nsandbox:\n  network: true\n  readable: [a, b]\npython:\n  interpreter: x\n",
        "version: 1\nname: x\nsandbox:\n  network: true\n  readable: [a, bb]\n",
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
    assert!(ignore.contains(".venv/") && ignore.contains("runs/"));
    assert!(
        !ignore.contains(".mlstudio"),
        ".mlstudio holds only configuration, which is kept"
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
fn a_dataset_outside_the_project_is_a_request_to_read_it_and_one_inside_is_not() {
    let inside = parse("version: 1\nname: x\ndatasets:\n  a: data/a\n  b: ./b\n").unwrap();
    assert!(
        inside.grants().is_empty(),
        "named, inside the project: nothing asked"
    );
    let outside = parse(
        "version: 1\nname: x\ndatasets:\n  a: /mnt/faces\n  b: ../shared/cars\n  c: data/c\n",
    )
    .unwrap();
    let g = outside.grants();
    assert_eq!(g.datasets, vec!["../shared/cars", "/mnt/faces"]);
    assert!(!g.is_empty());
    assert_ne!(g.fingerprint(), inside.grants().fingerprint());
    // Another place is another request.
    let moved =
        parse("version: 1\nname: x\ndatasets:\n  a: /mnt/other\n  b: ../shared/cars\n").unwrap();
    assert_ne!(moved.grants().fingerprint(), g.fingerprint());
    assert!(
        leaves_the_project("/abs")
            && leaves_the_project("a/../../b")
            && !leaves_the_project("a/b/c")
    );
}

#[test]
fn declared_datasets_are_resolved_against_the_project() {
    let m = parse("version: 1\nname: x\ndatasets:\n  a: data/a\n  b: /mnt/b\n  c: ../c\n").unwrap();
    let found = m.declared_datasets(Path::new("/home/me/p"));
    assert_eq!(found["a"], Path::new("/home/me/p/data/a"));
    assert_eq!(found["b"], Path::new("/mnt/b"));
    assert_eq!(found["c"], Path::new("/home/me/c"));
}
