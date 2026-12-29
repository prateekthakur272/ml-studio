//! Copying models into the registry and checking them again. See the README.

use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};

use serde::Serialize;
use sha2::{Digest, Sha256};
use ts_rs::TS;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Stored {
    pub sha256: String,
    pub size: u64,
    pub file_name: String,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(tag = "state", rename_all = "snake_case")]
#[ts(export)]
pub enum Verdict {
    /// The file is there and has the recorded hash.
    Intact,
    /// The file is there but its content is not what was registered.
    Changed {
        actual: String,
    },
    Missing,
}

pub fn valid_name(name: &str) -> bool {
    name == name.trim()
        && !name.is_empty()
        && name.len() <= 60
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, ' ' | '_' | '-'))
}

/// Where a version's file is kept.
pub fn version_dir(root: &Path, name: &str, version: i64) -> PathBuf {
    root.join(name).join(format!("v{version}"))
}

/// A file name that is safe to keep: no folders, no odd characters.
pub fn safe_file_name(source: &Path) -> String {
    let base = source
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    let cleaned: String = base
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-') {
                c
            } else {
                '_'
            }
        })
        .collect();
    let cleaned = cleaned.trim_start_matches('.').to_string();
    if cleaned.is_empty() {
        "model".into()
    } else {
        cleaned
    }
}

fn io_message(what: &str, e: io::Error) -> String {
    format!("{what}: {e}")
}

fn copy_hashing(from: &mut impl Read, to: &mut impl Write) -> io::Result<(String, u64)> {
    let mut hasher = Sha256::new();
    let mut buffer = vec![0u8; 1 << 20];
    let mut size = 0u64;
    loop {
        let n = from.read(&mut buffer)?;
        if n == 0 {
            break;
        }
        hasher.update(&buffer[..n]);
        to.write_all(&buffer[..n])?;
        size += n as u64;
    }
    to.flush()?;
    Ok((
        hasher
            .finalize()
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect(),
        size,
    ))
}

/// Copies one file into `into_dir` (made if needed), whole-or-nothing, and returns what was stored.
pub fn store(source: &Path, into_dir: &Path) -> Result<Stored, String> {
    let meta = fs::metadata(source).map_err(|e| io_message("The model file cannot be read", e))?;
    if !meta.is_file() {
        return Err("Only a single model file can be registered, not a folder.".into());
    }
    let file_name = safe_file_name(source);
    fs::create_dir_all(into_dir)
        .map_err(|e| io_message("The registry folder cannot be made", e))?;
    let target = into_dir.join(&file_name);
    if target.exists() {
        return Err("That version's file already exists.".into());
    }
    let part = into_dir.join(format!("{file_name}.part"));
    let result = (|| {
        let mut input = File::open(source)?;
        let mut output = File::create(&part)?;
        let counted = copy_hashing(&mut input, &mut output)?;
        output.sync_all()?;
        fs::rename(&part, &target)?;
        Ok::<_, io::Error>(counted)
    })();
    match result {
        Ok((sha256, size)) => Ok(Stored {
            sha256,
            size,
            file_name,
        }),
        Err(e) => {
            let _ = fs::remove_file(&part);
            Err(io_message("The model could not be copied", e))
        }
    }
}

/// Checks a stored file against the hash that was recorded.
pub fn verify(file: &Path, expected_sha256: &str) -> Result<Verdict, String> {
    let mut input = match File::open(file) {
        Ok(f) => f,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(Verdict::Missing),
        Err(e) => return Err(io_message("The model file cannot be read", e)),
    };
    let (actual, _) = copy_hashing(&mut input, &mut io::sink())
        .map_err(|e| io_message("The model file cannot be read", e))?;
    Ok(if actual == expected_sha256 {
        Verdict::Intact
    } else {
        Verdict::Changed { actual }
    })
}

