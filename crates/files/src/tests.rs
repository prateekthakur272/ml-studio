use std::sync::atomic::AtomicBool;
use std::sync::mpsc;
use std::time::Duration;

use crate::*;

fn project() -> (tempfile::TempDir, Workspace) {
    let dir = tempfile::tempdir().unwrap();
    let ws = Workspace::new(dir.path()).unwrap();
    (dir, ws)
}

fn put(dir: &tempfile::TempDir, rel: &str, text: &str) {
    let p = dir.path().join(rel);
    std::fs::create_dir_all(p.parent().unwrap()).unwrap();
    std::fs::write(p, text).unwrap();
}

// -- paths cannot leave the project -------------------------------------------------

#[test]
fn paths_cannot_leave_the_project() {
    let (_d, ws) = project();
    for bad in [
        "../x",
        "a/../../x",
        "/etc/passwd",
        "\\windows",
        "a/\0b",
        "..",
        "a/..",
    ] {
        assert!(
            matches!(ws.resolve(bad), Err(FilesError::Invalid(_))),
            "{bad:?}"
        );
    }
    assert!(ws.resolve("a/b/c.py").is_ok());
    assert!(ws.resolve("./a/./b").is_ok());
    assert!(ws.resolve("").is_ok(), "the project folder itself");
}

#[cfg(unix)]
#[test]
fn a_link_that_points_outside_is_not_followed() {
    let (d, ws) = project();
    let outside = tempfile::tempdir().unwrap();
    std::fs::write(outside.path().join("secret.txt"), "secret").unwrap();
    std::os::unix::fs::symlink(outside.path(), d.path().join("escape")).unwrap();
    std::os::unix::fs::symlink(outside.path().join("secret.txt"), d.path().join("link.txt"))
        .unwrap();
    assert!(matches!(
        ws.read("escape/secret.txt"),
        Err(FilesError::Invalid(_))
    ));
    assert!(matches!(ws.read("link.txt"), Err(FilesError::Invalid(_))));
    assert!(matches!(
        ws.write("escape/new.txt", "x", None),
        Err(FilesError::Invalid(_))
    ));
    assert!(matches!(ws.list("escape"), Err(FilesError::Invalid(_))));
    assert!(!outside.path().join("new.txt").exists());
    // A link inside the project is fine.
    put(&d, "real/a.txt", "a");
    std::os::unix::fs::symlink(d.path().join("real"), d.path().join("alias")).unwrap();
    assert_eq!(ws.read("alias/a.txt").unwrap().text, "a");
}

// -- listing --------------------------------------------------------------------------

#[test]
fn a_folder_lists_folders_first_then_files_and_hides_tool_folders() {
    let (d, ws) = project();
    for f in [
        "b.py",
        "A.py",
        "src/m.py",
        ".venv/x",
        ".git/y",
        "node_modules/z",
        "__pycache__/c.pyc",
        ".mlstudio/p.db",
        "data/d.csv",
        ".env",
    ] {
        put(&d, f, "");
    }
    let names: Vec<_> = ws.list("").unwrap().into_iter().map(|e| e.name).collect();
    assert_eq!(names, vec!["data", "src", ".env", "A.py", "b.py"]);
    let src = ws.list("src").unwrap();
    assert_eq!(src[0].path, "src/m.py");
    assert!(matches!(ws.list("b.py"), Err(FilesError::Invalid(_))));
    assert!(matches!(ws.list("nope"), Err(FilesError::NotFound(_))));
}

// -- reading and writing ------------------------------------------------------------------

