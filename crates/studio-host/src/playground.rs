//! The model playground: describe a model and run it on one image, with the project's Inference service.
//! The service decides what a model is (it reads the file and, for pickles, only inside the sandbox);
//! this only carries the question and the answer.

use std::path::Path;

use base64::Engine;
use serde::Serialize;
use serde_json::Value;
use studio_core::{AppError, ErrorCode};
use tonic::service::interceptor::InterceptedService;
use tonic::transport::Channel;
use ts_rs::TS;
use workers::proto::runtime::v1::inference_service_client::InferenceServiceClient;
use workers::proto::runtime::v1::{DescribeModelRequest, RunInferenceRequest};
use workers::{Auth, Role};

use crate::services::{map_worker, spec_for};
use crate::{App, AppState};

type Reply<T> = Result<T, AppError>;
type Client = InferenceServiceClient<InterceptedService<Channel, Auth>>;

/// The service refuses larger images; checking here saves reading a huge file for nothing.
pub(crate) const MAX_IMAGE_BYTES: u64 = 25 << 20;

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct PlaygroundRun {
    /// The service's result: timings, outputs with statistics, predictions (classes or boxes).
    #[ts(type = "Record<string, unknown>")]
    pub result: Value,
    /// The image as it was sent, for drawing the boxes on.
    pub image_base64: String,
    pub image_mime: String,
}

/// What a text or tensor run gives back: the service's result (timings, outputs with statistics, predictions,
/// and for text the tokens it made).
#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct InferenceResult {
    #[ts(type = "Record<string, unknown>")]
    pub result: Value,
}

/// The modes that take no picture.
pub(crate) const DATA_MODES: [&str; 2] = ["text", "tensors"];

fn status(s: tonic::Status) -> AppError {
    let code = match s.code() {
        tonic::Code::InvalidArgument | tonic::Code::FailedPrecondition => ErrorCode::InvalidRequest,
        tonic::Code::NotFound => ErrorCode::NotFound,
        _ => ErrorCode::Internal,
    };
    AppError::new(code, s.message().to_string())
}

fn parse(json: &str) -> Reply<Value> {
    serde_json::from_str(json).map_err(|e| {
        AppError::new(
            ErrorCode::Internal,
            "The service sent an answer this version cannot read.",
        )
        .with_details(e)
    })
}

fn mime_of(path: &Path, bytes: &[u8]) -> &'static str {
    // By content first: a file's extension says what someone hoped it was.
    match bytes {
        [0x89, b'P', b'N', b'G', ..] => "image/png",
        [0xFF, 0xD8, 0xFF, ..] => "image/jpeg",
        [b'G', b'I', b'F', ..] => "image/gif",
        [b'B', b'M', ..] => "image/bmp",
        _ if bytes.len() > 12 && &bytes[8..12] == b"WEBP" => "image/webp",
        _ => match path
            .extension()
            .and_then(|e| e.to_str())
            .map(str::to_lowercase)
            .as_deref()
        {
            Some("tif" | "tiff") => "image/tiff",
            _ => "application/octet-stream",
        },
    }
}

pub(crate) async fn describe_with(client: &mut Client, path: &str) -> Reply<Value> {
    let reply = client
        .describe_model(DescribeModelRequest {
            request_id: String::new(),
            path: path.to_string(),
        })
        .await
        .map_err(status)?
        .into_inner();
    parse(&reply.signature_json)
}

/// One run in text or tensors mode. The options are the service's.
pub(crate) async fn run_data_with(
    client: &mut Client,
    model: &str,
    mode: &str,
    options: &Value,
) -> Reply<InferenceResult> {
    if !DATA_MODES.contains(&mode) {
        return Err(AppError::invalid(
            "A model is run on text or on tensors here; images have their own command.",
        ));
    }
    let reply = client
        .run_inference(RunInferenceRequest {
            request_id: String::new(),
            path: model.to_string(),
            mode: mode.to_string(),
            options_json: options.to_string(),
            image: vec![],
            provider: String::new(),
        })
        .await
        .map_err(status)?
        .into_inner();
    Ok(InferenceResult {
        result: parse(&reply.result_json)?,
    })
}