/// Removes a version's folder (and the model's folder when it was the last version).
pub fn remove(root: &Path, name: &str, version: i64) -> Result<(), String> {
    let dir = version_dir(root, name, version);
    match fs::remove_dir_all(&dir) {
        Ok(()) => {}
        Err(e) if e.kind() == io::ErrorKind::NotFound => {}
        Err(e) => return Err(io_message("The version's files cannot be removed", e)),
    }
    // Only an empty folder goes: another version may still be there.
    let _ = fs::remove_dir(root.join(name));
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const HELLO: &str = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824";

    #[test]
    fn a_model_is_copied_with_its_hash_and_the_original_can_change_after() {
        let dir = tempfile::tempdir().unwrap();
        let src = dir.path().join("best model.onnx");
        fs::write(&src, "hello").unwrap();
        let dest = version_dir(&dir.path().join("registry"), "classifier", 1);
        let stored = store(&src, &dest).unwrap();
        assert_eq!(
            stored,
            Stored {
                sha256: HELLO.into(),
                size: 5,
                file_name: "best_model.onnx".into()
            }
        );
        fs::write(&src, "retrained!").unwrap();
        assert_eq!(
            fs::read_to_string(dest.join("best_model.onnx")).unwrap(),
            "hello"
        );
        assert_eq!(
            verify(&dest.join("best_model.onnx"), HELLO).unwrap(),
            Verdict::Intact
        );
        assert!(fs::read_dir(&dest).unwrap().all(|e| !e
            .unwrap()
            .file_name()
            .to_string_lossy()
            .ends_with(".part")));
    }

    #[test]
    fn a_large_file_is_streamed_and_counted() {
        let dir = tempfile::tempdir().unwrap();
        let src = dir.path().join("big.bin");
        fs::write(&src, vec![7u8; 3 * (1 << 20) + 17]).unwrap();
        let stored = store(&src, &dir.path().join("r")).unwrap();
        assert_eq!(stored.size, 3 * (1 << 20) + 17);
    }

    #[test]
    fn folders_missing_files_and_existing_targets_are_refused() {
        let dir = tempfile::tempdir().unwrap();
        assert!(store(dir.path(), &dir.path().join("r"))
            .unwrap_err()
            .contains("single model file"));
        assert!(store(&dir.path().join("none.onnx"), &dir.path().join("r"))
            .unwrap_err()
            .contains("cannot be read"));
        let src = dir.path().join("m.onnx");
        fs::write(&src, "x").unwrap();
        store(&src, &dir.path().join("r")).unwrap();
        assert!(store(&src, &dir.path().join("r"))
            .unwrap_err()
            .contains("already exists"));
    }

    #[test]
    fn a_changed_or_missing_file_is_found() {
        let dir = tempfile::tempdir().unwrap();
        let src = dir.path().join("m.onnx");
        fs::write(&src, "hello").unwrap();
        let d = version_dir(dir.path(), "m", 1);
        store(&src, &d).unwrap();
        let file = d.join("m.onnx");
        fs::write(&file, "tampered").unwrap();
        assert!(
            matches!(verify(&file, HELLO).unwrap(), Verdict::Changed { actual } if actual != HELLO)
        );
        fs::remove_file(&file).unwrap();
        assert_eq!(verify(&file, HELLO).unwrap(), Verdict::Missing);
    }

    #[test]
    fn file_and_model_names_cannot_leave_the_registry() {
        assert_eq!(
            safe_file_name(Path::new("/a/../b/.hidden model(1).onnx")),
            "hidden_model_1_.onnx"
        );
        assert_eq!(safe_file_name(Path::new("/")), "model");
        for bad in ["", " x", "x ", "../x", "a/b", "a.b", &"x".repeat(61)] {
            assert!(!valid_name(bad), "{bad:?}");
        }
        assert!(valid_name("Face detector-2_a"));
    }

    #[test]
    fn removing_a_version_keeps_the_others_and_tidies_an_empty_model_folder() {
        let dir = tempfile::tempdir().unwrap();
        let src = dir.path().join("m.onnx");
        fs::write(&src, "x").unwrap();
        let root = dir.path().join("reg");
        store(&src, &version_dir(&root, "m", 1)).unwrap();
        store(&src, &version_dir(&root, "m", 2)).unwrap();
        remove(&root, "m", 1).unwrap();
        assert!(
            version_dir(&root, "m", 2).join("m.onnx").is_file()
                && !version_dir(&root, "m", 1).exists()
        );
        remove(&root, "m", 2).unwrap();
        assert!(!root.join("m").exists());
        remove(&root, "m", 2).unwrap();
    }
}