#[test]
fn text_is_read_with_its_line_endings_and_binary_or_huge_files_are_refused() {
    let (d, ws) = project();
    put(&d, "a.py", "x = 1\r\ny = 2\r\n");
    let read = ws.read("a.py").unwrap();
    assert_eq!(
        (read.text.as_str(), read.line_ending.as_str()),
        ("x = 1\r\ny = 2\r\n", "\r\n")
    );
    put(&d, "u.py", "x\n");
    assert_eq!(ws.read("u.py").unwrap().line_ending, "\n");
    std::fs::write(d.path().join("b.bin"), [0u8, 1, 2, 3]).unwrap();
    assert!(matches!(ws.read("b.bin"), Err(FilesError::Binary(_))));
    std::fs::write(d.path().join("latin.txt"), [0xE9u8, b'a']).unwrap();
    assert!(matches!(ws.read("latin.txt"), Err(FilesError::Binary(_))));
    let big = std::fs::File::create(d.path().join("big.txt")).unwrap();
    big.set_len(MAX_READ + 1).unwrap();
    assert!(matches!(ws.read("big.txt"), Err(FilesError::TooLarge(_))));
    assert!(matches!(
        ws.read("missing.py"),
        Err(FilesError::NotFound(_))
    ));
    assert!(matches!(ws.read(""), Err(FilesError::Invalid(_))));
}

#[test]
fn a_save_is_whole_and_refused_when_the_file_changed_underneath() {
    let (d, ws) = project();
    put(&d, "a.py", "old");
    let opened = ws.read("a.py").unwrap();
    let modified = ws.write("a.py", "new", Some(opened.modified)).unwrap();
    assert_eq!(ws.read("a.py").unwrap().text, "new");
    // Another program changes it; the editor still holds the old timestamp.
    std::thread::sleep(Duration::from_millis(20));
    put(&d, "a.py", "theirs");
    let error = ws.write("a.py", "mine", Some(modified)).unwrap_err();
    assert!(matches!(error, FilesError::Conflict(_)), "{error}");
    assert_eq!(
        ws.read("a.py").unwrap().text,
        "theirs",
        "nothing was overwritten"
    );
    // Saving without a timestamp is a deliberate overwrite.
    ws.write("a.py", "mine", None).unwrap();
    assert_eq!(ws.read("a.py").unwrap().text, "mine");
    // No temporary files are left.
    let leftovers: Vec<_> = std::fs::read_dir(d.path())
        .unwrap()
        .map(|e| e.unwrap().file_name())
        .collect();
    assert_eq!(leftovers.len(), 1, "{leftovers:?}");
}

#[test]
fn a_deleted_file_is_a_conflict_and_a_new_file_can_be_written() {
    let (d, ws) = project();
    put(&d, "a.py", "x");
    let opened = ws.read("a.py").unwrap();
    std::fs::remove_file(d.path().join("a.py")).unwrap();
    assert!(matches!(
        ws.write("a.py", "y", Some(opened.modified)),
        Err(FilesError::Conflict(_))
    ));
    ws.write("fresh.py", "z", None).unwrap();
    assert_eq!(ws.read("fresh.py").unwrap().text, "z");
    assert!(matches!(
        ws.write("nofolder/x.py", "z", None),
        Err(FilesError::NotFound(_))
    ));
    assert!(matches!(
        ws.write("", "z", None),
        Err(FilesError::Invalid(_))
    ));
}

#[cfg(unix)]
#[test]
fn saving_keeps_the_files_permissions() {
    use std::os::unix::fs::PermissionsExt;
    let (d, ws) = project();
    put(&d, "run.sh", "#!/bin/sh\n");
    std::fs::set_permissions(
        d.path().join("run.sh"),
        std::fs::Permissions::from_mode(0o755),
    )
    .unwrap();
    ws.write("run.sh", "#!/bin/sh\necho\n", None).unwrap();
    assert_eq!(
        std::fs::metadata(d.path().join("run.sh"))
            .unwrap()
            .permissions()
            .mode()
            & 0o777,
        0o755
    );
}

// -- creating, renaming, deleting ------------------------------------------------------------

