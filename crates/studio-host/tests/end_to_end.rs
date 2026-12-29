//! The whole chain except the window, with the two Pythons kept apart: a project's own environment (real uv, only
//! what the project's code needs) and the app's services running on the **app's** Python (real runtime code), not on
//! the project's. A project with none of the services' libraries still gets its model inspected and its table read.
//!
//! Needs uv (and the network or its cache), and an app Python with the runtime's libraries:
//!   ML_STUDIO_RUNTIME=<runtime folder> ML_STUDIO_TEST_PYTHON=<runtime/.venv/bin/python> \
//!   ML_STUDIO_TEST_MODEL=<an .onnx file> cargo test --test end_to_end -- --ignored

use std::path::PathBuf;

use runtime_manager::{find_tool, ProjectEnv};
use supervisor::{Config, Supervisor};
use tokio_util::sync::CancellationToken;
use workers::proto::runtime::v1::inspector_service_client::InspectorServiceClient;
use workers::proto::runtime::v1::notebook_service_client::NotebookServiceClient;
use workers::proto::runtime::v1::table_service_client::TableServiceClient;
use workers::proto::runtime::v1::DescribeTableRequest;
use workers::proto::runtime::v1::InspectArtifactRequest;
use workers::proto::runtime::v1::{ExecuteRequest, StartKernelRequest};
use workers::{PoolConfig, Role, WorkerPool, WorkerSpec};

/// What a project's environment holds for ML Studio (the same as `python::PROJECT_REQUIREMENTS`).
const PROJECT_REQUIREMENTS: &[&str] = &["ipykernel"];

#[tokio::test]
#[ignore = "needs uv, the network or its cache, and the runtime folder"]
async fn services_run_on_the_apps_python_while_the_project_has_its_own_environment() {
    let runtime = PathBuf::from(std::env::var("ML_STUDIO_RUNTIME").expect("ML_STUDIO_RUNTIME"));
    let app_python =
        PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").expect("ML_STUDIO_TEST_PYTHON"));
    let model = std::env::var("ML_STUDIO_TEST_MODEL").expect("ML_STUDIO_TEST_MODEL");
    let uv = find_tool(
        "uv",
        &std::env::split_paths(&std::env::var_os("PATH").unwrap()).collect::<Vec<_>>(),
    )
    .expect("uv on PATH");
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path().join("project");
    std::fs::create_dir_all(&root).unwrap();

    let supervisor = Supervisor::new(Config::default());
    let env = ProjectEnv {
        root: root.clone(),
        uv,
        python_dir: dir.path().join("pythons"),
        runtime_requirements: PROJECT_REQUIREMENTS.iter().map(|s| s.to_string()).collect(),
    };
    let state = env
        .sync(&supervisor, &[], &CancellationToken::new(), |_| {})
        .await
        .unwrap();
    assert!(state.ready);
    // The environment is `<project>/.venv`; `.mlstudio` holds only the files that define it.
    assert_eq!(env.python(), root.join(".venv").join("bin").join("python"));
    assert!(root.join(".venv").join("bin").join("python").is_file());
    let mut config_files: Vec<String> = std::fs::read_dir(root.join(".mlstudio/python"))
        .unwrap()
        .map(|e| e.unwrap().file_name().to_string_lossy().into_owned())
        .collect();
    config_files.sort();
    assert_eq!(
        config_files,
        ["pyproject.toml", "uv.lock", "uv.toml"],
        "configuration only, no environment"
    );
    // The project's environment holds what the project's code needs, and not the services' libraries.
    assert!(state
        .packages
        .iter()
        .any(|p| p.name == "ipykernel" && p.locked));
    assert!(
        !state
            .packages
            .iter()
            .any(|p| ["grpcio", "duckdb", "pyarrow", "h5py"].contains(&p.name.as_str())),
        "the services' libraries are not in the project's environment"
    );

    let pool = WorkerPool::new(supervisor.clone(), PoolConfig::default());
    let spec = WorkerSpec::new(Role::Inspector, "p1", &root, &app_python, &runtime);
    let lease = pool
        .get(&spec, None)
        .await
        .expect("the inspector starts on the app's Python");
    // The worker runs on the app's interpreter, not the project's.
    let command = lease.worker.info().unwrap().command;
    assert_eq!(command, app_python.display().to_string());
    assert_ne!(command, env.python().display().to_string());
    let mut client =
        InspectorServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
    let reply = client
        .inspect_artifact(InspectArtifactRequest {
            request_id: "e2e".into(),
            path: model,
        })
        .await
        .unwrap()
        .into_inner();
    assert_eq!(reply.format, "onnx");
    assert!(reply.node_count > 0);
    drop(lease);

    // Tables are an app service too (DuckDB is one of the app's libraries).
    let csv = root.join("d.csv");
    std::fs::write(&csv, "a,b\n1,x\n2,y\n").unwrap();
    let tables = pool
        .get(
            &WorkerSpec::new(Role::Tables, "p1", &root, &app_python, &runtime),
            None,
        )
        .await
        .expect("the table service starts on the app's Python");
    let mut client =
        TableServiceClient::with_interceptor(tables.worker.channel(), tables.worker.auth());
    let described = client
        .describe_table(DescribeTableRequest {
            request_id: "e2e".into(),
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

    // Notebooks: the service that hosts kernels is the app's; the kernel itself runs the PROJECT's Python.
    let notebook = root.join("n.ipynb");
    std::fs::write(&notebook, "{}").unwrap();
    let key = notebook.display().to_string();
    let host = pool
        .get(
            &WorkerSpec::new(Role::Notebook, "p1", &root, &app_python, &runtime),
            Some(&key),
        )
        .await
        .expect("the notebook service starts on the app's Python");
    assert_eq!(
        host.worker.info().unwrap().command,
        app_python.display().to_string()
    );
    let mut client =
        NotebookServiceClient::with_interceptor(host.worker.channel(), host.worker.auth());
    let started = client
        .start_kernel(StartKernelRequest {
            request_id: "e2e".into(),
            path: key.clone(),
            python: env.python().display().to_string(),
            working_dir: String::new(),
            env_json: String::new(),
            sandbox_json: serde_json::json!({"network": false, "readable": [], "writable": [root.display().to_string()]}).to_string(),
        })
        .await
        .expect("a kernel starts on the project's Python, which has ipykernel")
        .into_inner();
    assert_eq!(started.state, "idle", "{started:?}");
    let mut events = client
        .execute(ExecuteRequest {
            request_id: "e2e".into(),
            path: key,
            code: "import sys; print(sys.executable)".into(),
        })
        .await
        .unwrap()
        .into_inner();
    let mut output = String::new();
    while let Some(event) = events.message().await.unwrap() {
        output.push_str(&event.event_json);
    }
    // The kernel's interpreter is the project environment's (compared by the folder, which survives symlinks).
    let env_dir = env
        .python()
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .display()
        .to_string();
    assert!(
        output.contains(&env_dir),
        "the kernel ran on {output}, not in {env_dir}"
    );
    assert!(!output.contains(
        &app_python
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .display()
            .to_string()
    ));
    drop(host);
    pool.shutdown().await;
}
