//! Running a tool to completion through the supervisor (every process is the
//! supervisor's), collecting or forwarding its output.

use std::time::Duration;

use supervisor::{ProcessInfo, ProcessState, SpawnRequest, StreamKind, Supervisor};
use tokio::sync::broadcast::error::RecvError;
use tokio_util::sync::CancellationToken;

use crate::error::{Result, RuntimeError};

#[derive(Debug, Clone)]
pub struct Captured {
    pub info: ProcessInfo,
    pub stdout: String,
    pub stderr: String,
}

impl Captured {
    pub fn success(&self) -> bool {
        self.info.state == ProcessState::Exited && self.info.exit_code == Some(0)
    }
    /// The last meaningful line of what the tool said (its reason for failing).
    pub fn reason(&self) -> String {
        self.stderr
            .lines()
            .rev()
            .chain(self.stdout.lines().rev())
            .map(str::trim)
            .find(|l| !l.is_empty())
            .unwrap_or("it gave no reason")
            .to_string()
    }
}

/// Runs to the end; `on_line` sees each line as it comes. Cancelling stops the
/// process (its whole group) and returns `Cancelled`.
pub async fn run(
    supervisor: &Supervisor,
    request: SpawnRequest,
    cancel: &CancellationToken,
    mut on_line: impl FnMut(&str) + Send,
) -> Result<Captured> {
    let id = supervisor.spawn(request).await?;
    let (replay, mut live) = supervisor.subscribe(&id)?;
    let mut stdout = Vec::new();
    let mut stderr = Vec::new();
    let mut pending = String::new();
    let mut last = None;
    let mut take = |chunk: &supervisor::Chunk, on_line: &mut dyn FnMut(&str)| {
        if last.is_some_and(|l| chunk.seq <= l) {
            return;
        }
        last = Some(chunk.seq);
        match chunk.stream {
            StreamKind::Stderr => stderr.extend_from_slice(&chunk.data),
            _ => stdout.extend_from_slice(&chunk.data),
        }
        pending.push_str(&String::from_utf8_lossy(&chunk.data));
        while let Some(at) = pending.find(['\n', '\r']) {
            let line: String = pending.drain(..=at).collect();
            let line = line.trim();
            if !line.is_empty() {
                on_line(line);
            }
        }
    };
    for chunk in &replay {
        take(chunk, &mut on_line);
    }
    let mut cancelled = false;
    let finished = {
        let supervisor = supervisor.clone();
        let id = id.clone();
        tokio::spawn(async move { supervisor.wait(&id).await })
    };
    tokio::pin!(finished);
    let info = loop {
        tokio::select! {
            done = &mut finished => break done.map_err(|e| RuntimeError::Failed(e.to_string()))??,
            chunk = live.recv() => match chunk {
                Ok(chunk) => take(&chunk, &mut on_line),
                Err(RecvError::Lagged(_)) => {}
                Err(RecvError::Closed) => {}
            },
            _ = cancel.cancelled(), if !cancelled => {
                cancelled = true;
                let _ = supervisor.stop_within(&id, Duration::from_secs(2));
            }
        }
    };
    // Whatever arrived between the last read and the end.
    while let Ok(chunk) = live.try_recv() {
        take(&chunk, &mut on_line);
    }
    if cancelled {
        return Err(RuntimeError::Cancelled);
    }
    Ok(Captured {
        info,
        stdout: String::from_utf8_lossy(&stdout).into_owned(),
        stderr: String::from_utf8_lossy(&stderr).into_owned(),
    })
}

/// A short tool that needs no cancelling (probes, listings).
pub async fn capture(supervisor: &Supervisor, request: SpawnRequest) -> Result<Captured> {
    run(supervisor, request, &CancellationToken::new(), |_| {}).await
}

/// Like `capture`, but feeds `input` to the tool's standard input and then closes it.
pub async fn capture_with_input(
    supervisor: &Supervisor,
    request: SpawnRequest,
    input: &[u8],
) -> Result<Captured> {
    let id = supervisor.spawn(request).await?;
    // A tool that ends before reading everything (a syntax error, a missing module) closes the pipe: that is
    // not our failure, its output says what happened.
    let _ = supervisor.write_stdin(&id, input).await;
    let _ = supervisor.close_stdin(&id).await;
    let info = supervisor.wait(&id).await?;
    let (replay, _) = supervisor.subscribe(&id)?;
    let text = |kind: StreamKind| {
        String::from_utf8_lossy(
            &replay
                .iter()
                .filter(|c| c.stream == kind)
                .flat_map(|c| c.data.clone())
                .collect::<Vec<u8>>(),
        )
        .into_owned()
    };
    Ok(Captured {
        info,
        stdout: text(StreamKind::Stdout),
        stderr: text(StreamKind::Stderr),
    })
}
