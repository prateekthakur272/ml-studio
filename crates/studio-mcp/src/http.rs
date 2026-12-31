//! The streamable-HTTP side: one endpoint, `/mcp`, on the loopback address, behind the token.

use std::sync::Arc;

use axum::extract::{DefaultBodyLimit, State};
use axum::http::{HeaderMap, HeaderValue, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::post;
use axum::Router;
use serde_json::{json, Value};
use tokio::sync::Notify;

use crate::manage::Mcp;
use crate::protocol;

const BODY_LIMIT: usize = 4 * 1024 * 1024;
const SESSION: &str = "mcp-session-id";

pub(crate) async fn serve(mcp: Mcp, listener: tokio::net::TcpListener, stop: Arc<Notify>) {
    let app = Router::new()
        .route("/mcp", post(rpc).delete(end).get(no_stream))
        .layer(DefaultBodyLimit::max(BODY_LIMIT))
        .with_state(mcp);
    let result = axum::serve(listener, app)
        .with_graceful_shutdown(async move { stop.notified().await })
        .await;
    if let Err(error) = result {
        tracing::warn!(%error, "the MCP server ended");
    }
}

fn status(code: StatusCode, message: &str) -> Response {
    (code, axum::Json(json!({"error": message}))).into_response()
}

/// A page in a browser must not be able to reach this: the Host and Origin must be this computer, and the token is needed.
fn allowed(mcp: &Mcp, headers: &HeaderMap) -> Result<(), Response> {
    let local = |value: &str| {
        let host = value
            .trim_start_matches("http://")
            .trim_start_matches("https://");
        let host = host.split('/').next().unwrap_or("");
        let name = host.rsplit_once(':').map(|(n, _)| n).unwrap_or(host);
        matches!(name, "127.0.0.1" | "localhost" | "[::1]")
    };
    if let Some(host) = headers.get("host").and_then(|v| v.to_str().ok()) {
        if !local(host) {
            return Err(status(StatusCode::FORBIDDEN, "Not this computer."));
        }
    }
    if let Some(origin) = headers.get("origin").and_then(|v| v.to_str().ok()) {
        if !local(origin) {
            return Err(status(StatusCode::FORBIDDEN, "A web page cannot use this."));
        }
    }
    let given = headers
        .get("authorization")
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
        .unwrap_or("");
    if !mcp.token_matches(given) {
        return Err(status(
            StatusCode::UNAUTHORIZED,
            "Send the token from ML Studio's Agents settings as a Bearer token.",
        ));
    }
    Ok(())
}

async fn no_stream() -> Response {
    status(
        StatusCode::METHOD_NOT_ALLOWED,
        "This server does not stream to the client.",
    )
}

async fn end(State(mcp): State<Mcp>, headers: HeaderMap) -> Response {
    if let Err(response) = allowed(&mcp, &headers) {
        return response;
    }
    if let Some(id) = headers.get(SESSION).and_then(|v| v.to_str().ok()) {
        mcp.end_session(id);
    }
    StatusCode::OK.into_response()
}

async fn rpc(State(mcp): State<Mcp>, headers: HeaderMap, body: String) -> Response {
    if let Err(response) = allowed(&mcp, &headers) {
        return response;
    }
    let Ok(message) = serde_json::from_str::<Value>(&body) else {
        return json_response(
            json!({"jsonrpc": "2.0", "id": null, "error": {"code": -32700, "message": "Not JSON."}}),
            None,
        );
    };
    let session = headers
        .get(SESSION)
        .and_then(|v| v.to_str().ok())
        .map(String::from);
    // `initialize` begins a session; every other message belongs to one.
    let is_initialize = |m: &Value| m.get("method").and_then(Value::as_str) == Some("initialize");
    if !message.is_array() && is_initialize(&message) {
        let params = message.get("params").cloned().unwrap_or(Value::Null);
        let (result, client) = protocol::initialize(&params);
        let id = mcp.new_session(&client);
        let answer = json!({"jsonrpc": "2.0", "id": message.get("id"), "result": result});
        return json_response(answer, Some(&id));
    }
    let Some(client) = session.as_deref().and_then(|s| mcp.touch(s)) else {
        return status(
            StatusCode::NOT_FOUND,
            "No such session: send initialize first.",
        );
    };
    let messages = match message {
        Value::Array(list) => list,
        one => vec![one],
    };
    let mut answers = vec![];
    for one in messages {
        if let Some(answer) = protocol::handle(&mcp, &client, one).await {
            answers.push(answer);
        }
    }
    match answers.len() {
        0 => StatusCode::ACCEPTED.into_response(),
        1 => json_response(answers.remove(0), None),
        _ => json_response(Value::Array(answers), None),
    }
}

fn json_response(value: Value, session: Option<&str>) -> Response {
    let mut response = axum::Json(value).into_response();
    if let Some(id) = session {
        if let Ok(v) = HeaderValue::from_str(id) {
            response.headers_mut().insert(SESSION, v);
        }
    }
    response
}
