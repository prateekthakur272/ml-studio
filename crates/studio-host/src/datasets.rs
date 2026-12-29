//! Image datasets (folders of classes, COCO, YOLO, Pascal VOC, CSV), read in place by the project's Datasets service,
//! which runs in the project's sandbox. A dataset is only read: never copied or changed. Only a page of samples and
//! one picture at a time cross to the screen.

use std::collections::BTreeMap;
use std::path::Path;

use base64::Engine;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;
use workers::proto::runtime::v1::dataset_service_client::DatasetServiceClient;
use workers::proto::runtime::v1::{DescribeDatasetRequest, ListSamplesRequest, ReadSampleRequest};
use workers::Role;

use crate::services::{map_worker, spec_for};
use crate::{App, AppState};

type Reply<T> = Result<T, AppError>;
type Client = DatasetServiceClient<
    tonic::service::interceptor::InterceptedService<tonic::transport::Channel, workers::Auth>,
>;

/// The largest page and picture asked for.
const MAX_PAGE: u32 = 200;
const MAX_SIDE: u32 = 1024;

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Default)]
#[serde(rename_all = "camelCase", default)]
#[ts(export)]
pub struct DatasetClass {
    pub index: u32,
    pub name: String,
    #[ts(type = "number")]
    pub count: u64,
    #[ts(type = "Record<string, number>")]
    pub splits: BTreeMap<String, u64>,
}

/// A distribution: `counts` per equal-width bin from `min` to `max`.
#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Default)]
#[serde(rename_all = "camelCase", default)]
#[ts(export)]
pub struct Distribution {
    pub min: f64,
    pub max: f64,
    #[ts(type = "Array<number>")]
    pub counts: Vec<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Default)]
#[serde(rename_all = "camelCase", default)]
#[ts(export)]
pub struct DatasetSummary {
    /// Changes when the dataset's files do; a result computed for one fingerprint is not valid for another.
    pub fingerprint: String,
    /// `folders`, `coco`, `yolo`, `voc` or `csv`.
    pub format: String,
    /// `classification`, `detection` or `regression`.
    pub task: String,
    pub root: String,
    pub classes: Vec<DatasetClass>,
    #[ts(type = "number")]
    pub sample_count: u64,
    #[ts(type = "number")]
    pub box_count: u64,
    #[ts(type = "number")]
    pub unlabelled_count: u64,
    /// Images per split (`train`, `val`, `test`, or `unassigned`).
    #[ts(type = "Record<string, number>")]
    pub splits: BTreeMap<String, u64>,
    #[ts(type = "number")]
    pub problem_count: u64,
    pub boxes_per_image: Option<Distribution>,
    pub box_area: Option<Distribution>,
    pub image_width: Option<Distribution>,
    pub image_height: Option<Distribution>,
    /// The values of a regression dataset's target column.
    pub target: Option<Distribution>,
    /// What is wrong with some samples (a missing picture, a box outside its image...), as the service wrote it.
    #[ts(type = "Array<unknown>")]
    pub problems: Vec<Value>,
    pub notes: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Default)]
#[serde(rename_all = "camelCase", default)]
#[ts(export)]
pub struct SampleEntry {
    #[ts(type = "number")]
    pub id: u64,
    pub name: String,
    pub split: String,
    pub has_image: bool,
    #[ts(type = "number")]
    pub box_count: u64,
    pub label: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Default)]
#[serde(rename_all = "camelCase", default)]
#[ts(export)]
pub struct SamplePage {
    #[ts(type = "number")]
    pub total: u64,
    pub samples: Vec<SampleEntry>,
}