pub(crate) async fn run_image_with(
    client: &mut Client,
    model: &str,
    image_path: &str,
    options: &Value,
) -> Reply<PlaygroundRun> {
    let image = Path::new(image_path);
    if !image.is_absolute() {
        return Err(AppError::invalid("An image is given by its full path."));
    }
    let size = std::fs::metadata(image)
        .map_err(|e| {
            AppError::new(ErrorCode::NotFound, "That image cannot be read.").with_details(e)
        })?
        .len();
    if size > MAX_IMAGE_BYTES {
        return Err(AppError::invalid("That image is larger than 25 MiB."));
    }
    let bytes = std::fs::read(image)
        .map_err(|e| AppError::new(ErrorCode::Io, "That image cannot be read.").with_details(e))?;
    let reply = client
        .run_inference(RunInferenceRequest {
            request_id: String::new(),
            path: model.to_string(),
            mode: "image".into(),
            options_json: options.to_string(),
            image: bytes.clone(),
            provider: String::new(),
        })
        .await
        .map_err(status)?
        .into_inner();
    Ok(PlaygroundRun {
        result: parse(&reply.result_json)?,
        image_mime: mime_of(image, &bytes).into(),
        image_base64: base64::engine::general_purpose::STANDARD.encode(&bytes),
    })
}

/// Inference keeps one service per model, so the model's path is the pool key.
async fn client(
    app: &App,
    state: &AppState,
    project_id: &str,
    model: &str,
) -> Reply<(Client, workers::Lease)> {
    let spec = spec_for(app, state, project_id, Role::Inference).await?;
    let lease = state
        .workers
        .get(&spec, Some(model))
        .await
        .map_err(map_worker)?;
    let client =
        InferenceServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth())
            .max_decoding_message_size(64 << 20)
            .max_encoding_message_size(32 << 20);
    Ok((client, lease))
}

fn model_path(path: &str) -> Reply<()> {
    if Path::new(path).is_absolute() {
        Ok(())
    } else {
        Err(AppError::invalid("A model is given by its full path."))
    }
}

/// The model's inputs, outputs and which way to run it (the service's signature, as it sent it).
pub async fn playground_describe(app: &App, project_id: String, path: String) -> Reply<Value> {
    let state = app.state();
    model_path(&path)?;
    crate::access::require(&state.core, &project_id, std::slice::from_ref(&path)).await?;
    let (mut client, _lease) = client(app, state, &project_id, &path).await?;
    describe_with(&mut client, &path).await
}

/// Runs the model once on an image file the person chose.
pub async fn playground_run(
    app: &App,
    project_id: String,
    path: String,
    image_path: String,
    options: Value,
) -> Reply<PlaygroundRun> {
    let state = app.state();
    model_path(&path)?;
    crate::access::require(&state.core, &project_id, std::slice::from_ref(&path)).await?;
    let (mut client, _lease) = client(app, state, &project_id, &path).await?;
    run_image_with(&mut client, &path, &image_path, &options).await
}

