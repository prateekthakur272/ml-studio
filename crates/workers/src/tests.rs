#![cfg(unix)]
#![allow(clippy::result_large_err)]
//! Real processes: a stand-in worker script (a few lines of Python) speaks the start-up protocol;
//! one ignored test runs the real runtime.

use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

use supervisor::{Config, ProcessState, Supervisor};

use crate::*;

const FAKE: &str = r#"
import json, os, sys, time
args = sys.argv[1:]
here = os.path.dirname(os.path.abspath(__file__))
role = args[args.index("--role") + 1]
with open(os.path.join(here, "seen-" + role + ".json"), "a") as f:
    f.write(json.dumps({"args": args, "token": len(os.environ.get("MLSTUDIO_TOKEN", "")),
        "pythonpath": os.environ.get("PYTHONPATH"),
        "cwd": os.getcwd(), "nousersite": os.environ.get("PYTHONNOUSERSITE")}) + "\n")
if os.path.exists(os.path.join(here, "FAIL")):
    print(json.dumps({"timestamp": "t", "message": "runtime is not set up: no module named grpc"}), file=sys.stderr, flush=True)
    sys.exit(3)
if os.path.exists(os.path.join(here, "SILENT")):
    sys.stdin.read(); sys.exit(0)
print(json.dumps({"event": "ready", "protocol_version": 2, "port": 0}), flush=True)
if os.path.exists(os.path.join(here, "DIE")):
    time.sleep(0.2); sys.exit(9)
sys.stdin.read()
"#;

struct Fixture {
    _dir: tempfile::TempDir,
    runtime: PathBuf,
    project: PathBuf,
    supervisor: Supervisor,
}

fn fixture() -> Fixture {
    let dir = tempfile::tempdir().unwrap();
    let runtime = dir.path().join("runtime");
    let project = dir.path().join("project");
    std::fs::create_dir_all(&runtime).unwrap();
    std::fs::create_dir_all(&project).unwrap();
    std::fs::write(runtime.join("run_service.py"), FAKE).unwrap();
    Fixture {
        _dir: dir,
        runtime,
        project,
        supervisor: Supervisor::new(Config::default()),
    }
}

fn python() -> PathBuf {
    for candidate in [
        "/opt/homebrew/bin/python3",
        "/usr/bin/python3",
        "/usr/local/bin/python3",
    ] {
        if Path::new(candidate).is_file() {
            return PathBuf::from(candidate);
        }
    }
    panic!("no python3 on this machine");
}

impl Fixture {
    fn spec(&self, role: Role, project_id: &str) -> WorkerSpec {
        let mut spec = WorkerSpec::new(role, project_id, &self.project, &python(), &self.runtime);
        spec.start_timeout = Duration::from_secs(20);
        spec
    }
    fn seen(&self, role: Role) -> Vec<serde_json::Value> {
        std::fs::read_to_string(self.runtime.join(format!("seen-{}.json", role.name())))
            .unwrap_or_default()
            .lines()
            .map(|l| serde_json::from_str(l).unwrap())
            .collect()
    }
    fn quick(&self) -> PoolConfig {
        PoolConfig {
            backoff: vec![Duration::ZERO],
            ..PoolConfig::default()
        }
    }
}

// -- launching -----------------------------------------------------------------