/// A box with corners as fractions of the picture.
#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Default)]
#[serde(rename_all = "camelCase", default)]
#[ts(export)]
pub struct SampleBox {
    pub label: String,
    pub score: f64,
    /// `[x1, y1, x2, y2]`, each from 0 to 1.
    pub corners: [f64; 4],
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct SampleDetail {
    #[ts(type = "number")]
    pub id: u64,
    pub name: String,
    pub split: String,
    pub label: Option<String>,
    pub boxes: Vec<SampleBox>,
    /// Width and height of the original picture.
    #[ts(type = "[number, number] | null")]
    pub image_size: Option<[u64; 2]>,
    /// A row of a CSV dataset.
    #[ts(type = "Record<string, unknown> | null")]
    pub row: Option<Value>,
    /// The picture as a JPEG, reduced to fit; empty for a row without a picture.
    pub image_base64: String,
}

fn status(s: tonic::Status) -> AppError {
    let code = match s.code() {
        tonic::Code::InvalidArgument | tonic::Code::FailedPrecondition => ErrorCode::InvalidRequest,
        tonic::Code::NotFound => ErrorCode::NotFound,
        _ => ErrorCode::Internal,
    };
    AppError::new(code, s.message().to_string())
}

/// `sample_count` -> `sampleCount`, in every object key of the service's answer.
pub(crate) fn camelize(value: Value) -> Value {
    match value {
        Value::Object(map) => Value::Object(
            map.into_iter()
                .map(|(k, v)| {
                    let mut out = String::new();
                    let mut up = false;
                    for c in k.chars() {
                        if c == '_' {
                            up = !out.is_empty();
                        } else if up {
                            out.extend(c.to_uppercase());
                            up = false;
                        } else {
                            out.push(c);
                        }
                    }
                    (out, camelize(v))
                })
                .collect(),
        ),
        Value::Array(items) => Value::Array(items.into_iter().map(camelize).collect()),
        other => other,
    }
}

fn parse<T: for<'de> Deserialize<'de>>(json: &str) -> Reply<T> {
    serde_json::from_str::<Value>(json)
        .map(camelize)
        .and_then(serde_json::from_value)
        .map_err(|e| {
            AppError::new(
                ErrorCode::Internal,
                "The dataset service sent an answer this version cannot read.",
            )
            .with_details(e)
        })
}

pub(crate) fn boxes_of(sample: &Value) -> Vec<SampleBox> {
    sample
        .get("boxes")
        .and_then(Value::as_array)
        .map(|all| {
            all.iter()
                .filter_map(|b| {
                    let c = b.get("box")?.as_array()?;
                    let v: Vec<f64> = c.iter().filter_map(Value::as_f64).collect();
                    let corners = <[f64; 4]>::try_from(v).ok()?;
                    Some(SampleBox {
                        label: b
                            .get("label")
                            .and_then(Value::as_str)
                            .unwrap_or("")
                            .to_string(),
                        score: b.get("score").and_then(Value::as_f64).unwrap_or(1.0),
                        corners,
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

#[cfg(test)]
pub(crate) async fn describe_with(client: &mut Client, path: &str) -> Reply<DatasetSummary> {
    describe_opts(client, path, "", false).await
}

/// `options` is the dataset's reading options as JSON (a CSV's columns, ...); `refresh` reads the files again.
pub(crate) async fn describe_opts(
    client: &mut Client,
    path: &str,
    options: &str,
    refresh: bool,
) -> Reply<DatasetSummary> {
    let reply = client
        .describe_dataset(DescribeDatasetRequest {
            request_id: String::new(),
            path: path.to_string(),
            options_json: options.to_string(),
            refresh,
        })
        .await
        .map_err(status)?
        .into_inner();
    parse(&reply.description_json)
}

#[cfg(test)]
pub(crate) async fn page_with(
    client: &mut Client,
    path: &str,
    split: &str,
    class_index: Option<u32>,
    problems_only: bool,
    offset: u32,
    limit: u32,
) -> Reply<SamplePage> {
    page_opts(
        client,
        path,
        "",
        split,
        class_index,
        problems_only,
        offset,
        limit,
    )
    .await
}

#[allow(clippy::too_many_arguments)]
pub(crate) async fn page_opts(
    client: &mut Client,
    path: &str,
    options: &str,
    split: &str,
    class_index: Option<u32>,
    problems_only: bool,
    offset: u32,
    limit: u32,
) -> Reply<SamplePage> {
    let reply = client
        .list_samples(ListSamplesRequest {
            request_id: String::new(),
            path: path.to_string(),
            options_json: options.to_string(),
            split: split.to_string(),
            class_index: class_index.map(|c| c as i32),
            problems_only,
            offset,
            limit: limit.clamp(1, MAX_PAGE),
        })
        .await
        .map_err(status)?
        .into_inner();
    parse(&reply.page_json)
}

#[cfg(test)]
pub(crate) async fn sample_with(
    client: &mut Client,
    path: &str,
    id: u32,
    max_side: u32,
) -> Reply<SampleDetail> {
    sample_opts(client, path, "", id, max_side).await
}

pub(crate) async fn sample_opts(
    client: &mut Client,
    path: &str,
    options: &str,
    id: u32,
    max_side: u32,
) -> Reply<SampleDetail> {
    let reply = client
        .read_sample(ReadSampleRequest {
            request_id: String::new(),
            path: path.to_string(),
            options_json: options.to_string(),
            sample_id: id,
            max_side: max_side.clamp(16, MAX_SIDE),
        })
        .await
        .map_err(status)?
        .into_inner();
    // Read as written: a CSV row's keys are the file's column names, which must not be rewritten.
    let sample: Value = serde_json::from_str(&reply.sample_json).map_err(|e| {
        AppError::new(
            ErrorCode::Internal,
            "The dataset service sent an answer this version cannot read.",
        )
        .with_details(e)
    })?;
    Ok(SampleDetail {
        id: sample
            .get("id")
            .and_then(Value::as_u64)
            .unwrap_or(id as u64),
        name: sample
            .get("name")
            .and_then(Value::as_str)
            .unwrap_or("")
            .into(),
        split: sample
            .get("split")
            .and_then(Value::as_str)
            .unwrap_or("")
            .into(),
        label: sample
            .get("label")
            .and_then(Value::as_str)
            .map(String::from),
        boxes: boxes_of(&sample),
        image_size: sample
            .get("image_size")
            .and_then(Value::as_array)
            .and_then(|a| Some([a.first()?.as_u64()?, a.get(1)?.as_u64()?])),
        row: sample.get("row").filter(|r| !r.is_null()).cloned(),
        image_base64: base64::engine::general_purpose::STANDARD.encode(&reply.image),
    })
}

async fn client(
    app: &App,
    state: &AppState,
    project_id: &str,
    path: &str,
) -> Reply<(Client, workers::Lease)> {
    if !Path::new(path).is_absolute() {
        return Err(AppError::invalid("A dataset is given by its full path."));
    }
    crate::mounts::require_mounted(&state.core, project_id, &[path.to_string()]).await?;
    let spec = spec_for(app, state, project_id, Role::Datasets).await?;
    let lease = state.workers.get(&spec, None).await.map_err(map_worker)?;
    let client =
        DatasetServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth())
            .max_decoding_message_size(32 << 20);
    Ok((client, lease))
}

/// What a dataset is: its format and task, classes with counts per split, problems.
pub async fn dataset_describe(
    app: &App,
    project_id: String,
    path: String,
    options: Option<String>,
    refresh: Option<bool>,
) -> Reply<DatasetSummary> {
    let state = app.state();
    let (mut client, _lease) = client(app, state, &project_id, &path).await?;
    describe_opts(
        &mut client,
        &path,
        options.as_deref().unwrap_or(""),
        refresh.unwrap_or(false),
    )
    .await
}

/// A page of samples, optionally of one split or class, or only those with problems.
#[allow(clippy::too_many_arguments)]
pub async fn dataset_samples(
    app: &App,
    project_id: String,
    path: String,
    options: Option<String>,
    split: String,
    class_index: Option<u32>,
    problems_only: bool,
    offset: u32,
    limit: u32,
) -> Reply<SamplePage> {
    let state = app.state();
    let (mut client, _lease) = client(app, state, &project_id, &path).await?;
    page_opts(
        &mut client,
        &path,
        options.as_deref().unwrap_or(""),
        &split,
        class_index,
        problems_only,
        offset,
        limit,
    )
    .await
}

/// One sample: its picture reduced to fit `max_side`, and its labels or boxes.
pub async fn dataset_sample(
    app: &App,
    project_id: String,
    path: String,
    options: Option<String>,
    sample_id: u32,
    max_side: u32,
) -> Reply<SampleDetail> {
    let state = app.state();
    let (mut client, _lease) = client(app, state, &project_id, &path).await?;
    sample_opts(
        &mut client,
        &path,
        options.as_deref().unwrap_or(""),
        sample_id,
        max_side,
    )
    .await
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_description_is_read_with_what_the_service_gave_and_defaults_for_the_rest() {
        let d: DatasetSummary = serde_json::from_value(camelize(json!({
            "format": "coco", "task": "detection", "root": "/d", "sample_count": 3, "box_count": 2, "unlabelled_count": 1,
            "classes": [{"index": 0, "name": "cat", "count": 1, "splits": {"unassigned": 1}}],
            "splits": {"unassigned": 3}, "problem_count": 1, "problems": [{"sample": 2, "message": "no picture"}], "extra": 5
        })))
        .unwrap();
        assert_eq!(
            (d.format.as_str(), d.sample_count, d.box_count),
            ("coco", 3, 2)
        );
        assert_eq!(d.classes[0].name, "cat");
        assert_eq!(d.problems.len(), 1);
        assert!(d.notes.is_empty(), "missing parts are empty, not an error");
        assert_eq!(
            camelize(json!({"a_b_c": {"d_e": [{"f_g": 1}]}, "_x": 1, "plain": 2})),
            json!({"aBC": {"dE": [{"fG": 1}]}, "x": 1, "plain": 2})
        );
        assert_eq!(
            serde_json::from_value::<DatasetSummary>(json!({})).unwrap(),
            DatasetSummary::default()
        );
    }

    #[test]
    fn boxes_come_out_as_four_fractions_and_odd_ones_are_skipped() {
        let sample = json!({"boxes": [
            {"index": 0, "label": "cat", "score": 0.5, "box": [0.1, 0.125, 0.4, 0.375]},
            {"label": "x", "box": [0.1, 0.2]},
            {"label": "y"},
            {"label": "z", "box": [0, 0, 1, 1]}
        ]});
        let boxes = boxes_of(&sample);
        assert_eq!(boxes.len(), 2);
        assert_eq!(
            (boxes[0].label.as_str(), boxes[0].score, boxes[0].corners),
            ("cat", 0.5, [0.1, 0.125, 0.4, 0.375])
        );
        assert_eq!(boxes[1].score, 1.0);
        assert!(boxes_of(&json!({})).is_empty());
    }

    #[test]
    fn a_page_reads_with_and_without_labels() {
        let p: SamplePage = serde_json::from_value(camelize(json!({"total": 2, "samples": [
            {"id": 0, "name": "a/0.png", "split": "", "has_image": true, "box_count": 0, "label": "a"},
            {"id": 1, "name": "b.png", "has_image": false}
        ]})))
        .unwrap();
        assert_eq!((p.total, p.samples.len()), (2, 2));
        assert_eq!(p.samples[0].label.as_deref(), Some("a"));
        assert!(p.samples[1].label.is_none() && !p.samples[1].has_image);
    }

    /// With the real runtime: ML_STUDIO_TEST_PYTHON, ML_STUDIO_TEST_RUNTIME, a folder of class folders of images
    /// (ML_STUDIO_TEST_TRAIN_DATA) and a COCO folder with `annotations.json` (ML_STUDIO_TEST_COCO).
    #[tokio::test]
    #[ignore = "needs the real runtime and sample datasets: see the doc comment"]
    async fn the_real_dataset_service_describes_pages_and_draws_samples_in_the_sandbox() {
        let python = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").unwrap());
        let runtime = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").unwrap());
        let folders = std::env::var("ML_STUDIO_TEST_TRAIN_DATA").unwrap();
        let coco = std::env::var("ML_STUDIO_TEST_COCO").unwrap();
        let home = std::path::PathBuf::from(std::env::var("HOME").unwrap());
        let project = tempfile::Builder::new()
            .prefix(".mlstudio-real-datasets-")
            .tempdir_in(home)
            .unwrap();
        // Datasets are outside the project and mounted, never copied into it.
        let datasets_home = tempfile::Builder::new()
            .prefix(".mlstudio-real-datasets-data-")
            .tempdir_in(std::path::PathBuf::from(std::env::var("HOME").unwrap()))
            .unwrap();
        for (from, to) in [(&folders, "classes"), (&coco, "coco")] {
            let target = datasets_home.path().join(to);
            assert!(std::process::Command::new("cp")
                .args(["-R", from, &target.display().to_string()])
                .status()
                .unwrap()
                .success());
        }
        let core = studio_core::Core::in_memory().await.unwrap();
        let registered = core
            .projects
            .create("p", project.path().to_str().unwrap())
            .await
            .unwrap();
        let root = std::path::PathBuf::from(&registered.root_path);
        for name in ["classes", "coco"] {
            crate::mounts::mount_with(
                &core,
                &registered.id,
                &datasets_home.path().join(name).display().to_string(),
                Some(name),
            )
            .await
            .unwrap();
        }
        assert!(
            !root.join("classes").exists() && !root.join("coco").exists(),
            "nothing was copied into the project"
        );
        let (classes_dir, coco_dir) = (
            datasets_home.path().join("classes"),
            datasets_home.path().join("coco"),
        );
        let pool = workers::WorkerPool::new(
            supervisor::Supervisor::new(supervisor::Config::default()),
            workers::PoolConfig::default(),
        );
        let mut spec =
            workers::WorkerSpec::new(Role::Datasets, &registered.id, &root, &python, &runtime);
        spec.sandbox = Some(
            crate::access::policy_for(&core, &registered.id, &root, Role::Datasets, None)
                .await
                .unwrap(),
        );
        let lease = pool.get(&spec, None).await.unwrap();
        assert_eq!(lease.worker.sandbox, "confined (sandbox-exec)");
        let mut client =
            DatasetServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());

        // Folders of images: classification with two classes.
        let classes = classes_dir.display().to_string();
        let d = describe_with(&mut client, &classes).await.unwrap();
        assert_eq!(
            (d.format.as_str(), d.task.as_str(), d.sample_count),
            ("folders", "classification", 40)
        );
        assert_eq!(
            d.classes
                .iter()
                .map(|c| (c.name.as_str(), c.count))
                .collect::<Vec<_>>(),
            vec![("blue", 20), ("red", 20)]
        );
        let page = page_with(&mut client, &classes, "", Some(1), false, 0, 5)
            .await
            .unwrap();
        assert_eq!((page.total, page.samples.len()), (20, 5), "one class only");
        assert!(page
            .samples
            .iter()
            .all(|s| s.label.as_deref() == Some("red") && s.has_image));
        let sample = sample_with(&mut client, &classes, page.samples[0].id as u32, 64)
            .await
            .unwrap();
        assert_eq!(sample.label.as_deref(), Some("red"));
        let jpeg = base64::engine::general_purpose::STANDARD
            .decode(&sample.image_base64)
            .unwrap();
        assert_eq!(&jpeg[..3], &[0xFF, 0xD8, 0xFF], "a JPEG");
        assert_eq!(sample.image_size, Some([32, 32]));

        // COCO: boxes as fractions, a sample without any, and the one with no boxes counted.
        let annotations = coco_dir.join("annotations.json").display().to_string();
        let d = describe_with(&mut client, &annotations).await.unwrap();
        assert_eq!(
            (
                d.format.as_str(),
                d.task.as_str(),
                d.box_count,
                d.unlabelled_count
            ),
            ("coco", "detection", 2, 1)
        );
        let boxed = sample_with(&mut client, &annotations, 0, 128)
            .await
            .unwrap();
        assert_eq!(boxed.boxes.len(), 1);
        assert_eq!(boxed.boxes[0].label, "cat");
        assert_eq!(boxed.boxes[0].corners, [0.1, 0.125, 0.4, 0.375]);

        // The sandbox: a dataset elsewhere in the home folder is not readable by the service.
        let other = tempfile::Builder::new()
            .prefix(".mlstudio-real-other-")
            .tempdir_in(std::path::PathBuf::from(std::env::var("HOME").unwrap()))
            .unwrap();
        assert!(std::process::Command::new("cp")
            .args([
                "-R",
                &folders,
                &other.path().join("d").display().to_string()
            ])
            .status()
            .unwrap()
            .success());
        let denied =
            describe_with(&mut client, &other.path().join("d").display().to_string()).await;
        assert!(denied.is_err(), "{denied:?}");
        assert!(describe_with(&mut client, "/no/such/dataset")
            .await
            .is_err());
        drop(lease);
        pool.shutdown().await;
    }
}
