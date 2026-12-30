//! Looking inside a model file of any format the runtime reads (ONNX, PyTorch checkpoints and pickled models,
//! TensorFlow Lite, SafeTensors, GGUF, Keras/HDF5, NumPy): what it is, its inputs and outputs, its tensors with
//! their shapes and sizes, its operators, and the values of a tensor. The runtime reads every format into one
//! description (the "IR"); this turns it into what the screen shows and keeps the amount bounded, because a
//! checkpoint can hold hundreds of thousands of tensors. Nothing in a file is run.

use std::collections::BTreeMap;
use std::path::Path;

use serde::Serialize;
use serde_json::Value;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;
use workers::proto::runtime::v1::inspector_service_client::InspectorServiceClient;
use workers::proto::runtime::v1::{
    GetGraphRequest, GetTensorStatsRequest, InspectArtifactRequest, ReadTensorSliceRequest,
};
use workers::Role;

use crate::services::{map_worker, spec_for};
use crate::{App, AppState};

type Reply<T> = Result<T, AppError>;

/// Tensors and operators sent to the screen; the totals are always exact.
pub(crate) const MAX_TENSORS: usize = 3000;
pub(crate) const MAX_NODES: usize = 1500;
/// A document larger than this is refused rather than held in memory.
const MAX_IR_BYTES: usize = 256 << 20;
const PREVIEW_VALUES: usize = 64;

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TensorInfo {
    pub name: String,
    /// Each dimension is a number, a name (a dynamic size) or null (unknown).
    #[ts(type = "Array<number | string | null>")]
    pub shape: Vec<Value>,
    pub dtype: String,
    #[ts(type = "number")]
    pub byte_size: u64,
    /// The number of values, when every dimension is known.
    #[ts(type = "number | null")]
    pub elements: Option<u64>,
    /// The layer or module it belongs to, when the format says (`fc1` for `fc1.weight`).
    pub group: String,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct OperatorCount {
    pub domain: String,
    pub operator: String,
    #[ts(type = "number")]
    pub count: u64,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct NodeInfo {
    pub name: String,
    pub operator: String,
    pub inputs: Vec<String>,
    pub outputs: Vec<String>,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ModelOverview {
    pub format: String,
    pub name: String,
    pub framework: String,
    pub support_level: String,
    pub warnings: Vec<String>,
    #[ts(type = "number")]
    pub size_bytes: u64,
    /// What the format adds (layout, classes a pickle refers to, metadata, ...), as the runtime sent it.
    #[ts(type = "Record<string, unknown>")]
    pub details: Value,
    pub inputs: Vec<TensorInfo>,
    pub outputs: Vec<TensorInfo>,
    /// Weights and constants, in file order, up to a limit.
    pub tensors: Vec<TensorInfo>,
    #[ts(type = "number")]
    pub tensor_count: u64,
    /// The values in all the tensors (the "parameters"), counting those whose shape is known.
    #[ts(type = "number")]
    pub parameter_count: u64,
    #[ts(type = "number")]
    pub tensor_bytes: u64,
    pub operators: Vec<OperatorCount>,
    pub nodes: Vec<NodeInfo>,
    #[ts(type = "number")]
    pub node_count: u64,
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TensorPreview {
    pub dtype: String,
    #[ts(type = "Array<number>")]
    pub shape: Vec<i64>,
    /// The first values in row-major order (strings for nan and infinity).
    #[ts(type = "Array<unknown>")]
    pub values: Vec<Value>,
    /// There are more values than shown.
    pub truncated: bool,
    /// False when a value could not be shown exactly.
    pub exact: bool,
    pub note: String,
    /// min, max, mean, std, counts of nan, inf and zeros... (absent when they could not be computed).
    #[ts(type = "Record<string, unknown> | null")]
    pub stats: Option<Value>,
}

fn text(v: &Value, key: &str) -> String {
    v.get(key).and_then(Value::as_str).unwrap_or("").to_string()
}

fn tensor_info(v: &Value) -> Option<TensorInfo> {
    let name = v.get("name")?.as_str()?.to_string();
    let shape: Vec<Value> = v
        .get("shape")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let dims: Option<Vec<u64>> = shape.iter().map(Value::as_u64).collect();
    let elements = dims.and_then(|d| d.iter().try_fold(1u64, |acc, x| acc.checked_mul(*x)));
    Some(TensorInfo {
        name,
        shape,
        dtype: text(v, "dtype"),
        byte_size: v.get("byte_size").and_then(Value::as_u64).unwrap_or(0),
        elements,
        group: text(v, "group"),
    })
}

fn tensors_of(graph: &Value, key: &str) -> Vec<TensorInfo> {
    graph
        .get(key)
        .and_then(Value::as_array)
        .map(|a| a.iter().filter_map(tensor_info).collect())
        .unwrap_or_default()
}

fn strings(v: &Value, key: &str) -> Vec<String> {
    v.get(key)
        .and_then(Value::as_array)
        .map(|a| {
            a.iter()
                .filter_map(|s| s.as_str().map(String::from))
                .collect()
        })
        .unwrap_or_default()
}

/// The screen's description of a model from the runtime's IR document and its inspection summary.
/// A model with several graphs (TFLite subgraphs, ONNX functions) is shown as one: the first graph's inputs
/// and outputs, and the tensors and operators of all of them.
pub(crate) fn overview_from(ir: &Value, summary: &Value) -> ModelOverview {
    let model = ir.get("model").cloned().unwrap_or(Value::Null);
    let graphs: Vec<Value> = model
        .get("graphs")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let mut tensors = vec![];
    let (mut tensor_count, mut parameter_count, mut tensor_bytes) = (0u64, 0u64, 0u64);
    let mut operators: BTreeMap<(String, String), u64> = BTreeMap::new();
    let mut nodes = vec![];
    let mut node_count = 0u64;
    for graph in &graphs {
        for t in tensors_of(graph, "initializers") {
            tensor_count += 1;
            parameter_count += t.elements.unwrap_or(0);
            tensor_bytes += t.byte_size;
            if tensors.len() < MAX_TENSORS {
                tensors.push(t);
            }
        }
        for node in graph
            .get("nodes")
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
        {
            node_count += 1;
            let (domain, operator) = (text(node, "domain"), text(node, "operator"));
            *operators.entry((domain, operator.clone())).or_default() += 1;
            if nodes.len() < MAX_NODES {
                nodes.push(NodeInfo {
                    name: text(node, "name"),
                    operator,
                    inputs: strings(node, "inputs"),
                    outputs: strings(node, "outputs"),
                });
            }
        }
    }
    let mut operators: Vec<OperatorCount> = operators
        .into_iter()
        .map(|((domain, operator), count)| OperatorCount {
            domain,
            operator,
            count,
        })
        .collect();
    operators.sort_by(|a, b| {
        b.count
            .cmp(&a.count)
            .then_with(|| a.operator.cmp(&b.operator))
    });
    let first = graphs.first().cloned().unwrap_or(Value::Null);
    ModelOverview {
        format: text(&model, "source_format"),
        name: text(&model, "name"),
        framework: [text(&model, "framework"), text(&model, "framework_version")]
            .into_iter()
            .filter(|s| !s.is_empty())
            .collect::<Vec<_>>()
            .join(" "),
        support_level: text(&model, "support_level"),
        warnings: strings(&model, "warnings"),
        size_bytes: summary
            .get("size_bytes")
            .and_then(Value::as_u64)
            .unwrap_or(0),
        details: model.get("format_details").cloned().unwrap_or(Value::Null),
        inputs: tensors_of(&first, "inputs"),
        outputs: tensors_of(&first, "outputs"),
        tensors,
        tensor_count,
        parameter_count,
        tensor_bytes,
        operators,
        nodes,
        node_count,
    }
}

/// The first values of a flat JSON array, and whether there were more.
pub(crate) fn first_values(values_json: &str) -> (Vec<Value>, bool) {
    match serde_json::from_str::<Value>(values_json) {
        Ok(Value::Array(all)) => {
            let truncated = all.len() > PREVIEW_VALUES;
            (all.into_iter().take(PREVIEW_VALUES).collect(), truncated)
        }
        _ => (vec![], false),
    }
}

fn status(s: tonic::Status) -> AppError {
    let code = match s.code() {
        tonic::Code::InvalidArgument | tonic::Code::FailedPrecondition => ErrorCode::InvalidRequest,
        tonic::Code::NotFound => ErrorCode::NotFound,
        _ => ErrorCode::Internal,
    };
    AppError::new(code, s.message().to_string())
}

type Client = InspectorServiceClient<
    tonic::service::interceptor::InterceptedService<tonic::transport::Channel, workers::Auth>,
>;

pub(crate) async fn overview_with(client: &mut Client, path: &str) -> Reply<ModelOverview> {
    let summary = client
        .inspect_artifact(InspectArtifactRequest {
            request_id: String::new(),
            path: path.to_string(),
        })
        .await
        .map_err(status)?
        .into_inner();
    let mut stream = client
        .get_graph(GetGraphRequest {
            request_id: String::new(),
            path: path.to_string(),
        })
        .await
        .map_err(status)?
        .into_inner();
    let mut document = Vec::new();
    while let Some(chunk) = stream.message().await.map_err(status)? {
        document.extend_from_slice(&chunk.data);
        if document.len() > MAX_IR_BYTES {
            return Err(AppError::invalid(
                "This model's description is too large to show.",
            ));
        }
    }
    let ir: Value = serde_json::from_slice(&document).map_err(|e| {
        AppError::new(
            ErrorCode::Internal,
            "The service sent a description this version cannot read.",
        )
        .with_details(e)
    })?;
    let mut overview = overview_from(
        &ir,
        &serde_json::json!({ "size_bytes": summary.size_bytes }),
    );
    if overview.format.is_empty() {
        overview.format = summary.format;
    }
    Ok(overview)
}

pub(crate) async fn tensor_with(
    client: &mut Client,
    path: &str,
    name: &str,
) -> Reply<TensorPreview> {
    let slice = client
        .read_tensor_slice(ReadTensorSliceRequest {
            request_id: String::new(),
            path: path.to_string(),
            tensor_name: name.to_string(),
            starts: vec![],
            lengths: vec![],
        })
        .await
        .map_err(status)?
        .into_inner();
    let (values, truncated) = first_values(&slice.values_json);
    // Statistics scan the whole tensor: a failure there (too large, not numeric) does not hide the values.
    let stats = match client
        .get_tensor_stats(GetTensorStatsRequest {
            request_id: String::new(),
            path: path.to_string(),
            tensor_name: name.to_string(),
        })
        .await
    {
        Ok(reply) => serde_json::from_str::<Value>(&reply.into_inner().stats_json).ok(),
        Err(_) => None,
    };
    Ok(TensorPreview {
        dtype: slice.dtype,
        shape: slice.shape,
        values,
        truncated,
        exact: slice.exact,
        note: slice.note,
        stats,
    })
}

async fn client(app: &App, state: &AppState, project_id: &str) -> Reply<(Client, workers::Lease)> {
    let spec = spec_for(app, state, project_id, Role::Inspector).await?;
    let lease = state.workers.get(&spec, None).await.map_err(map_worker)?;
    let client =
        InspectorServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth())
            .max_decoding_message_size(64 << 20);
    Ok((client, lease))
}

fn model_path(path: &str) -> Reply<()> {
    if Path::new(path).is_absolute() {
        Ok(())
    } else {
        Err(AppError::invalid("A model is given by its full path."))
    }
}

/// What is in a model file: its facts, inputs and outputs, tensors and operators.
pub async fn model_overview(app: &App, project_id: String, path: String) -> Reply<ModelOverview> {
    let state = app.state();
    model_path(&path)?;
    crate::access::require(&state.core, &project_id, std::slice::from_ref(&path)).await?;
    let (mut client, _lease) = client(app, state, &project_id).await?;
    overview_with(&mut client, &path).await
}

/// The first values of one tensor, with its statistics.
pub async fn model_tensor(
    app: &App,
    project_id: String,
    path: String,
    name: String,
) -> Reply<TensorPreview> {
    let state = app.state();
    model_path(&path)?;
    crate::access::require(&state.core, &project_id, std::slice::from_ref(&path)).await?;
    let (mut client, _lease) = client(app, state, &project_id).await?;
    tensor_with(&mut client, &path, &name).await
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn t(name: &str, shape: Value, dtype: &str, bytes: u64, group: &str) -> Value {
        json!({"name": name, "shape": shape, "dtype": dtype, "byte_size": bytes, "group": group})
    }

    fn ir() -> Value {
        json!({"schema_version": "1.1", "model": {
        "name": "net", "source_format": "tflite", "framework": "TensorFlow Lite", "framework_version": "2.14",
        "support_level": "full", "warnings": ["w1"], "format_details": {"layout": "x"},
        "graphs": [
          {"id": "main",
           "inputs": [t("image", json!([1, 32, 32, 3]), "float32", 12288, "")],
           "outputs": [t("scores", json!([1, "classes"]), "float32", 16, "")],
           "initializers": [t("fc.weight", json!([4, 8]), "float32", 128, "fc"), t("fc.bias", json!([4]), "float32", 16, "fc"),
                            t("dyn", json!([null, 3]), "float32", 0, "")],
           "nodes": [
             {"name": "c1", "domain": "tflite", "operator": "CONV_2D", "inputs": ["image", "fc.weight"], "outputs": ["a"]},
             {"name": "c2", "domain": "tflite", "operator": "CONV_2D", "inputs": ["a"], "outputs": ["b"]},
             {"name": "m", "domain": "tflite", "operator": "MEAN", "inputs": ["b"], "outputs": ["scores"]}]},
          {"id": "sub", "initializers": [t("k", json!([2, 2]), "int8", 4, "")],
           "nodes": [{"name": "n", "domain": "tflite", "operator": "MEAN", "inputs": [], "outputs": []}]}
        ]}})
    }

    #[test]
    fn the_description_becomes_facts_tensors_and_operator_counts() {
        let o = overview_from(&ir(), &json!({"size_bytes": 999}));
        assert_eq!(
            (o.format.as_str(), o.name.as_str(), o.framework.as_str()),
            ("tflite", "net", "TensorFlow Lite 2.14")
        );
        assert_eq!(
            (o.support_level.as_str(), o.size_bytes, o.warnings.clone()),
            ("full", 999, vec!["w1".to_string()])
        );
        assert_eq!(o.inputs[0].name, "image");
        assert_eq!(o.outputs[0].shape, vec![json!(1), json!("classes")]);
        assert_eq!(
            o.outputs[0].elements, None,
            "a dynamic dimension has no element count"
        );
        assert_eq!(o.tensor_count, 4, "all graphs");
        assert_eq!(
            o.parameter_count,
            32 + 4 + 4,
            "only tensors whose shape is known are counted"
        );
        assert_eq!(o.tensor_bytes, 128 + 16 + 4);
        assert_eq!(o.tensors[0].group, "fc");
        assert_eq!(
            o.operators,
            vec![
                OperatorCount {
                    domain: "tflite".into(),
                    operator: "CONV_2D".into(),
                    count: 2
                },
                OperatorCount {
                    domain: "tflite".into(),
                    operator: "MEAN".into(),
                    count: 2
                },
            ]
        );
        assert_eq!((o.node_count, o.nodes.len()), (4, 4));
        assert_eq!(o.nodes[0].inputs, vec!["image", "fc.weight"]);
        assert_eq!(o.tensors.len() as u64, o.tensor_count, "nothing cut");
    }

    #[test]
    fn a_huge_model_is_cut_for_the_screen_but_counted_in_full() {
        let many: Vec<Value> = (0..MAX_TENSORS + 500)
            .map(|i| t(&format!("w{i}"), json!([10]), "float32", 40, ""))
            .collect();
        let nodes: Vec<Value> = (0..MAX_NODES + 7)
            .map(|i| json!({"name": format!("n{i}"), "domain": "d", "operator": "Op", "inputs": [], "outputs": []}))
            .collect();
        let doc = json!({"model": {"graphs": [{"initializers": many, "nodes": nodes}]}});
        let o = overview_from(&doc, &json!({}));
        assert_eq!(
            (o.tensors.len(), o.tensor_count),
            (MAX_TENSORS, (MAX_TENSORS + 500) as u64)
        );
        assert_eq!(o.parameter_count, ((MAX_TENSORS + 500) * 10) as u64);
        assert_eq!(
            (o.nodes.len(), o.node_count),
            (MAX_NODES, (MAX_NODES + 7) as u64)
        );
        assert_eq!(o.operators[0].count, (MAX_NODES + 7) as u64);
        assert!(
            (o.tensors.len() as u64) < o.tensor_count,
            "cut for the screen"
        );
    }

    #[test]
    fn a_description_with_missing_or_odd_parts_shows_less_not_an_error() {
        let o = overview_from(&json!({}), &json!({}));
        assert_eq!(
            (o.tensor_count, o.node_count, o.format.as_str()),
            (0, 0, "")
        );
        let odd = json!({"model": {"graphs": [{"initializers": [{"shape": [1]}, {"name": 5}, t("ok", json!("not a list"), "float32", 1, "")],
                                              "nodes": [{"operator": 3}]}]}});
        let o = overview_from(&odd, &json!({}));
        assert_eq!(
            o.tensors
                .iter()
                .map(|x| x.name.as_str())
                .collect::<Vec<_>>(),
            vec!["ok"]
        );
        assert_eq!(o.tensors[0].shape, Vec::<Value>::new());
        assert_eq!(o.node_count, 1);
        // An element count that does not fit is not made up.
        let big = json!({"model": {"graphs": [{"initializers": [t("b", json!([u64::MAX, 3]), "float32", 1, "")]}]}});
        assert_eq!(overview_from(&big, &json!({})).tensors[0].elements, None);
    }

    #[test]
    fn only_the_first_values_are_kept() {
        assert_eq!(
            first_values("[1,2,3]"),
            (vec![json!(1), json!(2), json!(3)], false)
        );
        let long = format!(
            "[{}]",
            (0..100)
                .map(|i| i.to_string())
                .collect::<Vec<_>>()
                .join(",")
        );
        let (values, truncated) = first_values(&long);
        assert_eq!((values.len(), truncated), (PREVIEW_VALUES, true));
        assert_eq!(first_values("[\"nan\", 1]").0[0], json!("nan"));
        assert_eq!(first_values("not json"), (vec![], false));
        assert_eq!(first_values("{}"), (vec![], false));
    }

    #[test]
    fn only_full_paths_are_taken() {
        assert!(model_path("m.pt").is_err() && model_path("/m.pt").is_ok());
    }

    /// With the real runtime (ML_STUDIO_TEST_PYTHON, ML_STUDIO_TEST_RUNTIME) and a folder of sample model files
    /// (ML_STUDIO_TEST_FORMATS), made by a script from real torch, safetensors, h5py and onnx.
    #[tokio::test]
    #[ignore = "needs the real runtime and sample files: see the doc comment"]
    async fn every_format_is_described_by_the_real_inspector() {
        let python = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").unwrap());
        let runtime = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").unwrap());
        let samples = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_FORMATS").unwrap());
        // The files are in a project in the home folder, and the inspector is confined to it.
        let home = std::path::PathBuf::from(std::env::var("HOME").unwrap());
        let project = tempfile::Builder::new()
            .prefix(".mlstudio-real-viewer-")
            .tempdir_in(home)
            .unwrap();
        let folder = project.path().join("artifacts/models");
        std::fs::create_dir_all(&folder).unwrap();
        for entry in std::fs::read_dir(&samples).unwrap() {
            let entry = entry.unwrap();
            std::fs::copy(entry.path(), folder.join(entry.file_name())).unwrap();
        }
        std::fs::copy(
            runtime.join("fixtures/formats/tflite/image_float/model.tflite"),
            folder.join("model.tflite"),
        )
        .unwrap();
        let tflite = folder.join("model.tflite");
        let core = studio_core::Core::in_memory().await.unwrap();
        let registered = core
            .projects
            .create("p", project.path().to_str().unwrap())
            .await
            .unwrap();
        let root = std::path::PathBuf::from(&registered.root_path);
        let pool = workers::WorkerPool::new(
            supervisor::Supervisor::new(supervisor::Config::default()),
            workers::PoolConfig::default(),
        );
        let mut spec =
            workers::WorkerSpec::new(Role::Inspector, &registered.id, &root, &python, &runtime);
        spec.sandbox = Some(
            crate::access::policy_for(&core, &registered.id, &root, Role::Inspector, None)
                .await
                .unwrap(),
        );
        let lease = pool.get(&spec, None).await.unwrap();
        assert_eq!(lease.worker.sandbox, "confined (sandbox-exec)");
        let mut client =
            InspectorServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
        let at = |name: &str| folder.join(name).display().to_string();
        let mut seen = vec![];
        let cases: Vec<(String, &str, &str, usize)> = vec![
            (at("state_dict.pt"), "pytorch", "full", 4),
            (at("weights.pth"), "pytorch", "full", 4),
            (at("lightning.ckpt"), "pytorch", "full", 4),
            (at("fullmodel.pt"), "pytorch", "partial", 4),
            (at("wholemodule.pth"), "pytorch", "partial", 4),
            (at("model.safetensors"), "safetensors", "full", 2),
            (at("a.npy"), "numpy", "full", 1),
            (at("m.h5"), "keras", "full", 1),
            (at("m.onnx"), "onnx", "full", 0),
            (tflite.display().to_string(), "tflite", "full", 3),
        ];
        for (path, format, support, tensors) in cases {
            let o = overview_with(&mut client, &path)
                .await
                .unwrap_or_else(|e| panic!("{path}: {e:?}"));
            assert_eq!(o.format, format, "{path}");
            assert_eq!(o.support_level, support, "{path}");
            assert_eq!(
                o.tensor_count as usize,
                tensors,
                "{path}: {:?}",
                o.tensors.iter().map(|t| &t.name).collect::<Vec<_>>()
            );
            assert!(o.size_bytes > 0, "{path}");
            seen.push((path, o));
        }
        // A full pickled model: layer names, a warning that nothing was run, and real values.
        let full = &seen
            .iter()
            .find(|(p, _)| p.ends_with("fullmodel.pt"))
            .unwrap()
            .1;
        let names: Vec<&str> = full.tensors.iter().map(|t| t.name.as_str()).collect();
        assert_eq!(
            names,
            [
                "model.fc1.weight",
                "model.fc1.bias",
                "model.fc2.weight",
                "model.fc2.bias"
            ]
        );
        assert!(
            full.warnings[0].contains("not loaded or run"),
            "{:?}",
            full.warnings
        );
        assert_eq!(full.parameter_count, 8 * 4 + 8 + 3 * 8 + 3);
        let preview = tensor_with(&mut client, &at("fullmodel.pt"), "model.fc2.bias")
            .await
            .unwrap();
        assert_eq!(
            (
                preview.shape.clone(),
                preview.values.len(),
                preview.truncated
            ),
            (vec![3], 3, false)
        );
        assert!(preview.stats.as_ref().unwrap().get("min").is_some());
        // A TFLite model has operators; ONNX has one node.
        let tf = &seen
            .iter()
            .find(|(p, _)| p.ends_with("model.tflite"))
            .unwrap()
            .1;
        assert_eq!(tf.node_count, 3);
        assert!(tf.operators.iter().any(|o| o.operator == "MEAN"));
        assert_eq!(
            tf.inputs[0].shape,
            vec![
                serde_json::json!(1),
                serde_json::json!(32),
                serde_json::json!(32),
                serde_json::json!(3)
            ]
        );
        let onnx = &seen.iter().find(|(p, _)| p.ends_with("m.onnx")).unwrap().1;
        assert_eq!(
            (onnx.node_count, onnx.operators[0].operator.as_str()),
            (1, "Relu")
        );
        // The table service (DuckDB) is an app service of the project too, and is confined the same way.
        let csv = root.join("t.csv");
        std::fs::write(&csv, "a,b\n1,x\n2,y\n").unwrap();
        let mut table_spec =
            workers::WorkerSpec::new(Role::Tables, &registered.id, &root, &python, &runtime);
        table_spec.sandbox = Some(
            crate::access::policy_for(&core, &registered.id, &root, Role::Tables, None)
                .await
                .unwrap(),
        );
        let tables = pool.get(&table_spec, None).await.unwrap();
        assert_eq!(tables.worker.sandbox, "confined (sandbox-exec)");
        let mut table_client =
            workers::proto::runtime::v1::table_service_client::TableServiceClient::with_interceptor(
                tables.worker.channel(),
                tables.worker.auth(),
            );
        let described = table_client
            .describe_table(workers::proto::runtime::v1::DescribeTableRequest {
                request_id: String::new(),
                path: csv.display().to_string(),
            })
            .await
            .unwrap()
            .into_inner();
        assert!(
            described.description_json.contains("\"rowCount\":2"),
            "{}",
            described.description_json
        );
        drop(tables);
        // Missing files and things that are not models say so, in the service's words.
        let missing = overview_with(&mut client, "/no/such/model.pt")
            .await
            .unwrap_err();
        assert!(!missing.message.is_empty());
        drop(lease);
        pool.shutdown().await;
    }
}