#[tokio::test]
async fn a_worker_is_started_on_the_projects_python_with_its_own_token_and_socket() {
    let f = fixture();
    let worker = launch(&f.supervisor, &f.spec(Role::Inspector, "p1"))
        .await
        .unwrap();
    assert!(worker.alive());
    let info = worker.info().unwrap();
    assert_eq!(info.state, ProcessState::Running);
    assert_eq!(info.command, python().display().to_string());
    assert_eq!(info.owner_project_id.as_deref(), Some("p1"));
    let seen = &f.seen(Role::Inspector)[0];
    let args: Vec<&str> = seen["args"]
        .as_array()
        .unwrap()
        .iter()
        .map(|a| a.as_str().unwrap())
        .collect();
    assert_eq!(&args[0..2], ["--role", "inspector"]);
    assert_eq!(args[2], "--socket");
    assert!(args[3].ends_with("s.sock"));
    assert!(
        seen["token"].as_u64().unwrap() >= 32,
        "the token must be long"
    );
    assert_eq!(seen["pythonpath"], f.runtime.display().to_string());
    assert_eq!(seen["nousersite"], "1");
    // Started in the project's folder, and the token is not on the command line.
    assert_eq!(
        std::fs::canonicalize(seen["cwd"].as_str().unwrap()).unwrap(),
        std::fs::canonicalize(&f.project).unwrap()
    );
    assert!(!info
        .args
        .iter()
        .any(|a| a.len() >= 32 && a.chars().all(|c| c.is_ascii_hexdigit())));
    worker.stop();
    f.supervisor.wait(&worker.process_id).await.unwrap();
}

#[tokio::test]
async fn a_worker_that_dies_before_it_is_ready_is_reported_with_its_last_words() {
    let f = fixture();
    std::fs::write(f.runtime.join("FAIL"), "").unwrap();
    let error = launch(&f.supervisor, &f.spec(Role::Inspector, "p1"))
        .await
        .err()
        .unwrap();
    assert!(matches!(error, WorkerError::Start(_)));
    assert!(
        error.to_string().contains("exited before it was ready"),
        "{error}"
    );
    assert!(
        error.to_string().contains("no module named grpc"),
        "{error}"
    );
}

#[tokio::test]
async fn a_worker_that_never_says_it_is_ready_is_stopped_after_the_time_limit() {
    let f = fixture();
    std::fs::write(f.runtime.join("SILENT"), "").unwrap();
    let mut spec = f.spec(Role::Inspector, "p1");
    spec.start_timeout = Duration::from_millis(600);
    let error = launch(&f.supervisor, &spec).await.err().unwrap();
    assert!(error.to_string().contains("not ready within"), "{error}");
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert!(f
        .supervisor
        .list()
        .iter()
        .all(|p| p.state.is_terminal() || p.state == ProcessState::Stopping));
}

#[tokio::test]
async fn missing_pieces_are_named() {
    let f = fixture();
    let mut spec = f.spec(Role::Inspector, "p1");
    spec.python = f.project.join("no-python");
    assert!(launch(&f.supervisor, &spec)
        .await
        .err()
        .unwrap()
        .to_string()
        .contains("no-python"));
    let mut spec = f.spec(Role::Inspector, "p1");
    spec.runtime_dir = f.project.clone();
    assert!(launch(&f.supervisor, &spec)
        .await
        .err()
        .unwrap()
        .to_string()
        .contains("run_service.py"));
    assert!(
        f.supervisor.list().is_empty(),
        "nothing is started for a request that cannot work"
    );
}

// -- the pool ------------------------------------------------------------------------

#[tokio::test]
async fn the_same_service_of_a_project_is_started_once_and_shared() {
    let f = fixture();
    let pool = WorkerPool::new(f.supervisor.clone(), f.quick());
    // Five calls at once share one start.
    let spec = f.spec(Role::Inspector, "p1");
    let (a, b, c, d, e) = tokio::join!(
        pool.get(&spec, None),
        pool.get(&spec, None),
        pool.get(&spec, None),
        pool.get(&spec, None),
        pool.get(&spec, None)
    );
    let ids: Vec<_> = [a, b, c, d, e]
        .iter()
        .map(|l| l.as_ref().unwrap().worker.process_id.clone())
        .collect();
    assert!(ids.windows(2).all(|w| w[0] == w[1]), "{ids:?}");
    assert_eq!(f.seen(Role::Inspector).len(), 1);
    // Another project, and another role, are separate processes.
    let other_project = pool
        .get(&f.spec(Role::Inspector, "p2"), None)
        .await
        .unwrap();
    let other_role = pool.get(&f.spec(Role::Datasets, "p1"), None).await.unwrap();
    assert_ne!(other_project.worker.process_id, ids[0]);
    assert_ne!(other_role.worker.process_id, ids[0]);
    assert_eq!(pool.status().len(), 3);
    pool.shutdown().await;
}

