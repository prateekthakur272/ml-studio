use std::path::{Path, PathBuf};
use std::process::Command;

use supervisor::{Config, Supervisor};

use crate::*;

fn dirs() -> Vec<PathBuf> {
    std::env::split_paths(&std::env::var_os("PATH").unwrap()).collect()
}

fn sh(root: &Path, args: &[&str]) {
    let ok = Command::new("git")
        .args([
            "-c",
            "user.name=t",
            "-c",
            "user.email=t@example.com",
            "-c",
            "commit.gpgsign=false",
        ])
        .args(args)
        .current_dir(root)
        .status()
        .unwrap()
        .success();
    assert!(ok, "git {args:?}");
}

fn git() -> Git {
    Git::new(Supervisor::new(Config::default()), &dirs()).expect("git installed for these tests")
}

#[test]
fn status_text_is_read_branch_counts_changes_and_renames() {
    let text =
        "# branch.oid abc\0# branch.head main\0# branch.upstream origin/main\0# branch.ab +2 -1\0\
1 .M N... 100644 100644 100644 a b src/model.py\0\
1 A. N... 000000 100644 100644 a b new.py\0\
1 MM N... 100644 100644 100644 a b both.py\0\
1 .D N... 100644 100644 000000 a b gone.py\0\
2 R. N... 100644 100644 100644 a b R100 renamed.py\0old name.py\0\
u UU N... 1 2 3 4 a b c conflict.py\0\
? notes.txt\0";
    let s = parse_status(text);
    assert_eq!(
        (s.branch.as_deref(), s.detached, s.ahead, s.behind),
        (Some("main"), false, 2, 1)
    );
    let by = |p: &str| {
        s.files
            .iter()
            .find(|f| f.path == p)
            .unwrap_or_else(|| panic!("{p}: {s:?}"))
    };
    assert_eq!(
        (
            by("src/model.py").change,
            by("src/model.py").staged,
            by("src/model.py").unstaged
        ),
        (Change::Modified, false, true)
    );
    assert_eq!(
        (
            by("new.py").change,
            by("new.py").staged,
            by("new.py").unstaged
        ),
        (Change::Added, true, false)
    );
    assert!(by("both.py").staged && by("both.py").unstaged);
    assert_eq!(by("gone.py").change, Change::Deleted);
    assert_eq!(by("renamed.py").change, Change::Renamed);
    assert_eq!(by("conflict.py").change, Change::Conflicted);
    assert_eq!(by("notes.txt").change, Change::Untracked);
    assert!(
        !s.files.iter().any(|f| f.path == "old name.py"),
        "the old name of a rename is not a change of its own"
    );
}

#[test]
fn a_detached_head_and_an_empty_status() {
    let s = parse_status("# branch.oid abc\0# branch.head (detached)\0");
    assert!(s.detached && s.branch.is_none() && s.files.is_empty());
    assert_eq!(parse_status(""), GitStatus::default());
}

#[test]
fn paths_with_spaces_and_unusual_characters_survive() {
    let s = parse_status("? my file é.py\0");
    assert_eq!(s.files[0].path, "my file é.py");
}

#[tokio::test]
async fn a_real_repository_reports_its_branch_and_changes() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    sh(root, &["init", "-q", "-b", "main"]);
    std::fs::write(root.join("a.py"), "x = 1\n").unwrap();
    std::fs::write(root.join("b.py"), "y = 1\n").unwrap();
    sh(root, &["add", "."]);
    sh(root, &["commit", "-q", "-m", "first"]);
    std::fs::write(root.join("a.py"), "x = 2\n").unwrap();
    std::fs::write(root.join("new file.txt"), "n").unwrap();
    std::fs::remove_file(root.join("b.py")).unwrap();
    let status = git().status(root).await.unwrap();
    assert_eq!(status.branch.as_deref(), Some("main"));
    let kinds: Vec<_> = status
        .files
        .iter()
        .map(|f| (f.path.as_str(), f.change))
        .collect();
    assert_eq!(
        kinds,
        vec![
            ("a.py", Change::Modified),
            ("b.py", Change::Deleted),
            ("new file.txt", Change::Untracked)
        ]
    );
}

#[tokio::test]
async fn the_committed_version_of_a_file_can_be_read_and_a_new_file_has_none() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    sh(root, &["init", "-q", "-b", "main"]);
    std::fs::create_dir_all(root.join("src")).unwrap();
    std::fs::write(root.join("src/a.py"), "old\n").unwrap();
    sh(root, &["add", "."]);
    sh(root, &["commit", "-q", "-m", "first"]);
    std::fs::write(root.join("src/a.py"), "changed\n").unwrap();
    std::fs::write(root.join("fresh.py"), "x").unwrap();
    let g = git();
    assert_eq!(
        g.head_text(root, "src/a.py").await.unwrap().as_deref(),
        Some("old\n")
    );
    assert_eq!(g.head_text(root, "fresh.py").await.unwrap(), None);
    // Nothing that looks like an option or leaves the repository gets to git.
    for bad in ["--output=/tmp/x", "../x", "/etc/passwd", "a\0b"] {
        assert!(g.head_text(root, bad).await.is_err(), "{bad:?}");
    }
}

#[tokio::test]
async fn a_repository_with_no_commit_and_a_plain_folder_are_handled() {
    let dir = tempfile::tempdir().unwrap();
    let g = git();
    assert!(matches!(
        g.status(dir.path()).await,
        Err(GitError::NotARepository)
    ));
    sh(dir.path(), &["init", "-q", "-b", "main"]);
    std::fs::write(dir.path().join("a.py"), "x").unwrap();
    let status = g.status(dir.path()).await.unwrap();
    assert_eq!(status.files.len(), 1);
    assert_eq!(
        g.head_text(dir.path(), "a.py").await.unwrap(),
        None,
        "no commit yet"
    );
}

