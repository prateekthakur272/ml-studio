//! The dataset explorer's side: tabular files read in place by the project's table service (DuckDB).
//! Only a page of rows crosses to the UI, never a whole table.

use std::path::Path;

use serde::{Deserialize, Serialize};
use serde_json::Value;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;
use workers::proto::runtime::v1::table_service_client::TableServiceClient;
use workers::proto::runtime::v1::{DescribeTableRequest, ProfileTableRequest, ReadPageRequest};
use workers::Role;

use crate::services::{map_worker, spec_for};
use crate::{App, AppState};

type Reply<T> = Result<T, AppError>;

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TableColumn {
    pub name: String,
    #[serde(rename = "type")]
    #[ts(rename = "type")]
    pub kind: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TableDescription {
    pub format: String,
    #[ts(type = "number")]
    pub size_bytes: u64,
    #[ts(type = "number")]
    pub row_count: u64,
    pub columns: Vec<TableColumn>,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TableSort {
    pub column: String,
    #[serde(default)]
    pub descending: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TableFilter {
    pub column: String,
    /// eq, ne, lt, le, gt, ge, contains, startswith, isnull, notnull
    pub op: String,
    #[serde(default)]
    #[ts(optional, type = "string | number | boolean | null")]
    pub value: Option<Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TableQuery {
    #[ts(type = "number")]
    pub offset: u64,
    #[ts(type = "number")]
    pub limit: u32,
    #[serde(default)]
    #[ts(optional)]
    pub sort: Option<TableSort>,
    #[serde(default)]
    #[ts(optional)]
    pub search: Option<String>,
    #[serde(default)]
    pub filters: Vec<TableFilter>,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TablePage {
    pub columns: Vec<TableColumn>,
    #[ts(type = "Array<Array<unknown>>")]
    pub rows: Vec<Vec<Value>>,
    /// Rows that match the filters (not only this page).
    #[ts(type = "number")]
    pub total: u64,
    #[ts(type = "number")]
    pub offset: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Histogram {
    pub start: f64,
    pub width: f64,
    #[ts(type = "Array<number>")]
    pub counts: Vec<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TopValue {
    #[ts(type = "unknown")]
    pub value: Value,
    #[ts(type = "number")]
    pub count: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ColumnProfile {
    pub name: String,
    #[serde(rename = "type")]
    #[ts(rename = "type")]
    pub kind: String,
    #[ts(type = "number")]
    pub count: u64,
    #[ts(type = "number")]
    pub nulls: u64,
    #[ts(type = "number")]
    pub distinct: u64,
    #[serde(default)]
    #[ts(type = "unknown")]
    pub min: Option<Value>,
    #[serde(default)]
    #[ts(type = "unknown")]
    pub max: Option<Value>,
    #[serde(default)]
    pub mean: Option<f64>,
    #[serde(default)]
    pub std: Option<f64>,
    #[serde(default)]
    pub q25: Option<f64>,
    #[serde(default)]
    pub median: Option<f64>,
    #[serde(default)]
    pub q75: Option<f64>,
    #[serde(default)]
    pub histogram: Option<Histogram>,
    #[serde(default)]
    pub top: Option<Vec<TopValue>>,
    #[serde(default)]
    pub min_length: Option<u64>,
    #[serde(default)]
    pub max_length: Option<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TableProfile {
    #[ts(type = "number")]
    pub row_count: u64,
    #[ts(type = "number")]
    pub duplicate_rows: u64,
    pub columns: Vec<ColumnProfile>,
}

/// A file inside the project (relative path) or one the person chose elsewhere (absolute): the table
/// service reads it, read-only, and only if it is a table format.
async fn resolve(state: &AppState, project_id: &str, path: &str) -> Reply<String> {
    if Path::new(path).is_absolute() {
        crate::access::require(&state.core, project_id, &[path.to_string()]).await?;
        return Ok(path.to_string());
    }
    let project = state.core.projects.get(project_id).await?;
    let workspace = files::Workspace::new(Path::new(&project.root_path))
        .map_err(|e| AppError::new(ErrorCode::NotFound, e.to_string()))?;
    let full = workspace
        .resolve(path)
        .map_err(|e| AppError::invalid(e.to_string()))?;
    Ok(full.display().to_string())
}

fn status(s: tonic::Status) -> AppError {
    let code = match s.code() {
        tonic::Code::InvalidArgument | tonic::Code::FailedPrecondition => ErrorCode::InvalidRequest,
        tonic::Code::NotFound => ErrorCode::NotFound,
        _ => ErrorCode::Internal,
    };
    AppError::new(code, s.message().to_string())
}

fn parse<T: for<'de> Deserialize<'de>>(json: &str) -> Reply<T> {
    serde_json::from_str(json).map_err(|e| {
        AppError::new(
            ErrorCode::Internal,
            "The table service sent an answer this version cannot read.",
        )
        .with_details(e)
    })
}

async fn client(
    app: &App,
    state: &AppState,
    project_id: &str,
) -> Reply<(
    TableServiceClient<
        tonic::service::interceptor::InterceptedService<tonic::transport::Channel, workers::Auth>,
    >,
    workers::Lease,
)> {
    let spec = spec_for(app, state, project_id, Role::Tables).await?;
    let lease = state.workers.get(&spec, None).await.map_err(map_worker)?;
    let client = TableServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth())
        .max_decoding_message_size(32 << 20);
    Ok((client, lease))
}

pub async fn table_describe(
    app: &App,
    project_id: String,
    path: String,
) -> Reply<TableDescription> {
    let state = app.state();
    let path = resolve(state, &project_id, &path).await?;
    let (mut client, _lease) = client(app, state, &project_id).await?;
    let reply = client
        .describe_table(DescribeTableRequest {
            request_id: String::new(),
            path,
        })
        .await
        .map_err(status)?
        .into_inner();
    parse(&reply.description_json)
}

pub async fn table_page(
    app: &App,
    project_id: String,
    path: String,
    query: TableQuery,
) -> Reply<TablePage> {
    let state = app.state();
    let path = resolve(state, &project_id, &path).await?;
    let (mut client, _lease) = client(app, state, &project_id).await?;
    let query_json = serde_json::to_string(&query).map_err(|e| AppError::invalid(e.to_string()))?;
    let reply = client
        .read_page(ReadPageRequest {
            request_id: String::new(),
            path,
            query_json,
        })
        .await
        .map_err(status)?
        .into_inner();
    parse(&reply.page_json)
}

pub async fn table_profile(
    app: &App,
    project_id: String,
    path: String,
    columns: Option<Vec<String>>,
) -> Reply<TableProfile> {
    let state = app.state();
    let path = resolve(state, &project_id, &path).await?;
    let (mut client, _lease) = client(app, state, &project_id).await?;
    let query_json = serde_json::json!({ "columns": columns }).to_string();
    let reply = client
        .profile_table(ProfileTableRequest {
            request_id: String::new(),
            path,
            query_json,
        })
        .await
        .map_err(status)?
        .into_inner();
    parse(&reply.profile_json)
}