#[tokio::test]
async fn per_key_roles_need_a_key_and_others_must_not_have_one() {
    let f = fixture();
    let pool = WorkerPool::new(f.supervisor.clone(), f.quick());
    assert!(matches!(
        pool.get(&f.spec(Role::Inference, "p1"), None).await,
        Err(WorkerError::Invalid(_))
    ));
    assert!(matches!(
        pool.get(&f.spec(Role::Inspector, "p1"), Some("x")).await,
        Err(WorkerError::Invalid(_))
    ));
    assert!(f.supervisor.list().is_empty());
    pool.shutdown().await;
}

#[tokio::test]
async fn each_model_gets_its_own_process_and_the_least_recently_used_idle_one_makes_room() {
    let f = fixture();
    let pool = WorkerPool::new(f.supervisor.clone(), f.quick());
    let spec = f.spec(Role::Inference, "p1");
    let mut ids = vec![];
    for key in ["a.onnx", "b.onnx", "c.onnx"] {
        ids.push(
            pool.get(&spec, Some(key))
                .await
                .unwrap()
                .worker
                .process_id
                .clone(),
        );
        tokio::time::sleep(Duration::from_millis(5)).await;
    }
    assert_eq!(
        ids.iter().collect::<std::collections::HashSet<_>>().len(),
        3
    );
    // a.onnx is used again, so b.onnx is the least recently used.
    pool.get(&spec, Some("a.onnx")).await.unwrap();
    tokio::time::sleep(Duration::from_millis(5)).await;
    let d = pool
        .get(&spec, Some("d.onnx"))
        .await
        .unwrap()
        .worker
        .process_id
        .clone();
    assert!(!ids.contains(&d));
    let status = pool.status();
    assert_eq!(status.len(), 3);
    assert!(
        status.iter().all(|s| s.key.as_deref() != Some("b.onnx")),
        "{status:?}"
    );
    f.supervisor.wait(&ids[1]).await.unwrap();
    assert_eq!(
        f.supervisor.get(&ids[1]).unwrap().state,
        ProcessState::Cancelled
    );
    pool.shutdown().await;
}

#[tokio::test]
async fn a_worker_in_use_is_never_evicted() {
    let f = fixture();
    let pool = WorkerPool::new(f.supervisor.clone(), f.quick());
    let spec = f.spec(Role::Inference, "p1");
    let held: Vec<Lease> = vec![
        pool.get(&spec, Some("a")).await.unwrap(),
        pool.get(&spec, Some("b")).await.unwrap(),
        pool.get(&spec, Some("c")).await.unwrap(),
    ];
    assert!(matches!(
        pool.get(&spec, Some("d")).await,
        Err(WorkerError::Busy(3))
    ));
    assert!(held.iter().all(|l| l.worker.alive()));
    drop(held);
    assert!(
        pool.get(&spec, Some("d")).await.is_ok(),
        "once they are free there is room again"
    );
    pool.shutdown().await;
}

#[tokio::test]
async fn idle_workers_are_stopped_and_started_again_on_the_next_call() {
    let f = fixture();
    let mut config = f.quick();
    config
        .idle
        .insert(Role::Inspector, Duration::from_millis(300));
    let pool = WorkerPool::new(f.supervisor.clone(), config);
    let spec = f.spec(Role::Inspector, "p1");
    let first = pool
        .get(&spec, None)
        .await
        .unwrap()
        .worker
        .process_id
        .clone();
    f.supervisor.wait(&first).await.unwrap();
    assert!(pool.status().is_empty());
    let second = pool
        .get(&spec, None)
        .await
        .unwrap()
        .worker
        .process_id
        .clone();
    assert_ne!(first, second);
    pool.shutdown().await;
}

