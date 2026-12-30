//! What a kernel's messages become: the events a cell's run reports (one JSON object each, `type` first).
//!
//!   input    {execution_count}
//!   stream   {name: stdout|stderr, text}
//!   display  {data: {mime: value}, display_id?, update?}
//!   result   {data: {mime: value}, execution_count}
//!   error    {ename, evalue, traceback: [text]}
//!   clear    {wait}
//!   truncated {}                  further output was dropped (too much)
//!   done     {status: ok|error|aborted|dead, execution_count}

use serde_json::{json, Map, Value};

/// The event for one iopub message of a run, or `None` for a message that is not output (status, comms...).
pub fn event(msg_type: &str, content: &Value) -> Option<Value> {
    let text = |key: &str, fallback: &str| {
        content
            .get(key)
            .and_then(Value::as_str)
            .unwrap_or(fallback)
            .to_string()
    };
    let data = || content.get("data").cloned().unwrap_or_else(|| json!({}));
    match msg_type {
        "stream" => Some(json!({
            "type": "stream",
            "name": text("name", "stdout"),
            "text": content.get("text")?.as_str()?,
        })),
        "execute_input" => Some(json!({
            "type": "input",
            "execution_count": content.get("execution_count").cloned().unwrap_or(Value::Null),
        })),
        "display_data" | "update_display_data" => {
            let mut out = Map::new();
            out.insert("type".into(), json!("display"));
            out.insert("data".into(), data());
            if let Some(id) = content
                .get("transient")
                .and_then(|t| t.get("display_id"))
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
            {
                out.insert("display_id".into(), json!(id));
            }
            if msg_type == "update_display_data" {
                out.insert("update".into(), json!(true));
            }
            Some(Value::Object(out))
        }
        "execute_result" => Some(json!({
            "type": "result",
            "data": data(),
            "execution_count": content.get("execution_count").cloned().unwrap_or(Value::Null),
        })),
        "error" => Some(json!({
            "type": "error",
            "ename": text("ename", ""),
            "evalue": text("evalue", ""),
            "traceback": content.get("traceback").cloned().unwrap_or_else(|| json!([])),
        })),
        "clear_output" => Some(json!({
            "type": "clear",
            "wait": content.get("wait").and_then(Value::as_bool).unwrap_or(false),
        })),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_kind_of_output_becomes_its_event() {
        assert_eq!(
            event("stream", &json!({"name": "stderr", "text": "x"})).unwrap(),
            json!({"type": "stream", "name": "stderr", "text": "x"})
        );
        assert_eq!(
            event("stream", &json!({"text": "x"})).unwrap()["name"],
            "stdout"
        );
        assert!(
            event("stream", &json!({"name": "stdout"})).is_none(),
            "no text, no event"
        );
        assert_eq!(
            event("execute_input", &json!({"execution_count": 3})).unwrap(),
            json!({"type": "input", "execution_count": 3})
        );
        let shown = event(
            "display_data",
            &json!({"data": {"text/plain": "a"}, "transient": {"display_id": "d1"}}),
        )
        .unwrap();
        assert_eq!(shown["display_id"], "d1");
        assert!(shown.get("update").is_none());
        assert_eq!(
            event(
                "update_display_data",
                &json!({"data": {}, "transient": {"display_id": "d1"}})
            )
            .unwrap()["update"],
            true
        );
        assert_eq!(
            event(
                "execute_result",
                &json!({"data": {"text/plain": "2"}, "execution_count": 4})
            )
            .unwrap(),
            json!({"type": "result", "data": {"text/plain": "2"}, "execution_count": 4})
        );
        assert_eq!(
            event(
                "error",
                &json!({"ename": "ValueError", "evalue": "bad", "traceback": ["t"]})
            )
            .unwrap(),
            json!({"type": "error", "ename": "ValueError", "evalue": "bad", "traceback": ["t"]})
        );
        assert_eq!(
            event("clear_output", &json!({"wait": true})).unwrap(),
            json!({"type": "clear", "wait": true})
        );
        for other in ["status", "comm_open", "execute_reply", "shutdown_reply"] {
            assert!(event(other, &json!({})).is_none(), "{other}");
        }
    }
}
