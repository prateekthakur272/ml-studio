//! `Content-Length: N\r\n\r\n<N bytes of JSON>`, as used by the Language Server Protocol and the Debug
//! Adapter Protocol. Chunks arrive in any size: a message may be split, or several may arrive at once.

use crate::error::{LinkError, Result};

/// The largest message accepted (a project-wide rename or a big variable can be a few MB).
pub const MAX_BODY: usize = 16 * 1024 * 1024;
const MAX_HEADER: usize = 4096;

/// A message ready to send.
pub fn frame(body: &str) -> Vec<u8> {
    let mut out = format!("Content-Length: {}\r\n\r\n", body.len()).into_bytes();
    out.extend_from_slice(body.as_bytes());
    out
}

#[derive(Default)]
pub struct Framer {
    buffer: Vec<u8>,
}

impl Framer {
    pub fn new() -> Self {
        Self::default()
    }

    /// Adds received bytes; returns every message that is now complete. A malformed stream is an error,
    /// after which the framer should be dropped (what comes next cannot be told apart from garbage).
    pub fn push(&mut self, bytes: &[u8]) -> Result<Vec<String>> {
        self.buffer.extend_from_slice(bytes);
        let mut messages = vec![];
        loop {
            let Some(end) = find(&self.buffer, b"\r\n\r\n") else {
                if self.buffer.len() > MAX_HEADER {
                    return Err(LinkError::Protocol("a message header is too long".into()));
                }
                break;
            };
            if end > MAX_HEADER {
                return Err(LinkError::Protocol("a message header is too long".into()));
            }
            let header = std::str::from_utf8(&self.buffer[..end])
                .map_err(|_| LinkError::Protocol("a message header is not text".into()))?;
            let length = content_length(header)?;
            if length > MAX_BODY {
                return Err(LinkError::TooLarge(format!(
                    "a message of {length} bytes is larger than the {MAX_BODY} allowed"
                )));
            }
            let start = end + 4;
            if self.buffer.len() < start + length {
                break; // the rest of the body has not arrived
            }
            let body = String::from_utf8(self.buffer[start..start + length].to_vec())
                .map_err(|_| LinkError::Protocol("a message body is not UTF-8".into()))?;
            self.buffer.drain(..start + length);
            messages.push(body);
        }
        Ok(messages)
    }
}

fn content_length(header: &str) -> Result<usize> {
    let mut found = None;
    for line in header.split("\r\n") {
        let Some((name, value)) = line.split_once(':') else {
            return Err(LinkError::Protocol(format!(
                "a header line without a colon: {line:?}"
            )));
        };
        if name.trim().eq_ignore_ascii_case("content-length") {
            found = Some(value.trim().parse::<usize>().map_err(|_| {
                LinkError::Protocol(format!("a bad Content-Length: {:?}", value.trim()))
            })?);
        }
        // Content-Type and others are allowed and ignored.
    }
    found.ok_or_else(|| LinkError::Protocol("a message without Content-Length".into()))
}

fn find(haystack: &[u8], needle: &[u8]) -> Option<usize> {
    haystack.windows(needle.len()).position(|w| w == needle)
}
