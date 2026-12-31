//! A Model Context Protocol server for ML Studio.
//!
//! The running app hosts it on the loopback address, behind a token. An agent reads a project freely (files, datasets,
//! models, runs, metrics); anything that writes, runs code or starts work waits for the person's answer in the app.
//! Nothing here has a rule of its own about projects: every tool is one command of `studio_host::api`, so the sandbox,
//! the project's approvals and the path checks apply exactly as they do to the window.

mod approvals;
mod config;
mod http;
mod manage;
pub mod protocol;
pub mod tools;
pub mod wire;

pub use approvals::{Decision, Pending};
pub use manage::Mcp;
