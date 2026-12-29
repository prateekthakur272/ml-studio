//! Bounded output. A process that prints without end must not be able to use
//! unbounded memory, and a slow reader must not be able to stall the process:
//! the newest output is kept, the oldest dropped (and counted), and a
//! subscriber that falls behind skips ahead.

use std::collections::VecDeque;
use std::sync::Mutex;

use tokio::sync::broadcast;

use crate::types::{Chunk, StreamKind};

/// Chunks queued per subscriber before it starts skipping (each is at most
/// `MAX_CHUNK` bytes, so a subscriber holds at most about 8 MiB).
const SUBSCRIBER_QUEUE: usize = 1024;
pub const MAX_CHUNK: usize = 8 * 1024;

pub struct OutputBuffer {
    inner: Mutex<Inner>,
    tx: broadcast::Sender<Chunk>,
}

struct Inner {
    chunks: VecDeque<Chunk>,
    bytes: usize,
    capacity: usize,
    next_seq: u64,
    dropped: u64,
}

impl OutputBuffer {
    pub fn new(capacity: usize) -> Self {
        let (tx, _) = broadcast::channel(SUBSCRIBER_QUEUE);
        Self {
            inner: Mutex::new(Inner {
                chunks: VecDeque::new(),
                bytes: 0,
                capacity,
                next_seq: 0,
                dropped: 0,
            }),
            tx,
        }
    }

    /// Stores output, split into chunks of at most `MAX_CHUNK`.
    pub fn push(&self, stream: StreamKind, data: &[u8]) {
        for piece in data.chunks(MAX_CHUNK) {
            let chunk = {
                let mut inner = self.inner.lock().unwrap();
                let chunk = Chunk {
                    seq: inner.next_seq,
                    stream,
                    data: piece.to_vec(),
                };
                inner.next_seq += 1;
                inner.bytes += piece.len();
                inner.chunks.push_back(chunk.clone());
                while inner.bytes > inner.capacity {
                    match inner.chunks.pop_front() {
                        Some(old) => {
                            inner.bytes -= old.data.len();
                            inner.dropped += old.data.len() as u64;
                        }
                        None => break,
                    }
                }
                chunk
            };
            // No subscribers is normal.
            let _ = self.tx.send(chunk);
        }
    }

    /// What is kept so far, plus a receiver for what comes next. Taken under
    /// one lock, so nothing is missed or repeated between the two.
    pub fn subscribe(&self) -> (Vec<Chunk>, broadcast::Receiver<Chunk>) {
        let inner = self.inner.lock().unwrap();
        let receiver = self.tx.subscribe();
        (inner.chunks.iter().cloned().collect(), receiver)
    }

    pub fn dropped_bytes(&self) -> u64 {
        self.inner.lock().unwrap().dropped
    }
}
