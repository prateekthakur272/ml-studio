//! The Jupyter messaging protocol's framing: a multipart message of identities, the delimiter `<IDS|MSG>`, an HMAC-SHA256
//! signature (hex), and four JSON parts (header, parent header, metadata, content). A message whose signature is not
//! ours is refused: the key is in the connection file, which only the kernel and this process can read.

use bytes::Bytes;
use hmac::{Hmac, Mac};
use serde_json::{json, Value};
use sha2::Sha256;
use zeromq::ZmqMessage;

pub const DELIMITER: &[u8] = b"<IDS|MSG>";
const PROTOCOL: &str = "5.3";

/// A message from the kernel, checked.
#[derive(Debug, Clone, PartialEq)]
pub struct Incoming {
    pub msg_type: String,
    /// The `msg_id` of the request it answers.
    pub parent_id: String,
    pub content: Value,
}

pub fn new_id() -> String {
    uuid::Uuid::new_v4().simple().to_string()
}

fn mac(key: &[u8]) -> Hmac<Sha256> {
    <Hmac<Sha256> as Mac>::new_from_slice(key).expect("any key length")
}

/// The signature over the four JSON parts.
pub fn sign(key: &[u8], parts: [&[u8]; 4]) -> String {
    let mut mac = mac(key);
    for part in parts {
        mac.update(part);
    }
    hex::encode(mac.finalize().into_bytes())
}

/// `YYYY-MM-DDTHH:MM:SS.ffffffZ` for now.
fn now_iso() -> String {
    let d = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default();
    let secs = d.as_secs() as i64;
    let (days, rem) = (secs.div_euclid(86400), secs.rem_euclid(86400));
    // Civil date from days since 1970-01-01.
    let z = days + 719468;
    let era = z.div_euclid(146097);
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    format!(
        "{year:04}-{month:02}-{day:02}T{:02}:{:02}:{:02}.{:06}Z",
        rem / 3600,
        rem % 3600 / 60,
        rem % 60,
        d.subsec_micros()
    )
}

/// A request to send on a channel the kernel listens on; returns its `msg_id` and the frames.
pub fn encode(key: &[u8], session: &str, msg_type: &str, content: &Value) -> (String, ZmqMessage) {
    let id = new_id();
    let header = json!({
        "msg_id": id,
        "session": session,
        "username": "ml-studio",
        "date": now_iso(),
        "msg_type": msg_type,
        "version": PROTOCOL,
    });
    let parts: [Vec<u8>; 4] = [
        header.to_string().into_bytes(),
        b"{}".to_vec(),
        b"{}".to_vec(),
        content.to_string().into_bytes(),
    ];
    let signature = sign(key, [&parts[0], &parts[1], &parts[2], &parts[3]]);
    let mut frames: Vec<Bytes> = vec![
        Bytes::from_static(DELIMITER),
        Bytes::from(signature.into_bytes()),
    ];
    frames.extend(parts.into_iter().map(Bytes::from));
    (
        id,
        ZmqMessage::try_from(frames).expect("a message has frames"),
    )
}

/// What the kernel sent, if it is signed with our key and well formed.
pub fn decode(key: &[u8], message: &ZmqMessage) -> Option<Incoming> {
    let frames: Vec<&Bytes> = message.iter().collect();
    let at = frames.iter().position(|f| f.as_ref() == DELIMITER)?;
    let signature = hex::decode(frames.get(at + 1)?).ok()?;
    let parts = [
        frames.get(at + 2)?,
        frames.get(at + 3)?,
        frames.get(at + 4)?,
        frames.get(at + 5)?,
    ];
    let mut check = mac(key);
    for part in parts {
        check.update(part);
    }
    check.verify_slice(&signature).ok()?;
    let header: Value = serde_json::from_slice(parts[0]).ok()?;
    let parent: Value = serde_json::from_slice(parts[1]).ok()?;
    let content: Value = serde_json::from_slice(parts[3]).ok()?;
    Some(Incoming {
        msg_type: header.get("msg_type")?.as_str()?.to_string(),
        parent_id: parent
            .get("msg_id")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string(),
        content,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// What a kernel would send back: the same framing, with a parent and an identity in front.
    fn reply(key: &[u8], msg_type: &str, parent: &str, content: Value) -> ZmqMessage {
        let parts: [Vec<u8>; 4] = [
            json!({"msg_id": "k1", "msg_type": msg_type})
                .to_string()
                .into_bytes(),
            json!({"msg_id": parent}).to_string().into_bytes(),
            b"{}".to_vec(),
            content.to_string().into_bytes(),
        ];
        let signature = sign(key, [&parts[0], &parts[1], &parts[2], &parts[3]]);
        let mut frames: Vec<Bytes> = vec![
            Bytes::from_static(b"kernel.topic"),
            Bytes::from_static(DELIMITER),
            Bytes::from(signature.into_bytes()),
        ];
        frames.extend(parts.into_iter().map(Bytes::from));
        ZmqMessage::try_from(frames).unwrap()
    }

    #[test]
    fn a_request_is_signed_and_framed_as_the_protocol_says() {
        let (id, message) = encode(b"secret", "s1", "execute_request", &json!({"code": "1+1"}));
        let frames: Vec<&Bytes> = message.iter().collect();
        assert_eq!(frames.len(), 6);
        assert_eq!(frames[0].as_ref(), DELIMITER);
        let header: Value = serde_json::from_slice(frames[2]).unwrap();
        assert_eq!(header["msg_id"], id.as_str());
        assert_eq!(header["msg_type"], "execute_request");
        assert_eq!(header["session"], "s1");
        assert!(header["date"].as_str().unwrap().ends_with('Z'));
        assert_eq!(
            serde_json::from_slice::<Value>(frames[5]).unwrap()["code"],
            "1+1"
        );
        // The signature is over the four parts, in order, with our key.
        let expect = sign(b"secret", [frames[2], frames[3], frames[4], frames[5]]);
        assert_eq!(frames[1].as_ref(), expect.as_bytes());
        assert_ne!(
            expect,
            sign(b"another", [frames[2], frames[3], frames[4], frames[5]])
        );
    }

    #[test]
    fn a_signed_reply_is_read_and_one_with_another_key_or_altered_is_refused() {
        let good = reply(
            b"k",
            "stream",
            "req-1",
            json!({"name": "stdout", "text": "hi"}),
        );
        let got = decode(b"k", &good).unwrap();
        assert_eq!(
            (got.msg_type.as_str(), got.parent_id.as_str()),
            ("stream", "req-1")
        );
        assert_eq!(got.content["text"], "hi");
        assert!(decode(b"other", &good).is_none(), "another key");
        // A part changed after signing.
        let mut frames = good.into_vec();
        frames[6] = Bytes::from(json!({"name": "stdout", "text": "evil"}).to_string());
        assert!(decode(b"k", &ZmqMessage::try_from(frames).unwrap()).is_none());
        // No delimiter, a short message and garbage are not messages.
        assert!(decode(b"k", &ZmqMessage::from("x")).is_none());
        assert!(decode(
            b"k",
            &ZmqMessage::try_from(vec![Bytes::from_static(DELIMITER)]).unwrap()
        )
        .is_none());
    }

    #[test]
    fn the_date_is_a_real_utc_time() {
        let text = now_iso();
        assert_eq!(text.len(), 27, "{text}");
        assert!(text.starts_with("20"));
    }
}