#[tokio::test]
async fn a_worker_that_crashed_is_started_again_on_the_next_call() {
    let f = fixture();
    let pool = WorkerPool::new(f.supervisor.clone(), f.quick());
    let spec = f.spec(Role::Inspector, "p1");
    std::fs::write(f.runtime.join("DIE"), "").unwrap();
    let first = pool
        .get(&spec, None)
        .await
        .unwrap()
        .worker
        .process_id
        .clone();
    f.supervisor.wait(&first).await.unwrap();
    std::fs::remove_file(f.runtime.join("DIE")).unwrap();
    let again = pool.get(&spec, None).await.unwrap();
    assert_ne!(again.worker.process_id, first);
    assert!(again.worker.alive());
    pool.shutdown().await;
}

#[tokio::test]
async fn repeated_crashes_stop_the_restarts_with_a_clear_message() {
    let f = fixture();
    std::fs::write(f.runtime.join("FAIL"), "").unwrap();
    let pool = WorkerPool::new(f.supervisor.clone(), f.quick());
    let spec = f.spec(Role::Inspector, "p1");
    for _ in 0..3 {
        assert!(matches!(
            pool.get(&spec, None).await.err().unwrap(),
            WorkerError::Start(_)
        ));
    }
    let error = pool.get(&spec, None).await.err().unwrap();
    assert!(matches!(error, WorkerError::CrashLoop(_)), "{error}");
    assert_eq!(f.seen(Role::Inspector).len(), 3, "no fourth attempt");
    pool.shutdown().await;
}

#[tokio::test]
async fn stopping_a_project_stops_its_workers_only() {
    let f = fixture();
    let pool = WorkerPool::new(f.supervisor.clone(), f.quick());
    let a = pool
        .get(&f.spec(Role::Inspector, "p1"), None)
        .await
        .unwrap()
        .worker
        .process_id
        .clone();
    let b = pool
        .get(&f.spec(Role::Inspector, "p2"), None)
        .await
        .unwrap()
        .worker
        .process_id
        .clone();
    pool.stop_project("p1").await;
    f.supervisor.wait(&a).await.unwrap();
    assert!(f.supervisor.get(&b).unwrap().state == ProcessState::Running);
    assert_eq!(pool.status().len(), 1);
    pool.shutdown().await;
    f.supervisor.wait(&b).await.unwrap();
    assert!(matches!(
        pool.get(&f.spec(Role::Inspector, "p1"), None).await,
        Err(WorkerError::Closed)
    ));
}

#[tokio::test]
async fn a_worker_ends_when_its_input_closes_so_none_is_left_if_the_app_dies() {
    // The runtime watches standard input: EOF means the application is gone.
    let f = fixture();
    let worker = launch(&f.supervisor, &f.spec(Role::Inspector, "p1"))
        .await
        .unwrap();
    f.supervisor.close_stdin(&worker.process_id).await.unwrap();
    let done = tokio::time::timeout(
        Duration::from_secs(5),
        f.supervisor.wait(&worker.process_id),
    )
    .await
    .unwrap()
    .unwrap();
    assert_eq!(done.state, ProcessState::Exited);
}

// -- talking to a worker -------------------------------------------------------------------

mod grpc {
    use super::*;
    use crate::proto::runtime::v1::inspector_service_client::InspectorServiceClient;
    use crate::proto::runtime::v1::inspector_service_server::{
        InspectorService, InspectorServiceServer,
    };
    use crate::proto::runtime::v1::*;
    use std::result::Result;
    use tokio_stream::wrappers::UnixListenerStream;
    use tonic::{Request, Response, Status};

    struct Checking(String);

