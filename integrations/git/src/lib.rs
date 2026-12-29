//! Git for the editor: which branch, which files changed, what a file was at HEAD, and the three things
//! done from the editor: stage a file, unstage it, commit. It runs the user's `git` through the supervisor.
//! Nothing else is changed: no checkout, reset, push or pull.

use std::path::{Path, PathBuf};
use std::time::Duration;

use serde::Serialize;
use supervisor::{ProcessState, ProcessType, SpawnRequest, StreamKind, Supervisor};
use ts_rs::TS;

#[derive(Debug, thiserror::Error, Serialize)]
#[serde(tag = "kind", content = "detail", rename_all = "snake_case")]
pub enum GitError {
    #[error("Git is not installed (or not on the PATH).")]
    Missing,
    #[error("This folder is not a Git repository.")]
    NotARepository,
    #[error("{0}")]
    Failed(String),
}

pub type Result<T> = std::result::Result<T, GitError>;

#[derive(Debug, Clone, Copy, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum Change {
    Modified,
    Added,
    Deleted,
    Renamed,
    Untracked,
    Conflicted,
    Other,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct FileChange {
    /// Relative to the repository root, with `/`.
    pub path: String,
    pub change: Change,
    /// Staged (in the index) and/or changed in the working folder.
    pub staged: bool,
    pub unstaged: bool,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct GitStatus {
    /// None for a repository with no commit and no branch yet.
    pub branch: Option<String>,
    pub detached: bool,
    pub ahead: u32,
    pub behind: u32,
    pub files: Vec<FileChange>,
}

fn change_of(x: char, y: char) -> Change {
    match (x, y) {
        ('U', _) | (_, 'U') | ('A', 'A') | ('D', 'D') => Change::Conflicted,
        ('R', _) | (_, 'R') | ('C', _) => Change::Renamed,
        ('A', _) | (_, 'A') => Change::Added,
        ('D', _) | (_, 'D') => Change::Deleted,
        ('M', _) | (_, 'M') | ('T', _) | (_, 'T') => Change::Modified,
        _ => Change::Other,
    }
}

/// `git status --porcelain=v2 -b -z` output.
pub fn parse_status(output: &str) -> GitStatus {
    let mut status = GitStatus::default();
    let mut parts = output.split('\0');
    while let Some(entry) = parts.next() {
        if entry.is_empty() {
            continue;
        }
        if let Some(rest) = entry.strip_prefix("# branch.head ") {
            if rest == "(detached)" {
                status.detached = true;
            } else {
                status.branch = Some(rest.to_string());
            }
        } else if let Some(rest) = entry.strip_prefix("# branch.ab ") {
            let mut numbers = rest
                .split(' ')
                .filter_map(|p| p.trim_start_matches(['+', '-']).parse::<u32>().ok());
            status.ahead = numbers.next().unwrap_or(0);
            status.behind = numbers.next().unwrap_or(0);
        } else if entry.starts_with('#') {
        } else if let Some(rest) = entry.strip_prefix("? ") {
            status.files.push(FileChange {
                path: rest.to_string(),
                change: Change::Untracked,
                staged: false,
                unstaged: true,
            });
        } else if entry.starts_with("1 ") || entry.starts_with("u ") {
            // 1 XY sub mH mI mW hH hI path   |   u XY sub m1 m2 m3 mW h1 h2 h3 path
            let fields: Vec<&str> = entry
                .splitn(if entry.starts_with('1') { 9 } else { 11 }, ' ')
                .collect();
            let (xy, path) = (
                fields.get(1).copied().unwrap_or(".."),
                fields.last().copied().unwrap_or(""),
            );
            let mut chars = xy.chars();
            let (x, y) = (chars.next().unwrap_or('.'), chars.next().unwrap_or('.'));
            let change = if entry.starts_with('u') {
                Change::Conflicted
            } else {
                change_of(x, y)
            };
            status.files.push(FileChange {
                path: path.to_string(),
                change,
                staged: x != '.',
                unstaged: y != '.',
            });
        } else if entry.starts_with("2 ") {
            // 2 XY sub mH mI mW hH hI Xscore path, then the original path as the next field.
            let fields: Vec<&str> = entry.splitn(10, ' ').collect();
            let mut chars = fields.get(1).copied().unwrap_or("..").chars();
            let (x, y) = (chars.next().unwrap_or('.'), chars.next().unwrap_or('.'));
            status.files.push(FileChange {
                path: fields.last().copied().unwrap_or("").to_string(),
                change: Change::Renamed,
                staged: x != '.',
                unstaged: y != '.',
            });
            parts.next();
        }
    }
    status.files.sort_by(|a, b| a.path.cmp(&b.path));
    status
}

pub fn find_git(dirs: &[PathBuf]) -> Option<PathBuf> {
    let name = if cfg!(windows) { "git.exe" } else { "git" };
    dirs.iter().map(|d| d.join(name)).find(|p| p.is_file())
}

fn check_path(path: &str) -> Result<()> {
    if path.is_empty()
        || path.starts_with('-')
        || path.contains('\0')
        || path.starts_with('/')
        || path.split('/').any(|p| p == "..")
    {
        return Err(GitError::Failed(
            "That is not a path inside the repository.".into(),
        ));
    }
    Ok(())
}

fn done(ok: bool, err: &str) -> Result<()> {
    if ok {
        Ok(())
    } else {
        Err(GitError::Failed(
            err.trim()
                .trim_start_matches("fatal: ")
                .trim_start_matches("error: ")
                .to_string(),
        ))
    }
}

trait IfEmpty {
    fn if_empty(&self, fallback: &str) -> String;
}
impl IfEmpty for str {
    fn if_empty(&self, fallback: &str) -> String {
        if self.trim().is_empty() {
            fallback.to_string()
        } else {
            self.to_string()
        }
    }
}

pub struct Git {
    supervisor: Supervisor,
    git: PathBuf,
}

impl Git {
    pub fn new(supervisor: Supervisor, search: &[PathBuf]) -> Result<Self> {
        Ok(Self {
            supervisor,
            git: find_git(search).ok_or(GitError::Missing)?,
        })
    }

    async fn run(&self, root: &Path, args: &[&str]) -> Result<(bool, String, String)> {
        let mut all = vec!["--no-optional-locks", "-c", "core.quotepath=false"];
        all.extend_from_slice(args);
        let request = SpawnRequest::new(ProcessType::Git, self.git.display().to_string())
            .args(all)
            .cwd(root)
            .timeout(Duration::from_secs(30))
            // Never wait for a password or an editor.
            .env("GIT_TERMINAL_PROMPT", "0")
            .env("GIT_OPTIONAL_LOCKS", "0")
            .env("LC_ALL", "C");
        let id = self
            .supervisor
            .spawn(request)
            .await
            .map_err(|e| GitError::Failed(e.to_string()))?;
        let info = self
            .supervisor
            .wait(&id)
            .await
            .map_err(|e| GitError::Failed(e.to_string()))?;
        let (replay, _) = self
            .supervisor
            .subscribe(&id)
            .map_err(|e| GitError::Failed(e.to_string()))?;
        let collect = |kind: StreamKind| {
            String::from_utf8_lossy(
                &replay
                    .iter()
                    .filter(|c| c.stream == kind)
                    .flat_map(|c| c.data.clone())
                    .collect::<Vec<u8>>(),
            )
            .into_owned()
        };
        Ok((
            info.state == ProcessState::Exited && info.exit_code == Some(0),
            collect(StreamKind::Stdout),
            collect(StreamKind::Stderr),
        ))
    }

    pub async fn status(&self, root: &Path) -> Result<GitStatus> {
        let (ok, out, err) = self
            .run(
                root,
                &[
                    "status",
                    "--porcelain=v2",
                    "-b",
                    "-z",
                    "--untracked-files=normal",
                ],
            )
            .await?;
        if !ok {
            return Err(if err.contains("not a git repository") {
                GitError::NotARepository
            } else {
                GitError::Failed(err.trim().into())
            });
        }
        Ok(parse_status(&out))
    }

    /// Adds a file (or, for a folder, everything changed in it) to the next commit.
    pub async fn stage(&self, root: &Path, path: &str) -> Result<()> {
        check_path(path)?;
        let (ok, _, err) = self.run(root, &["add", "--", path]).await?;
        done(ok, &err)
    }

    /// Takes a file out of the next commit; its changes stay in the working folder.
    pub async fn unstage(&self, root: &Path, path: &str) -> Result<()> {
        check_path(path)?;
        let (ok, _, err) = self.run(root, &["restore", "--staged", "--", path]).await?;
        if ok {
            return Ok(());
        }
        // A repository with no commit yet has no HEAD to restore from.
        if err.contains("could not resolve")
            || err.contains("unknown revision")
            || err.contains("invalid object name")
        {
            let (ok, _, err) = self
                .run(root, &["rm", "--cached", "-r", "-q", "--", path])
                .await?;
            return done(ok, &err);
        }
        done(false, &err)
    }

    /// Commits what is staged. Returns Git's one-line summary of the new commit.
    pub async fn commit(&self, root: &Path, message: &str) -> Result<String> {
        let message = message.trim();
        if message.is_empty() {
            return Err(GitError::Failed("Write a commit message.".into()));
        }
        if message.len() > 10_000 || message.contains('\0') {
            return Err(GitError::Failed("That commit message is not valid.".into()));
        }
        let (ok, out, err) = self.run(root, &["commit", "-q", "-m", message]).await?;
        if ok {
            let (_, line, _) = self.run(root, &["log", "-1", "--format=%h %s"]).await?;
            return Ok(line.trim().to_string());
        }
        let text = format!("{out}{err}");
        if text.contains("nothing to commit")
            || text.contains("nothing added to commit")
            || text.contains("no changes added to commit")
        {
            return Err(GitError::Failed(
                "Nothing is staged: stage the files to commit first.".into(),
            ));
        }
        if text.contains("Please tell me who you are")
            || text.contains("unable to auto-detect email")
            || text.contains("empty ident name")
        {
            return Err(GitError::Failed(
                "Git does not know who you are. Run `git config --global user.name \"Your Name\"` and `git config --global user.email you@example.com` in the terminal, then commit again."
                    .into(),
            ));
        }
        done(false, &err.if_empty(&out)).map(|()| String::new())
    }

    /// The file as of the last commit, or `None` if it is new (not in HEAD).
    pub async fn head_text(&self, root: &Path, path: &str) -> Result<Option<String>> {
        check_path(path)?;
        let spec = format!("HEAD:{path}");
        let (ok, out, err) = self.run(root, &["show", &spec]).await?;
        if ok {
            return Ok(Some(out));
        }
        if err.contains("does not exist")
            || err.contains("exists on disk, but not in")
            || err.contains("invalid object name")
            || err.contains("bad revision")
            || err.contains("unknown revision")
            || err.contains("ambiguous argument")
        {
            return Ok(None);
        }
        if err.contains("not a git repository") {
            return Err(GitError::NotARepository);
        }
        Err(GitError::Failed(err.trim().into()))
    }
}

#[cfg(test)]
mod tests;
