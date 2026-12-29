use std::sync::Arc;
use std::time::Duration;

use supervisor::{ProcessId, SpawnRequest, StreamKind, Supervisor};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::tcp::OwnedWriteHalf;
use tokio::sync::{broadcast::error::RecvError, mpsc, Mutex};

use crate::error::{LinkError, Result};
use crate::frame::{frame, Framer, MAX_BODY};

enum Writer {
    Process {
        supervisor: Supervisor,
        id: ProcessId,
    },
    Tcp(Mutex<OwnedWriteHalf>),
}

/// A connection to a language server or a debug adapter: send a message, receive messages from the channel
/// returned when it was made. The channel closes when the other side goes away or the stream is corrupt.
#[derive(Clone)]
pub struct Link {
    writer: Arc<Writer>,
}

impl Link {
    pub async fn send(&self, body: &str) -> Result<()> {
        if body.len() > MAX_BODY {
            return Err(LinkError::TooLarge(
                "that message is too large to send".into(),
            ));
        }
        let bytes = frame(body);
        match &*self.writer {
            Writer::Process { supervisor, id } => supervisor
                .write_stdin(id, &bytes)
                .await
                .map_err(|_| LinkError::Closed),
            Writer::Tcp(half) => {
                let mut half = half.lock().await;
                half.write_all(&bytes)
                    .await
                    .map_err(|_| LinkError::Closed)?;
                half.flush().await.map_err(|_| LinkError::Closed)
            }
        }
    }

    /// The process behind the link, if it is one.
    pub fn process_id(&self) -> Option<&str> {
        match &*self.writer {
            Writer::Process { id, .. } => Some(id),
            Writer::Tcp(_) => None,
        }
    }

    /// Stops the process (a language server); a TCP link just closes when dropped.
    pub fn stop(&self) {
        if let Writer::Process { supervisor, id } = &*self.writer {
            let _ = supervisor.stop_within(id, Duration::from_secs(2));
        }
    }
}

/// Starts a program that speaks framed JSON on its standard input and output.
pub async fn start_stdio(
    supervisor: &Supervisor,
    request: SpawnRequest,
) -> Result<(Link, mpsc::Receiver<String>)> {
    let id = supervisor
        .spawn(request)
        .await
        .map_err(|e| LinkError::Start(e.to_string()))?;
    let (replay, mut live) = supervisor
        .subscribe(&id)
        .map_err(|e| LinkError::Start(e.to_string()))?;
    let (tx, rx) = mpsc::channel(1024);
    let watcher = supervisor.clone();
    let watched = id.clone();
    tokio::spawn(async move {
        let (supervisor, id) = (watcher, watched);
        let mut framer = Framer::new();
        let mut last = None;
        let mut feed =
            |chunk: &supervisor::Chunk, framer: &mut Framer| -> Option<Result<Vec<String>>> {
                if chunk.stream == StreamKind::Stderr || last.is_some_and(|l| chunk.seq <= l) {
                    return None;
                }
                last = Some(chunk.seq);
                Some(framer.push(&chunk.data))
            };
        for chunk in &replay {
            if let Some(result) = feed(chunk, &mut framer) {
                match result {
                    Ok(messages) => {
                        for m in messages {
                            if tx.send(m).await.is_err() {
                                return;
                            }
                        }
                    }
                    Err(_) => return,
                }
            }
        }
        // The process ending is what closes the channel: its output buffer outlives it.
        let ended = {
            let supervisor = supervisor.clone();
            let id = id.clone();
            tokio::spawn(async move { supervisor.wait(&id).await })
        };
        tokio::pin!(ended);
        let mut finished = false;
        loop {
            let chunk = if finished {
                // What is still queued is read, then the channel closes.
                match live.try_recv() {
                    Ok(chunk) => Ok(chunk),
                    Err(_) => return,
                }
            } else {
                tokio::select! {
                    chunk = live.recv() => chunk,
                    _ = &mut ended => {
                        finished = true;
                        continue;
                    }
                }
            };
            match chunk {
                Ok(chunk) => match feed(&chunk, &mut framer) {
                    Some(Ok(messages)) => {
                        for m in messages {
                            if tx.send(m).await.is_err() {
                                return;
                            }
                        }
                    }
                    Some(Err(error)) => {
                        tracing::warn!(%error, "a language server sent a malformed stream");
                        return;
                    }
                    None => {}
                },
                // Bytes were dropped: the framing can no longer be trusted. Closing the channel tells the app.
                Err(RecvError::Lagged(_)) | Err(RecvError::Closed) => return,
            }
        }
    });
    Ok((
        Link {
            writer: Arc::new(Writer::Process {
                supervisor: supervisor.clone(),
                id,
            }),
        },
        rx,
    ))
}

/// Connects to a program that is (about to be) listening on a loopback port, trying again for `patience`
/// (a debug adapter needs a moment to start).
pub async fn connect_tcp(port: u16, patience: Duration) -> Result<(Link, mpsc::Receiver<String>)> {
    let deadline = tokio::time::Instant::now() + patience;
    let stream = loop {
        match tokio::net::TcpStream::connect(("127.0.0.1", port)).await {
            Ok(s) => break s,
            Err(e) if tokio::time::Instant::now() >= deadline => {
                return Err(LinkError::Connect(format!(
                    "could not connect to port {port}: {e}"
                )));
            }
            Err(_) => tokio::time::sleep(Duration::from_millis(50)).await,
        }
    };
    let (mut read, write) = stream.into_split();
    let (tx, rx) = mpsc::channel(1024);
    tokio::spawn(async move {
        let mut framer = Framer::new();
        let mut buffer = vec![0u8; 16 * 1024];
        loop {
            match read.read(&mut buffer).await {
                Ok(0) | Err(_) => return,
                Ok(n) => match framer.push(&buffer[..n]) {
                    Ok(messages) => {
                        for m in messages {
                            if tx.send(m).await.is_err() {
                                return;
                            }
                        }
                    }
                    Err(error) => {
                        tracing::warn!(%error, "a debug adapter sent a malformed stream");
                        return;
                    }
                },
            }
        }
    });
    Ok((
        Link {
            writer: Arc::new(Writer::Tcp(Mutex::new(write))),
        },
        rx,
    ))
}