    #[tonic::async_trait]
    impl InspectorService for Checking {
        async fn inspect_artifact(
            &self,
            request: Request<InspectArtifactRequest>,
        ) -> Result<Response<InspectArtifactResponse>, Status> {
            match request
                .metadata()
                .get(TOKEN_HEADER)
                .map(|v| v.to_str().unwrap_or(""))
            {
                Some(t) if t == self.0 => Ok(Response::new(InspectArtifactResponse {
                    format: "onnx".into(),
                    node_count: 4,
                    ..Default::default()
                })),
                _ => Err(Status::unauthenticated("wrong token")),
            }
        }
        type GetGraphStream = tokio_stream::Empty<Result<GraphChunk, Status>>;
        async fn get_graph(
            &self,
            _: Request<GetGraphRequest>,
        ) -> Result<Response<Self::GetGraphStream>, Status> {
            Err(Status::unimplemented("x"))
        }
        async fn read_tensor_slice(
            &self,
            _: Request<ReadTensorSliceRequest>,
        ) -> Result<Response<ReadTensorSliceResponse>, Status> {
            Err(Status::unimplemented("x"))
        }
        async fn get_tensor_stats(
            &self,
            _: Request<GetTensorStatsRequest>,
        ) -> Result<Response<GetTensorStatsResponse>, Status> {
            Err(Status::unimplemented("x"))
        }
    }

    #[tokio::test]
    async fn calls_carry_the_workers_token_over_the_private_socket() {
        let dir = tempfile::tempdir().unwrap();
        let socket = dir.path().join("s.sock");
        let listener = tokio::net::UnixListener::bind(&socket).unwrap();
        let token = "t".repeat(40);
        tokio::spawn(
            tonic::transport::Server::builder()
                .add_service(InspectorServiceServer::new(Checking(token.clone())))
                .serve_with_incoming(UnixListenerStream::new(listener)),
        );
        let channel = connect_socket(&socket).unwrap();
        let value = tonic::metadata::MetadataValue::try_from(token.as_str()).unwrap();
        // The same interceptor a launched worker hands out.
        let mut with =
            InspectorServiceClient::with_interceptor(channel.clone(), move |mut r: Request<()>| {
                r.metadata_mut().insert(TOKEN_HEADER, value.clone());
                Ok(r)
            });
        let reply = with
            .inspect_artifact(InspectArtifactRequest {
                path: "/m.onnx".into(),
                ..Default::default()
            })
            .await
            .unwrap();
        assert_eq!(
            (reply.get_ref().format.as_str(), reply.get_ref().node_count),
            ("onnx", 4)
        );
        let mut without = InspectorServiceClient::new(channel);
        let denied = without
            .inspect_artifact(InspectArtifactRequest::default())
            .await
            .unwrap_err();
        assert_eq!(denied.code(), tonic::Code::Unauthenticated);
    }
}