#[test]
fn files_and_folders_are_made_renamed_and_deleted_without_overwriting_anything() {
    let (d, ws) = project();
    ws.create_dir("pkg/sub").unwrap();
    ws.create_file("pkg/a.py").unwrap();
    assert!(matches!(
        ws.create_file("pkg/a.py"),
        Err(FilesError::Exists(_))
    ));
    assert!(matches!(ws.create_dir("pkg"), Err(FilesError::Exists(_))));
    put(&d, "pkg/b.py", "b");
    assert!(matches!(
        ws.rename("pkg/a.py", "pkg/b.py"),
        Err(FilesError::Exists(_))
    ));
    assert_eq!(ws.read("pkg/b.py").unwrap().text, "b");
    ws.rename("pkg/a.py", "pkg/sub/c.py").unwrap();
    assert!(d.path().join("pkg/sub/c.py").is_file());
    assert!(matches!(
        ws.rename("pkg/b.py", "missing/dir/b.py"),
        Err(FilesError::NotFound(_))
    ));
    assert!(matches!(
        ws.rename("pkg/b.py", "../out.py"),
        Err(FilesError::Invalid(_))
    ));
    ws.delete("pkg").unwrap();
    assert!(!d.path().join("pkg").exists());
    assert!(matches!(ws.delete(""), Err(FilesError::Invalid(_))));
    assert!(matches!(ws.delete("../x"), Err(FilesError::Invalid(_))));
    assert!(matches!(ws.delete("gone"), Err(FilesError::NotFound(_))));
}

#[cfg(unix)]
#[test]
fn deleting_a_link_removes_the_link_not_what_it_points_at() {
    let (d, ws) = project();
    put(&d, "real/keep.txt", "keep");
    std::os::unix::fs::symlink(d.path().join("real"), d.path().join("alias")).unwrap();
    ws.delete("alias").unwrap();
    assert!(!d.path().join("alias").exists());
    assert_eq!(ws.read("real/keep.txt").unwrap().text, "keep");
}

// -- finding things --------------------------------------------------------------------------

#[test]
fn quick_open_ranks_names_and_word_starts_and_ignores_what_git_ignores() {
    let (d, ws) = project();
    for f in [
        "src/train_model.py",
        "src/data/loader.py",
        "tests/test_train.py",
        "README.md",
        "notes/ml_training_log.txt",
        "build/out.py",
        "node_modules/pkg/index.js",
    ] {
        put(&d, f, "");
    }
    put(&d, ".gitignore", "build/\n");
    let top = ws.quick_open("train", 10);
    assert_eq!(top[0], "src/train_model.py", "{top:?}");
    assert!(top.contains(&"tests/test_train.py".to_string()));
    assert!(!top
        .iter()
        .any(|p| p.starts_with("build/") || p.starts_with("node_modules/")));
    assert_eq!(
        ws.quick_open("tm", 5)[0],
        "src/train_model.py",
        "letters in order, word starts"
    );
    assert!(ws.quick_open("zzz", 5).is_empty());
    assert_eq!(ws.quick_open("", 3).len(), 3, "an empty query lists files");
    assert_eq!(ws.quick_open("py", 2).len(), 2, "the limit holds");
}

#[test]
fn fuzzy_scores_reward_filename_and_word_starts() {
    assert!(fuzzy_score("a/train.py", "train") > fuzzy_score("training/x/r_a_i_n.py", "train"));
    assert!(fuzzy_score("abc", "abd").is_none());
    assert!(fuzzy_score("a/readme.md", "rd").is_some());
}

fn q(pattern: &str) -> TextQuery {
    TextQuery {
        pattern: pattern.into(),
        regex: false,
        case_sensitive: false,
        whole_word: false,
    }
}

