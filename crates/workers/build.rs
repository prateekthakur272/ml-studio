// The worker interfaces come from contracts/proto, the one thing shared with the Python workers.
fn main() -> Result<(), Box<dyn std::error::Error>> {
    // A vendored protoc, so building needs no tool installed on the machine.
    std::env::set_var("PROTOC", protoc_bin_vendored::protoc_bin_path()?);
    let proto = std::path::Path::new("../../contracts/proto");
    let files: Vec<_> = [
        "mlstudio/runtime/v1/inspector.proto",
        "mlstudio/runtime/v1/inference.proto",
        "mlstudio/runtime/v1/dataset.proto",
        "mlstudio/runtime/v1/camera.proto",
        "mlstudio/runtime/v1/notebook.proto",
        "mlstudio/runtime/v1/table.proto",
        "mlstudio/runtime/v1/tasks.proto",
        "mlstudio/binder/v1/service_manager.proto",
    ]
    .iter()
    .map(|f| proto.join(f))
    .collect();
    tonic_build::configure()
        .build_server(true)
        .compile_protos(&files, &[proto])?;
    for file in &files {
        println!("cargo:rerun-if-changed={}", file.display());
    }
    println!("cargo:rerun-if-changed=build.rs");
    Ok(())
}