/// With the real runtime. Needs: ML_STUDIO_TEST_PYTHON (a project interpreter with the runtime's libraries),
/// ML_STUDIO_TEST_RUNTIME (the runtime folder), ML_STUDIO_TEST_MODEL (an .onnx file).
#[tokio::test]
#[ignore = "needs the real runtime: see the doc comment"]
async fn the_real_runtime_inspects_a_model_through_the_pool() {
    use crate::proto::runtime::v1::inspector_service_client::InspectorServiceClient;
    use crate::proto::runtime::v1::InspectArtifactRequest;
    let python =
        PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").expect("ML_STUDIO_TEST_PYTHON"));
    let runtime =
        PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").expect("ML_STUDIO_TEST_RUNTIME"));
    let model = std::env::var("ML_STUDIO_TEST_MODEL").expect("ML_STUDIO_TEST_MODEL");
    let project = tempfile::tempdir().unwrap();
    let supervisor = Supervisor::new(Config::default());
    let pool = WorkerPool::new(supervisor.clone(), PoolConfig::default());
    let spec = WorkerSpec::new(Role::Inspector, "p1", project.path(), &python, &runtime);
    let lease = pool.get(&spec, None).await.unwrap();
    let mut client =
        InspectorServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
    let reply = client
        .inspect_artifact(InspectArtifactRequest {
            request_id: "t".into(),
            path: model.clone(),
        })
        .await
        .unwrap();
    assert_eq!(reply.get_ref().format, "onnx");
    assert!(reply.get_ref().node_count > 0);
    // A wrong token is refused by the real worker.
    let mut anon = InspectorServiceClient::new(lease.worker.channel());
    let denied = anon
        .inspect_artifact(InspectArtifactRequest {
            request_id: "t".into(),
            path: model,
        })
        .await
        .unwrap_err();
    assert_eq!(denied.code(), tonic::Code::Unauthenticated);
    // A missing file is reported by the worker, not by us.
    let missing = client
        .inspect_artifact(InspectArtifactRequest {
            request_id: "t".into(),
            path: "/no/such/model.onnx".into(),
        })
        .await
        .unwrap_err();
    assert!(!missing.message().is_empty());
    drop(lease);
    // The worker is killed behind our back: the next call starts a new one.
    let first = pool.status()[0].process_id.clone().unwrap();
    supervisor.kill(&first).unwrap();
    supervisor.wait(&first).await.unwrap();
    let again = pool.get(&spec, None).await.unwrap();
    assert_ne!(again.worker.process_id, first);
    let _ = Arc::strong_count(&again.worker);
    pool.shutdown().await;
}

// -- the runtime as a native executable ---------------------------------------------------

/// A stand-in for the native executable: a program of its own, run directly (no interpreter, no script given to it).
fn fake_executable(dir: &Path) -> PathBuf {
    use std::os::unix::fs::PermissionsExt;
    let exe = dir.join("mlstudio-service");
    std::fs::write(&exe, format!("#!{}\n{FAKE}", python().display())).unwrap();
    std::fs::set_permissions(&exe, std::fs::Permissions::from_mode(0o755)).unwrap();
    exe
}

#[tokio::test]
async fn a_native_executable_is_the_program_and_is_told_where_the_runtime_source_is() {
    let f = fixture();
    let exe = fake_executable(&f.runtime);
    let mut spec = WorkerSpec::frozen(Role::Inspector, "p1", &f.project, &exe, &f.runtime);
    spec.start_timeout = Duration::from_secs(20);
    let worker = launch(&f.supervisor, &spec).await.unwrap();
    assert_eq!(
        worker.info().unwrap().command,
        exe.display().to_string(),
        "the executable itself runs"
    );
    let seen = &f.seen(Role::Inspector)[0];
    let args: Vec<&str> = seen["args"]
        .as_array()
        .unwrap()
        .iter()
        .map(|a| a.as_str().unwrap())
        .collect();
    assert_eq!(
        &args[0..2],
        ["--role", "inspector"],
        "no -u, no script: {args:?}"
    );
    assert!(args[2] == "--socket", "{args:?}");
    assert_eq!(seen["token"], 64);
    worker.stop();
}

#[tokio::test]
async fn a_missing_native_executable_is_said_plainly() {
    let f = fixture();
    let gone = f.runtime.join("not-built");
    let spec = WorkerSpec::frozen(Role::Inspector, "p1", &f.project, &gone, &f.runtime);
    let error = launch(&f.supervisor, &spec)
        .await
        .err()
        .unwrap()
        .to_string();
    assert!(
        error.contains("The runtime is missing") && error.contains("not-built"),
        "{error}"
    );
}