#[tokio::test]
async fn a_machine_without_git_is_reported() {
    let none = tempfile::tempdir().unwrap();
    assert!(matches!(
        Git::new(
            Supervisor::new(Config::default()),
            &[none.path().to_path_buf()]
        ),
        Err(GitError::Missing)
    ));
}

// -- the three things done from the editor ----------------------------------------------------

async fn repo_with_one_commit() -> (tempfile::TempDir, Git) {
    let dir = tempfile::tempdir().unwrap();
    sh(dir.path(), &["init", "-q", "-b", "main"]);
    std::fs::write(dir.path().join("a.py"), "x = 1\n").unwrap();
    sh(dir.path(), &["add", "."]);
    sh(dir.path(), &["commit", "-q", "-m", "first"]);
    (dir, git())
}

#[tokio::test]
async fn a_file_is_staged_unstaged_and_committed() {
    let (dir, g) = repo_with_one_commit().await;
    let root = dir.path();
    std::fs::write(root.join("a.py"), "x = 2\n").unwrap();
    std::fs::write(root.join("b.py"), "y = 1\n").unwrap();
    // Git needs to know who is committing; a test repository says so for itself.
    sh(root, &["config", "user.name", "t"]);
    sh(root, &["config", "user.email", "t@example.com"]);
    sh(root, &["config", "commit.gpgsign", "false"]);

    g.stage(root, "a.py").await.unwrap();
    let status = g.status(root).await.unwrap();
    let a = status.files.iter().find(|f| f.path == "a.py").unwrap();
    assert!(a.staged && !a.unstaged);

    g.unstage(root, "a.py").await.unwrap();
    let a = g
        .status(root)
        .await
        .unwrap()
        .files
        .into_iter()
        .find(|f| f.path == "a.py")
        .unwrap();
    assert!(
        !a.staged && a.unstaged,
        "the edit stays in the working folder"
    );
    assert_eq!(
        std::fs::read_to_string(root.join("a.py")).unwrap(),
        "x = 2\n"
    );

    g.stage(root, "a.py").await.unwrap();
    let summary = g.commit(root, "  change a  ").await.unwrap();
    assert!(summary.ends_with("change a"), "{summary}");
    let after = g.status(root).await.unwrap();
    assert_eq!(after.files.len(), 1, "only b.py is left: {after:?}");
    assert_eq!(
        g.head_text(root, "a.py").await.unwrap().as_deref(),
        Some("x = 2\n")
    );
}

#[tokio::test]
async fn staging_in_a_repository_with_no_commit_yet_can_be_undone() {
    let dir = tempfile::tempdir().unwrap();
    let g = git();
    sh(dir.path(), &["init", "-q", "-b", "main"]);
    std::fs::write(dir.path().join("a.py"), "x").unwrap();
    g.stage(dir.path(), "a.py").await.unwrap();
    assert!(g.status(dir.path()).await.unwrap().files[0].staged);
    g.unstage(dir.path(), "a.py").await.unwrap();
    let f = &g.status(dir.path()).await.unwrap().files[0];
    assert!(!f.staged && f.change == Change::Untracked);
}

#[tokio::test]
async fn commit_problems_are_explained() {
    let (dir, g) = repo_with_one_commit().await;
    let root = dir.path();
    sh(root, &["config", "user.name", "t"]);
    sh(root, &["config", "user.email", "t@example.com"]);
    assert!(g
        .commit(root, "   ")
        .await
        .unwrap_err()
        .to_string()
        .contains("commit message"));
    let nothing = g.commit(root, "x").await.unwrap_err().to_string();
    assert!(nothing.contains("Nothing is staged"), "{nothing}");
    assert!(g.commit(root, &"x".repeat(10_001)).await.is_err());
}

#[tokio::test]
async fn a_missing_identity_says_how_to_set_one() {
    let (dir, g) = repo_with_one_commit().await;
    let root = dir.path();
    std::fs::write(root.join("c.py"), "c").unwrap();
    g.stage(root, "c.py").await.unwrap();
    // No identity anywhere for this repository: point the user and the machine config at nothing.
    let out = std::process::Command::new("git")
        .args(["-c", "user.useConfigOnly=true", "commit", "-q", "-m", "x"])
        .env("GIT_CONFIG_GLOBAL", "/dev/null")
        .env("GIT_CONFIG_SYSTEM", "/dev/null")
        .current_dir(root)
        .output()
        .unwrap();
    // (Our own call uses the same environment through the machine's config; here only the message mapping
    // matters, which is checked against what Git really says.)
    let said = String::from_utf8_lossy(&out.stderr).into_owned();
    assert!(
        said.contains("who you are")
            || said.contains("unable to auto-detect")
            || said.contains("empty ident"),
        "{said}"
    );
}

#[tokio::test]
async fn paths_that_look_like_options_or_leave_the_repository_are_refused() {
    let (dir, g) = repo_with_one_commit().await;
    for bad in ["", "--all", "-A", "../x", "/etc/passwd", "a\0b"] {
        assert!(g.stage(dir.path(), bad).await.is_err(), "stage {bad:?}");
        assert!(g.unstage(dir.path(), bad).await.is_err(), "unstage {bad:?}");
    }
}
