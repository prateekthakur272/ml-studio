use std::time::Duration;

use supervisor::{Config, ProcessType, SpawnRequest, Supervisor};
use tokio::io::{AsyncReadExt, AsyncWriteExt};

use crate::*;

// -- framing -----------------------------------------------------------------------------------

#[test]
fn a_message_is_framed_with_its_byte_length_not_its_character_count() {
    let bytes = frame("{\"a\":\"é\"}");
    let text = String::from_utf8(bytes).unwrap();
    assert!(text.starts_with("Content-Length: 10\r\n\r\n"), "{text:?}");
}

#[test]
fn messages_split_anywhere_or_joined_together_are_found() {
    let one = frame("{\"id\":1}");
    let two = frame("{\"id\":2,\"x\":\"é\"}");
    let stream: Vec<u8> = [one.clone(), two.clone()].concat();
    // Every way of cutting the stream in two gives the same messages.
    for cut in 0..stream.len() {
        let mut framer = Framer::new();
        let mut got = framer.push(&stream[..cut]).unwrap();
        got.extend(framer.push(&stream[cut..]).unwrap());
        assert_eq!(
            got,
            vec![
                "{\"id\":1}".to_string(),
                "{\"id\":2,\"x\":\"é\"}".to_string()
            ],
            "cut at {cut}"
        );
    }
    // One byte at a time.
    let mut framer = Framer::new();
    let mut got = vec![];
    for b in &stream {
        got.extend(framer.push(&[*b]).unwrap());
    }
    assert_eq!(got.len(), 2);
    // Both at once.
    assert_eq!(Framer::new().push(&stream).unwrap().len(), 2);
}

#[test]
fn other_headers_and_any_case_are_accepted() {
    let raw =
        b"content-length: 2\r\nContent-Type: application/vscode-jsonrpc; charset=utf-8\r\n\r\n{}";
    assert_eq!(Framer::new().push(raw).unwrap(), vec!["{}".to_string()]);
}

#[test]
fn a_malformed_stream_is_an_error_not_a_guess() {
    for bad in [
        &b"Content-Length: abc\r\n\r\n{}"[..],
        b"Content-Length: -1\r\n\r\n{}",
        b"X-Other: 1\r\n\r\n{}",
        b"no colon here\r\n\r\n{}",
        b"Content-Length: 2\r\n\r\n\xff\xfe",
    ] {
        assert!(
            matches!(Framer::new().push(bad), Err(LinkError::Protocol(_))),
            "{:?}",
            String::from_utf8_lossy(bad)
        );
    }
}

#[test]
fn oversized_headers_and_bodies_are_refused_before_they_are_buffered() {
    let mut framer = Framer::new();
    assert!(matches!(
        framer.push(&vec![b'a'; 5000]),
        Err(LinkError::Protocol(_))
    ));
    let huge = format!("Content-Length: {}\r\n\r\n", MAX_BODY + 1);
    assert!(matches!(
        Framer::new().push(huge.as_bytes()),
        Err(LinkError::TooLarge(_))
    ));
}

#[test]
fn an_incomplete_message_waits() {
    let mut framer = Framer::new();
    assert!(framer
        .push(b"Content-Length: 7\r\n\r\n{\"a\":")
        .unwrap()
        .is_empty());
    assert!(
        framer.push(b"1").unwrap().is_empty(),
        "6 of 7 bytes is still not a message"
    );
    assert_eq!(framer.push(b"}").unwrap(), vec!["{\"a\":1}".to_string()]);
}

// -- a program on standard input and output -------------------------------------------------------

/// Echoes every framed message back, wrapped, so the test sees both directions.
const ECHO: &str = r#"
import sys
inp, out = sys.stdin.buffer, sys.stdout.buffer
while True:
    header = b""
    while not header.endswith(b"\r\n\r\n"):
        c = inp.read(1)
        if not c:
            sys.exit(0)
        header += c
    n = int(header.split(b":")[1].strip())
    body = inp.read(n)
    reply = b'{"echo":' + body + b'}'
    out.write(b"Content-Length: %d\r\n\r\n" % len(reply) + reply)
    out.flush()
"#;

fn python() -> String {
    for c in [
        "/opt/homebrew/bin/python3",
        "/usr/bin/python3",
        "/usr/local/bin/python3",
    ] {
        if std::path::Path::new(c).is_file() {
            return c.into();
        }
    }
    panic!("no python3");
}