/// The real native executable (`scripts/dev.py build runtime`, or `mlstudio_pack.py build`), through the pool, for a
/// service that works on a CSV. Needs ML_STUDIO_TEST_SERVICE (the `mlstudio-service` file) and ML_STUDIO_TEST_RUNTIME.
#[tokio::test]
#[ignore = "needs the built runtime: ML_STUDIO_TEST_SERVICE and ML_STUDIO_TEST_RUNTIME"]
async fn the_real_native_runtime_describes_a_csv_through_the_pool() {
    use crate::proto::runtime::v1::table_service_client::TableServiceClient;
    use crate::proto::runtime::v1::DescribeTableRequest;
    let exe =
        PathBuf::from(std::env::var("ML_STUDIO_TEST_SERVICE").expect("ML_STUDIO_TEST_SERVICE"));
    let runtime =
        PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").expect("ML_STUDIO_TEST_RUNTIME"));
    let project = tempfile::tempdir().unwrap();
    let csv = project.path().join("d.csv");
    std::fs::write(&csv, "id,name\n1,ann\n2,bob\n").unwrap();
    let pool = WorkerPool::new(Supervisor::new(Config::default()), PoolConfig::default());
    let spec = WorkerSpec::frozen(Role::Tables, "p1", project.path(), &exe, &runtime);
    let lease = pool.get(&spec, None).await.unwrap();
    let mut client =
        TableServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
    let described = client
        .describe_table(DescribeTableRequest {
            request_id: "t".into(),
            path: csv.display().to_string(),
        })
        .await
        .unwrap()
        .into_inner();
    let d: serde_json::Value = serde_json::from_str(&described.description_json).unwrap();
    assert_eq!(d["rowCount"].as_u64(), Some(2));
    pool.shutdown().await;
}

/// Needs the same environment variables as the test above (the model is not used here).
#[tokio::test]
#[ignore = "needs the real runtime: ML_STUDIO_TEST_PYTHON and ML_STUDIO_TEST_RUNTIME"]
async fn the_real_table_service_describes_pages_and_profiles_a_csv_through_the_pool() {
    use crate::proto::runtime::v1::table_service_client::TableServiceClient;
    use crate::proto::runtime::v1::{DescribeTableRequest, ProfileTableRequest, ReadPageRequest};
    let python =
        PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").expect("ML_STUDIO_TEST_PYTHON"));
    let runtime =
        PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").expect("ML_STUDIO_TEST_RUNTIME"));
    let project = tempfile::tempdir().unwrap();
    let csv = project.path().join("d.csv");
    std::fs::write(&csv, "id,name,score\n1,ann,0.5\n2,bob,1.5\n3,cy,\n").unwrap();
    let path = csv.display().to_string();
    let pool = WorkerPool::new(Supervisor::new(Config::default()), PoolConfig::default());
    let spec = WorkerSpec::new(Role::Tables, "p1", project.path(), &python, &runtime);
    let lease = pool.get(&spec, None).await.unwrap();
    let mut client =
        TableServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());

    let d = client
        .describe_table(DescribeTableRequest {
            request_id: "t".into(),
            path: path.clone(),
        })
        .await
        .unwrap()
        .into_inner();
    let d: serde_json::Value = serde_json::from_str(&d.description_json).unwrap();
    assert_eq!(
        (
            d["rowCount"].as_u64(),
            d["columns"].as_array().unwrap().len()
        ),
        (Some(3), 3)
    );

    let query = r#"{"offset":1,"limit":5,"sort":{"column":"score","descending":true},"filters":[{"column":"id","op":"gt","value":1}]}"#;
    let page = client
        .read_page(ReadPageRequest {
            request_id: "t".into(),
            path: path.clone(),
            query_json: query.into(),
        })
        .await
        .unwrap()
        .into_inner();
    let page: serde_json::Value = serde_json::from_str(&page.page_json).unwrap();
    assert_eq!(page["total"], 2);
    assert_eq!(
        page["rows"].as_array().unwrap().len(),
        1,
        "the second of two matching rows"
    );

    let prof = client
        .profile_table(ProfileTableRequest {
            request_id: "t".into(),
            path: path.clone(),
            query_json: String::new(),
        })
        .await
        .unwrap()
        .into_inner();
    let prof: serde_json::Value = serde_json::from_str(&prof.profile_json).unwrap();
    assert_eq!(prof["columns"][2]["nulls"], 1);

    // A bad filter is the worker's refusal, in words.
    let bad = client
        .read_page(ReadPageRequest {
            request_id: "t".into(),
            path,
            query_json: r#"{"filters":[{"column":"x; DROP","op":"eq","value":1}]}"#.into(),
        })
        .await
        .unwrap_err();
    assert_eq!(bad.code(), tonic::Code::InvalidArgument);
    assert!(
        bad.message().contains("column of this table"),
        "{}",
        bad.message()
    );
    drop(lease);
    pool.shutdown().await;
}

