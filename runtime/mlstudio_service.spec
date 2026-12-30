# PyInstaller recipe for the runtime's native executable (`mlstudio-service --role X`). Built by
# scripts/runtime_tasks.py (`bundle_service`); not meant to be run by hand.
#
# What is frozen: the gRPC services and the adapters, with the libraries they use. What is not: ML Studio's scripts and the
# `adapters` source that a project's own Python imports (training, evaluation, conversion). Those are shipped as plain
# files beside it (`runtime/`) and the app tells the executable where (MLSTUDIO_RUNTIME).
from PyInstaller.utils.hooks import collect_all, collect_submodules

hidden = []
datas = []
binaries = []

# Formats and services are found by import at run time (the adapter registry), so they are named here.
for package in ("adapters", "services", "mlstudio"):
    hidden += collect_submodules(package)

# Libraries that carry native code or data files of their own.
for package in (
    "onnxruntime",
    "onnx",
    "cv2",
    "ai_edge_litert",
    "llama_cpp",
    "duckdb",
    "pyarrow",
    "h5py",
    "tokenizers",
    "pycocotools",
    "grpc",
    "PIL",
):
    try:
        found = collect_all(package)
    except Exception:  # not installed on this platform
        continue
    datas += found[0]
    binaries += found[1]
    hidden += found[2]

a = Analysis(
    ["run_service.py"],
    pathex=[".", "generated"],
    binaries=binaries,
    datas=datas,
    hiddenimports=hidden,
    # A project's own libraries are never part of the app's services.
    excludes=[
        "torch",
        "torchvision",
        "tensorflow",
        "matplotlib",
        "tkinter",
        "IPython",
        "ipykernel",
        "pytest",
        "ruff",
        "PyInstaller",
    ],
)
pyz = PYZ(a.pure)
exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name="mlstudio-service",
    console=True,
)
coll = COLLECT(exe, a.binaries, a.datas, name="service")
