//! Talking to language servers (stdio) and debug adapters (TCP): both speak JSON messages framed with a
//! `Content-Length` header. This crate frames and unframes them, starts the server process through the
//! supervisor, and hands whole messages (as text) to the app. It does not interpret them.

mod error;
mod frame;
mod link;

pub use error::{LinkError, Result};
pub use frame::{frame, Framer, MAX_BODY};
pub use link::{connect_tcp, start_stdio, Link};

#[cfg(test)]
mod tests;