#[tokio::test]
#[ignore = "needs the real runtime and a model file: see the doc comment"]
async fn a_sandboxed_service_reads_only_what_the_project_granted() {
    use crate::proto::runtime::v1::inspector_service_client::InspectorServiceClient;
    use crate::proto::runtime::v1::InspectArtifactRequest;
    let python = PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").unwrap());
    let runtime = PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").unwrap());
    let model = std::env::var("ML_STUDIO_TEST_MODEL").unwrap();
    let home = PathBuf::from(std::env::var("HOME").unwrap());
    let outside = tempfile::Builder::new()
        .prefix(".mlstudio-worker-test-")
        .tempdir_in(&home)
        .unwrap();
    let copy = outside.path().join("private.onnx");
    std::fs::copy(&model, &copy).unwrap();
    let project = tempfile::Builder::new()
        .prefix(".mlstudio-worker-project-")
        .tempdir_in(&home)
        .unwrap();
    std::fs::copy(&model, project.path().join("inside.onnx")).unwrap();

    let pool = WorkerPool::new(Supervisor::new(Config::default()), PoolConfig::default());
    let mut spec = WorkerSpec::new(Role::Inspector, "p1", project.path(), &python, &runtime);
    // The project's folder is readable; nothing is writable; no network.
    spec.sandbox = Some(sandbox::Policy {
        readable: vec![project.path().to_path_buf()],
        services: true,
        ..sandbox::Policy::default()
    });
    let inspect = |spec: WorkerSpec, path: String| {
        let pool = pool.clone();
        async move {
            let lease = pool.get(&spec, None).await.unwrap();
            let mut client = InspectorServiceClient::with_interceptor(
                lease.worker.channel(),
                lease.worker.auth(),
            );
            let sandbox = lease.worker.sandbox.clone();
            let reply = client
                .inspect_artifact(InspectArtifactRequest {
                    request_id: "t".into(),
                    path,
                })
                .await;
            (sandbox, reply.map(|r| r.into_inner()))
        }
    };
    // Inside the project: read.
    let (note, inside) = inspect(
        spec.clone(),
        project.path().join("inside.onnx").display().to_string(),
    )
    .await;
    assert_eq!(note, "confined (sandbox-exec)");
    assert_eq!(inside.unwrap().format, "onnx");
    assert!(pool.status()[0].sandbox.contains("confined"));
    // Somewhere else in the home folder, not granted: the service cannot read it.
    let (_, denied) = inspect(spec.clone(), copy.display().to_string()).await;
    let error = denied.unwrap_err();
    assert!(
        error.message().contains("could not be read") || error.message().contains("not found"),
        "{error:?}"
    );
    let first = pool.status()[0].process_id.clone().unwrap();
    // Granted: the permissions changed, so the service starts again under the new ones, and now reads it.
    let mut granted = spec.clone();
    granted
        .sandbox
        .as_mut()
        .unwrap()
        .readable
        .push(copy.clone());
    let (_, allowed) = inspect(granted, copy.display().to_string()).await;
    assert_eq!(allowed.unwrap().format, "onnx");
    assert_ne!(
        pool.status()[0].process_id.clone().unwrap(),
        first,
        "a new process under the new policy"
    );
    pool.shutdown().await;
}