/// Runs the model on text (`mode` "text") or on generated or given tensors ("tensors").
pub async fn playground_run_data(
    app: &App,
    project_id: String,
    path: String,
    mode: String,
    options: Value,
) -> Reply<InferenceResult> {
    let state = app.state();
    model_path(&path)?;
    crate::access::require(&state.core, &project_id, std::slice::from_ref(&path)).await?;
    let (mut client, _lease) = client(app, state, &project_id, &path).await?;
    run_data_with(&mut client, &path, &mode, &options).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_image_type_comes_from_its_content_not_its_name() {
        let p = Path::new("/x/a.jpg");
        assert_eq!(mime_of(p, &[0x89, b'P', b'N', b'G', 1, 2]), "image/png");
        assert_eq!(mime_of(p, &[0xFF, 0xD8, 0xFF, 0xE0]), "image/jpeg");
        assert_eq!(mime_of(p, b"RIFF\0\0\0\0WEBPVP8 "), "image/webp");
        assert_eq!(mime_of(Path::new("/x/a.tiff"), b"II*\0"), "image/tiff");
        assert_eq!(mime_of(p, b"not an image"), "application/octet-stream");
    }

    #[test]
    fn only_full_paths_are_taken() {
        assert!(model_path("model.onnx").is_err());
        assert!(model_path("/m/model.onnx").is_ok());
    }

    /// With the real runtime: ML_STUDIO_TEST_PYTHON, ML_STUDIO_TEST_RUNTIME, and a folder in
    /// ML_STUDIO_TEST_PLAYGROUND holding `tiny.onnx` (3 outputs from a 3-channel 8x8 input) and `red.png`.
    #[tokio::test]
    #[ignore = "needs the real runtime and the generated model: see the doc comment"]
    async fn a_real_model_describes_itself_and_classifies_an_image() {
        let python = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").unwrap());
        let runtime = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").unwrap());
        let folder = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_PLAYGROUND").unwrap());
        // The project is in the home folder (which the sandbox hides) and holds its models: the service that runs
        // them is confined to the project, and still works.
        let home = std::path::PathBuf::from(std::env::var("HOME").unwrap());
        let project = tempfile::Builder::new()
            .prefix(".mlstudio-real-playground-")
            .tempdir_in(home)
            .unwrap();
        std::fs::copy(folder.join("tiny.onnx"), project.path().join("tiny.onnx")).unwrap();
        std::fs::copy(
            runtime.join("fixtures/formats/tflite/image_float/model.tflite"),
            project.path().join("model.tflite"),
        )
        .unwrap();
        let core = studio_core::Core::in_memory().await.unwrap();
        let registered = core
            .projects
            .create("p", project.path().to_str().unwrap())
            .await
            .unwrap();
        let pool = workers::WorkerPool::new(
            supervisor::Supervisor::new(supervisor::Config::default()),
            workers::PoolConfig::default(),
        );
        let root = std::path::PathBuf::from(&registered.root_path);
        let mut spec =
            workers::WorkerSpec::new(Role::Inference, &registered.id, &root, &python, &runtime);
        spec.sandbox = Some(
            crate::access::policy_for(&core, &registered.id, &root, Role::Inference, None)
                .await
                .unwrap(),
        );
        let model = root.join("tiny.onnx").display().to_string();
        let lease = pool.get(&spec, Some(&model)).await.unwrap();
        assert_eq!(lease.worker.sandbox, "confined (sandbox-exec)");
        let mut client =
            InferenceServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
        let signature = describe_with(&mut client, &model).await.unwrap();
        assert_eq!(signature["suggested_mode"], "image");
        assert_eq!(signature["image"]["height"], 8);
        let run = run_image_with(
            &mut client,
            &model,
            &folder.join("red.png").display().to_string(),
            &serde_json::json!({"normalize": {"preset": "unit"}, "resize": "stretch", "top_k": 3}),
        )
        .await
        .unwrap();
        assert_eq!(run.image_mime, "image/png");
        assert!(!run.image_base64.is_empty());
        // A red image: channel 0 is high, so class 0 (weight 3) wins.
        let top = &run.result["predictions"][0]["top_k"];
        assert_eq!(top[0]["index"], 0, "{}", run.result);
        assert!(run.result["timings_ms"]["total"].as_f64().unwrap() >= 0.0);
        // A TensorFlow Lite model runs the same way (LiteRT in the app's Python), on the same image.
        let tflite = root.join("model.tflite").display().to_string();
        let lease_tflite = pool.get(&spec, Some(&tflite)).await.unwrap();
        let mut tf_client = InferenceServiceClient::with_interceptor(
            lease_tflite.worker.channel(),
            lease_tflite.worker.auth(),
        );
        let tf_signature = describe_with(&mut tf_client, &tflite).await.unwrap();
        assert_eq!(tf_signature["suggested_mode"], "image");
        assert_eq!(tf_signature["image"]["height"], 32);
        let tf_run = run_image_with(
            &mut tf_client,
            &tflite,
            &folder.join("red.png").display().to_string(),
            &serde_json::json!({"normalize": {"preset": "unit"}, "resize": "stretch", "top_k": 4}),
        )
        .await
        .unwrap();
        let prediction = &tf_run.result["predictions"][0];
        assert_eq!(prediction["kind"], "classification", "{}", tf_run.result);
        assert_eq!(prediction["top_k"].as_array().unwrap().len(), 4);
        drop(lease_tflite);
        // Errors are the service's own words.
        let bad = describe_with(&mut client, "/no/such/model.onnx")
            .await
            .unwrap_err();
        assert!(!bad.message.is_empty());
        let missing = run_image_with(
            &mut client,
            &model,
            "/no/such/image.png",
            &serde_json::json!({}),
        )
        .await
        .unwrap_err();
        assert_eq!(missing.code, ErrorCode::NotFound);
        drop(lease);
        pool.shutdown().await;
    }

    /// With the real runtime: ML_STUDIO_TEST_TEXT is a folder with `sentiment.onnx`, `tokenizer.json` and
    /// `config.json` (labels), and ML_STUDIO_TEST_PLAYGROUND the folder with `tiny.onnx`.
    #[tokio::test]
    #[ignore = "needs the real runtime and the sample text model: see the doc comment"]
    async fn a_real_text_model_and_a_tensor_run_work_in_the_sandbox() {
        let python = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").unwrap());
        let runtime = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").unwrap());
        let text_dir = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_TEXT").unwrap());
        let pg = std::path::PathBuf::from(std::env::var("ML_STUDIO_TEST_PLAYGROUND").unwrap());
        let home = std::path::PathBuf::from(std::env::var("HOME").unwrap());
        let project = tempfile::Builder::new()
            .prefix(".mlstudio-real-text-")
            .tempdir_in(home)
            .unwrap();
        for name in ["sentiment.onnx", "tokenizer.json", "config.json"] {
            std::fs::copy(text_dir.join(name), project.path().join(name)).unwrap();
        }
        std::fs::copy(pg.join("tiny.onnx"), project.path().join("tiny.onnx")).unwrap();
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
            workers::WorkerSpec::new(Role::Inference, &registered.id, &root, &python, &runtime);
        spec.sandbox = Some(
            crate::access::policy_for(&core, &registered.id, &root, Role::Inference, None)
                .await
                .unwrap(),
        );

        let sentiment = root.join("sentiment.onnx").display().to_string();
        let lease = pool.get(&spec, Some(&sentiment)).await.unwrap();
        assert_eq!(lease.worker.sandbox, "confined (sandbox-exec)");
        let mut client =
            InferenceServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
        let signature = describe_with(&mut client, &sentiment).await.unwrap();
        assert_eq!(signature["suggested_mode"], "text");
        assert!(
            signature["text"]["tokenizer_path"]
                .as_str()
                .unwrap()
                .ends_with("tokenizer.json"),
            "{signature}"
        );
        assert_eq!(
            signature["text"]["labels"],
            serde_json::json!(["NEGATIVE", "POSITIVE"])
        );
        let good = run_data_with(
            &mut client,
            &sentiment,
            "text",
            &serde_json::json!({"text": "great great movie", "top_k": 2}),
        )
        .await
        .unwrap();
        let top = &good.result["predictions"][0]["top_k"];
        assert_eq!(top[0]["label"], "POSITIVE", "{}", good.result);
        assert_eq!(
            good.result["tokens"]["tokens"],
            serde_json::json!(["great", "great", "movie"])
        );
        let bad = run_data_with(
            &mut client,
            &sentiment,
            "text",
            &serde_json::json!({"text": "awful boring film"}),
        )
        .await
        .unwrap();
        assert_eq!(
            bad.result["predictions"][0]["top_k"][0]["label"],
            "NEGATIVE"
        );
        drop(lease);

        // Tensors: the colour model on a given input. All ones average to one in each channel: logits 3, 1, 2.
        let tiny = root.join("tiny.onnx").display().to_string();
        let lease = pool.get(&spec, Some(&tiny)).await.unwrap();
        let mut client =
            InferenceServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
        let ones = run_data_with(
            &mut client,
            &tiny,
            "tensors",
            &serde_json::json!({"inputs": {"input": {"fill": "ones"}}}),
        )
        .await
        .unwrap();
        assert_eq!(
            ones.result["outputs"][0]["first_values"],
            serde_json::json!([3.0, 1.0, 2.0]),
            "{}",
            ones.result
        );
        let wrong = run_data_with(
            &mut client,
            &tiny,
            "tensors",
            &serde_json::json!({"inputs": {"nope": {"fill": "ones"}}}),
        )
        .await;
        assert!(wrong.is_err());
        assert!(
            run_data_with(&mut client, &tiny, "image", &serde_json::json!({}))
                .await
                .is_err(),
            "images have their own command"
        );
        drop(lease);
        pool.shutdown().await;
    }
}
