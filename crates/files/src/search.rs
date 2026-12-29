//! Finding files by name and text in files, over a project, honouring `.gitignore` and the folders
//! the explorer hides. Bounded in time and size: it never reads huge or binary files.

use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};

use ignore::WalkBuilder;
use regex::RegexBuilder;
use serde::{Deserialize, Serialize};
use ts_rs::TS;

use crate::error::{FilesError, Result};
use crate::workspace::{to_slash, Workspace, HIDDEN_DIRS};

const MAX_FILES: usize = 100_000;
const MAX_FILE_BYTES: u64 = 2 * 1024 * 1024;
const MAX_LINE: usize = 300;

fn walker(root: &Path) -> ignore::Walk {
    WalkBuilder::new(root)
        .hidden(false)
        .git_ignore(true)
        .git_global(false)
        .require_git(false)
        .filter_entry(|e| !HIDDEN_DIRS.contains(&e.file_name().to_string_lossy().as_ref()))
        .build()
}

/// A subsequence score: higher is better, `None` when the query's letters do not occur in order.
pub fn fuzzy_score(path: &str, query: &str) -> Option<i64> {
    let (path_l, query_l) = (path.to_lowercase(), query.to_lowercase());
    let name_start = path_l.rfind('/').map_or(0, |i| i + 1);
    let mut score = 0i64;
    let mut at = 0usize;
    let mut previous: Option<usize> = None;
    let chars: Vec<char> = path_l.chars().collect();
    for q in query_l.chars().filter(|c| !c.is_whitespace()) {
        let found = (at..chars.len()).find(|&i| chars[i] == q)?;
        score += 10;
        if previous == Some(found.wrapping_sub(1)) {
            score += 15; // consecutive
        }
        if found >= name_start {
            score += 8; // in the file's name rather than its folders
        }
        if found == 0 || matches!(chars[found - 1], '/' | '_' | '-' | '.') {
            score += 12; // the start of a word
        }
        previous = Some(found);
        at = found + 1;
    }
    // Shorter paths first among equals.
    Some(score * 100 - chars.len() as i64)
}

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TextQuery {
    pub pattern: String,
    pub regex: bool,
    pub case_sensitive: bool,
    pub whole_word: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TextMatch {
    pub path: String,
    /// 1-based.
    pub line: u32,
    /// 1-based column where the match starts, in characters.
    pub column: u32,
    pub length: u32,
    pub text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct SearchResult {
    pub matches: Vec<TextMatch>,
    /// More matches exist than were returned.
    pub truncated: bool,
    pub files_searched: u32,
}

impl Workspace {
    /// Files whose path matches the letters of `query` in order, best first.
    pub fn quick_open(&self, query: &str, limit: usize) -> Vec<String> {
        let mut scored: Vec<(i64, String)> = vec![];
        for (n, item) in walker(self.root()).enumerate() {
            if n > MAX_FILES {
                break;
            }
            let Ok(item) = item else { continue };
            if !item.file_type().is_some_and(|t| t.is_file()) {
                continue;
            }
            let rel = to_slash(item.path().strip_prefix(self.root()).unwrap_or(item.path()));
            if query.trim().is_empty() {
                scored.push((-(rel.len() as i64), rel));
            } else if let Some(score) = fuzzy_score(&rel, query) {
                scored.push((score, rel));
            }
        }
        scored.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        scored.into_iter().take(limit).map(|(_, p)| p).collect()
    }

    pub fn search_text(
        &self,
        query: &TextQuery,
        limit: usize,
        cancel: &AtomicBool,
    ) -> Result<SearchResult> {
        if query.pattern.is_empty() {
            return Err(FilesError::Invalid("Type something to search for.".into()));
        }
        let mut source = if query.regex {
            query.pattern.clone()
        } else {
            regex::escape(&query.pattern)
        };
        if query.whole_word {
            source = format!(r"\b(?:{source})\b");
        }
        let re = RegexBuilder::new(&source)
            .case_insensitive(!query.case_sensitive)
            .size_limit(1 << 20)
            .build()
            .map_err(|e| FilesError::Invalid(format!("That is not a valid pattern: {e}")))?;
        let mut result = SearchResult {
            matches: vec![],
            truncated: false,
            files_searched: 0,
        };
        'files: for (n, item) in walker(self.root()).enumerate() {
            if cancel.load(Ordering::Relaxed) {
                return Err(FilesError::Cancelled);
            }
            if n > MAX_FILES {
                result.truncated = true;
                break;
            }
            let Ok(item) = item else { continue };
            if !item.file_type().is_some_and(|t| t.is_file()) {
                continue;
            }
            let Ok(meta) = item.metadata() else { continue };
            if meta.len() > MAX_FILE_BYTES {
                continue;
            }
            let Ok(bytes) = std::fs::read(item.path()) else {
                continue;
            };
            if bytes.iter().take(8192).any(|b| *b == 0) {
                continue;
            }
            let Ok(text) = String::from_utf8(bytes) else {
                continue;
            };
            result.files_searched += 1;
            let rel = to_slash(item.path().strip_prefix(self.root()).unwrap_or(item.path()));
            for (index, line) in text.lines().enumerate() {
                for found in re.find_iter(line) {
                    if found.as_str().is_empty() {
                        continue;
                    }
                    if result.matches.len() >= limit {
                        result.truncated = true;
                        break 'files;
                    }
                    let column = line[..found.start()].chars().count() as u32 + 1;
                    let shown: String = line.chars().take(MAX_LINE).collect();
                    result.matches.push(TextMatch {
                        path: rel.clone(),
                        line: index as u32 + 1,
                        column,
                        length: found.as_str().chars().count() as u32,
                        text: shown,
                    });
                }
            }
        }
        Ok(result)
    }
}