#[tokio::test]
async fn a_server_on_stdio_gets_messages_and_answers_them() {
    let sup = Supervisor::new(Config::default());
    let request = SpawnRequest::new(ProcessType::Python, python()).args(["-u", "-c", ECHO]);
    let (link, mut rx) = start_stdio(&sup, request).await.unwrap();
    for i in 0..5 {
        link.send(&format!("{{\"id\":{i}}}")).await.unwrap();
    }
    for i in 0..5 {
        let got = tokio::time::timeout(Duration::from_secs(10), rx.recv())
            .await
            .unwrap()
            .unwrap();
        assert_eq!(got, format!("{{\"echo\":{{\"id\":{i}}}}}"));
    }
    // A large message goes through whole.
    let big = format!("{{\"data\":\"{}\"}}", "x".repeat(300_000));
    link.send(&big).await.unwrap();
    let got = tokio::time::timeout(Duration::from_secs(10), rx.recv())
        .await
        .unwrap()
        .unwrap();
    assert_eq!(got.len(), big.len() + "{\"echo\":}".len());
    let id = link.process_id().unwrap().to_string();
    link.stop();
    sup.wait(&id).await.unwrap();
    assert!(matches!(link.send("{}").await, Err(LinkError::Closed)));
}

#[tokio::test]
async fn the_channel_closes_when_the_server_ends() {
    let sup = Supervisor::new(Config::default());
    let request = SpawnRequest::new(ProcessType::Python, python()).args(["-c", "pass"]);
    let (_link, mut rx) = start_stdio(&sup, request).await.unwrap();
    assert!(tokio::time::timeout(Duration::from_secs(10), rx.recv())
        .await
        .unwrap()
        .is_none());
}

#[tokio::test]
async fn garbage_on_stdout_closes_the_channel_instead_of_being_guessed_at() {
    let sup = Supervisor::new(Config::default());
    let request = SpawnRequest::new(ProcessType::Python, python()).args([
        "-c",
        "import sys,time; sys.stdout.write('hello\\r\\n\\r\\n'); sys.stdout.flush(); time.sleep(5)",
    ]);
    let (link, mut rx) = start_stdio(&sup, request).await.unwrap();
    assert!(tokio::time::timeout(Duration::from_secs(10), rx.recv())
        .await
        .unwrap()
        .is_none());
    link.stop();
}

// -- a program on a TCP port ----------------------------------------------------------------------------

#[tokio::test]
async fn a_tcp_link_waits_for_the_server_to_start_listening() {
    let port = {
        let l = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        l.local_addr().unwrap().port()
    };
    // The server starts listening only after the client has begun trying.
    tokio::spawn(async move {
        tokio::time::sleep(Duration::from_millis(400)).await;
        let listener = tokio::net::TcpListener::bind(("127.0.0.1", port))
            .await
            .unwrap();
        let (mut socket, _) = listener.accept().await.unwrap();
        let mut buf = vec![0u8; 4096];
        let n = socket.read(&mut buf).await.unwrap();
        let sent = Framer::new().push(&buf[..n]).unwrap();
        let reply = format!("{{\"seen\":{}}}", sent[0]);
        // Two messages in one write, split in the middle of the second.
        let bytes = [frame(&reply), frame("{\"event\":\"x\"}")].concat();
        let cut = bytes.len() - 5;
        socket.write_all(&bytes[..cut]).await.unwrap();
        tokio::time::sleep(Duration::from_millis(50)).await;
        socket.write_all(&bytes[cut..]).await.unwrap();
    });
    let (link, mut rx) = connect_tcp(port, Duration::from_secs(5)).await.unwrap();
    link.send("{\"seq\":1}").await.unwrap();
    assert_eq!(rx.recv().await.unwrap(), "{\"seen\":{\"seq\":1}}");
    assert_eq!(rx.recv().await.unwrap(), "{\"event\":\"x\"}");
    assert!(link.process_id().is_none());
}

#[tokio::test]
async fn nothing_listening_is_reported_after_the_patience_runs_out() {
    // Port 1 is reserved: nothing listens there, so the connection is refused (and no other test can take it).
    let started = std::time::Instant::now();
    let error = connect_tcp(1, Duration::from_millis(300))
        .await
        .err()
        .unwrap();
    assert!(matches!(error, LinkError::Connect(_)), "{error}");
    assert!(started.elapsed() < Duration::from_secs(3));
}

#[tokio::test]
async fn oversized_messages_are_not_sent() {
    let sup = Supervisor::new(Config::default());
    let request = SpawnRequest::new(ProcessType::Python, python()).args(["-u", "-c", ECHO]);
    let (link, _rx) = start_stdio(&sup, request).await.unwrap();
    let too_big = "x".repeat(MAX_BODY + 1);
    assert!(matches!(
        link.send(&too_big).await,
        Err(LinkError::TooLarge(_))
    ));
    link.stop();
}