#[test]
fn text_search_finds_lines_columns_and_respects_the_options() {
    let (d, ws) = project();
    put(
        &d,
        "a.py",
        "import torch\nx = Torch.zeros()\n  torchvision = 1\n",
    );
    put(&d, "b.txt", "nothing here\n");
    put(&d, "skip/c.py", "torch");
    put(&d, ".gitignore", "skip/\n");
    let none = AtomicBool::new(false);
    let all = ws.search_text(&q("torch"), 100, &none).unwrap();
    let at: Vec<_> = all
        .matches
        .iter()
        .map(|m| (m.path.as_str(), m.line, m.column))
        .collect();
    assert_eq!(
        at,
        vec![("a.py", 1, 8), ("a.py", 2, 5), ("a.py", 3, 3)],
        "{at:?}"
    );
    assert!(all.files_searched >= 2 && !all.truncated);
    let exact = ws
        .search_text(
            &TextQuery {
                case_sensitive: true,
                ..q("torch")
            },
            100,
            &none,
        )
        .unwrap();
    assert_eq!(exact.matches.len(), 2);
    let word = ws
        .search_text(
            &TextQuery {
                whole_word: true,
                ..q("torch")
            },
            100,
            &none,
        )
        .unwrap();
    assert_eq!(word.matches.len(), 2, "torchvision is a different word");
    let re = ws
        .search_text(
            &TextQuery {
                regex: true,
                ..q(r"^\s*torch\w+")
            },
            100,
            &none,
        )
        .unwrap();
    assert_eq!(re.matches.len(), 1);
    // A pattern with special characters is literal unless regex is asked for.
    put(&d, "d.py", "f(x) + [1]\n");
    assert_eq!(
        ws.search_text(&q("f(x)"), 10, &none).unwrap().matches.len(),
        1
    );
}

#[test]
fn search_is_bounded_and_refuses_bad_patterns_and_can_be_cancelled() {
    let (d, ws) = project();
    put(&d, "many.txt", &"hit\n".repeat(50));
    put(&d, "bin.dat", "hit\0hit");
    let none = AtomicBool::new(false);
    let r = ws.search_text(&q("hit"), 10, &none).unwrap();
    assert_eq!((r.matches.len(), r.truncated), (10, true));
    assert!(matches!(
        ws.search_text(&q(""), 10, &none),
        Err(FilesError::Invalid(_))
    ));
    assert!(matches!(
        ws.search_text(
            &TextQuery {
                regex: true,
                ..q("(")
            },
            10,
            &none
        ),
        Err(FilesError::Invalid(_))
    ));
    let yes = AtomicBool::new(true);
    assert_eq!(
        ws.search_text(&q("hit"), 10, &yes).unwrap_err(),
        FilesError::Cancelled
    );
    // Binary files are not searched.
    assert!(r.matches.iter().all(|m| m.path == "many.txt"));
}

// -- watching ------------------------------------------------------------------------------------

#[test]
fn changes_on_disk_are_reported_once_as_project_paths_and_tool_folders_are_quiet() {
    let (d, _ws) = project();
    let (tx, rx) = mpsc::channel();
    let _guard = watch(d.path(), move |paths| {
        let _ = tx.send(paths);
    })
    .unwrap();
    std::fs::create_dir_all(d.path().join(".venv")).unwrap();
    std::fs::write(d.path().join(".venv/noise.txt"), "x").unwrap();
    std::thread::sleep(Duration::from_millis(100));
    std::fs::create_dir_all(d.path().join("src")).unwrap();
    std::fs::write(d.path().join("src/new.py"), "x").unwrap();
    let mut seen: Vec<String> = vec![];
    let deadline = std::time::Instant::now() + Duration::from_secs(8);
    while std::time::Instant::now() < deadline && !seen.iter().any(|p| p == "src/new.py") {
        if let Ok(paths) = rx.recv_timeout(Duration::from_millis(500)) {
            seen.extend(paths);
        }
    }
    assert!(seen.iter().any(|p| p == "src/new.py"), "{seen:?}");
    assert!(!seen.iter().any(|p| p.contains(".venv")), "{seen:?}");
}
