# ML Studio --- Implementation Specification

> **Note.** This is the original requirements document and is partly superseded: for example, the core is Rust, not
> C++, and there is no database. For how ML Studio works today see [ARCHITECTURE.md](ARCHITECTURE.md), and for what
> changed and why see [DECISIONS.md](../DECISIONS.md).

> **Purpose:** This document is the implementation source of truth for
> an AI coding agent (including Claude Code) and the engineering team.
>
> **Product:** ML Studio (working name)\
> **Document:** Product requirements, system architecture, engineering
> plan, and implementation contract\
> **Version:** 1.0\
> **Status:** Proposed --- decisions marked `TBD` require confirmation\
> **Target OS:** Windows, macOS, Linux\
> **Primary stack:** Flutter/Dart + C++ + Python\
> **Execution model:** Local-first desktop application with isolated
> background workers

------------------------------------------------------------------------

# 0. Instructions for the coding agent

This specification describes a multi-release product. **Do not attempt
to implement every planned capability in one pass.** Build the
repository foundation and MVP first, verify it, and then proceed
milestone by milestone.

## 0.1 Required working method

1.  Inspect the existing repository before changing anything.
2.  If the repository is empty, initialize the structure in Section 17.
3.  Read this document completely before implementation.
4.  Create `IMPLEMENTATION_PLAN.md` containing tasks, dependencies,
    risks, and acceptance checks.
5.  Create `DECISIONS.md` for architectural decisions and unresolved
    questions.
6.  Implement only the current milestone and its explicitly listed
    acceptance criteria.
7.  Prefer small, testable changes over large rewrites.
8.  Do not replace a working subsystem merely to match a preferred
    library.
9.  Do not invent unsupported framework capabilities. Verify APIs
    against installed package versions and official documentation.
10. Keep the application buildable after each milestone.
11. Run relevant formatting, static analysis, unit tests, integration
    tests, and builds before declaring a milestone complete.
12. Report completed work, commands run, test results, known
    limitations, and the next milestone.

## 0.2 Engineering rules

-   Do not create placeholder buttons that appear functional but do
    nothing. Mark future features as unavailable or omit them from the
    active UI.
-   Do not silently swallow exceptions. Return structured errors and log
    useful diagnostic context without secrets or tensor contents.
-   Do not block the Flutter UI thread with file parsing, graph layout,
    tensor calculations, or ML workloads.
-   Do not load entire model checkpoints or tensors into UI memory by
    default.
-   Do not deserialize untrusted pickle-based artifacts automatically.
-   Do not execute imported Python code merely to inspect metadata
    unless the user explicitly approves the action and the risk is
    explained.
-   Do not claim a model is fully supported if only some of its metadata
    or operators can be read.
-   Preserve unknown framework-specific attributes in the model
    representation where possible.
-   Keep framework-specific behavior inside adapters, not in generic UI
    components.
-   Use typed interfaces and versioned IPC messages.
-   Add tests with each feature; do not defer all testing until the end.
-   Keep generated code reproducible and document its generation
    command.
-   Avoid premature microservices, cloud infrastructure, distributed
    execution, and plugin sandboxing in the MVP.

## 0.3 Milestone gate

A milestone is complete only when: - Its acceptance criteria pass. - The
relevant automated tests pass. - The app builds for the available target
environment. - Documentation and known limitations are updated. - No
unrelated regression is knowingly left unresolved.

------------------------------------------------------------------------

# 1. Product definition

## 1.1 Vision

ML Studio is a cross-platform desktop IDE for machine-learning
engineers, researchers, and model developers. It provides one integrated
workspace to inspect model architecture and weights, explore datasets,
configure and run training, fine-tune models, evaluate results, profile
performance, and manage experiments.

The application is an orchestration, inspection, and visualization
environment. It integrates established ML frameworks and runtimes; it
does not reimplement their numerical execution engines.

## 1.2 Core product capabilities

1.  **Model Explorer:** import models and checkpoints; inspect model
    metadata, graph structure, layers, operators, inputs, outputs, and
    parameters.
2.  **Tensor Inspector:** inspect tensor metadata, bounded slices,
    numerical summaries, distributions, and checkpoint differences.
3.  **Architecture Viewer:** interactively navigate computational graphs
    and inspect node dependencies.
4.  **Dataset Explorer:** register datasets, preview samples, inspect
    schemas and distributions, and configure splits.
5.  **Training Studio:** configure, launch, monitor, cancel, and recover
    supported training runs.
6.  **Fine-tuning Studio:** manage transfer learning, frozen layers,
    LoRA, and other adapter-supported workflows.
7.  **Evaluation Lab:** run inference and dataset evaluation; inspect
    metrics and predictions.
8.  **Performance Lab:** benchmark inference, inspect resource
    utilization, and consume framework profiler output.
9.  **Experiment Manager:** retain run configurations, metrics, logs,
    artifacts, checkpoints, and lineage.
10. **Runtime Manager:** discover Python environments, framework
    versions, CPU/GPU devices, and worker status.
11. **Extension System:** add framework adapters, importers, metrics,
    and visualizations in a later release.

## 1.3 Product principles

-   Local-first by default.
-   Framework-independent application core.
-   Explicit capability reporting per adapter.
-   Worker-process isolation for ML execution.
-   Bounded memory use and lazy data access.
-   Reproducible experiments.
-   Safe handling of untrusted artifacts.
-   Modular architecture and documented interfaces.
-   No silent conversion or loss of model semantics.

## 1.4 Target users

-   ML engineers.
-   Deep-learning researchers.
-   Applied AI engineers.
-   Model developers and fine-tuning practitioners.
-   Students and practitioners learning model internals.

## 1.5 Primary user journeys

### Journey A --- Inspect a model

1.  Create or open a project.
2.  Import a supported model artifact.
3.  Review detected format, framework, artifact type, and capabilities.
4.  Open its graph or model structure.
5.  Select a node/layer.
6.  Inspect attributes, inputs, outputs, parameters, and tensor
    metadata.
7.  Open a tensor and inspect a bounded slice and statistics.
8.  Save the model reference and inspection state in the project.

### Journey B --- Inspect weights

1.  Import a supported checkpoint or SafeTensors file.
2.  Browse tensor names.
3.  Filter by name, shape, or data type.
4.  Inspect shape, rank, dtype, byte size, and summary statistics.
5.  Request a bounded slice.
6.  View a histogram.
7.  Compare a compatible tensor from another checkpoint.

### Journey C --- Train and evaluate

1.  Select a model or training entry point.
2.  Select a dataset.
3.  Configure a supported training recipe.
4.  Validate dependencies and device availability.
5.  Launch a worker.
6.  Observe status, logs, metrics, and resource usage.
7.  Cancel or complete the run.
8.  Save checkpoints and run metadata.
9.  Evaluate a selected checkpoint.
10. Compare evaluation results with another run.

------------------------------------------------------------------------

# 2. Scope and release strategy

## 2.1 MVP scope

The MVP is a **model inspection desktop IDE**, not the entire eventual
ML lifecycle.

MVP must include: - Flutter desktop application shell. - Project
creation/opening. - Model artifact import. - ONNX graph inspection. -
SafeTensors metadata and tensor inspection. - PyTorch
state-dictionary/checkpoint inspection through a Python adapter, with
safe-loading restrictions. - Model metadata and graph-node properties. -
Bounded tensor value access. - Basic tensor statistics. - Basic graph
search, pan, zoom, selection, and fit-to-view. - Local SQLite metadata
persistence. - Python worker process and versioned IPC. - C++ library
foundation, used only where it provides a concrete benefit. - Structured
logs, diagnostics, and error handling. - Automated tests and build
documentation.

## 2.2 Later releases

  -----------------------------------------------------------------------
  Release                             Scope
  ----------------------------------- -----------------------------------
  R0                                  Repository, build system, desktop
                                      shell, project model, IPC prototype

  R1                                  ONNX graph viewer and
                                      SafeTensors/PyTorch checkpoint
                                      inspection

  R2                                  Tensor analysis, histograms,
                                      checkpoint comparison,
                                      large-artifact optimization

  R3                                  PyTorch training orchestration,
                                      live metrics, checkpointing,
                                      evaluation

  R4                                  Dataset Explorer, fine-tuning
                                      workflows, profiling

  R5                                  TensorFlow/JAX/Hugging
                                      Face/classical ML adapters, plugin
                                      SDK

  R6                                  Remote execution, distributed
                                      training, deployment integrations,
                                      collaboration
  -----------------------------------------------------------------------

Do not implement R3-R6 while R0-R2 are incomplete and verified.

## 2.3 Explicit non-goals for MVP

-   Implementing training algorithms from scratch.
-   General-purpose code editor or notebook environment.
-   Cloud-hosted training or collaboration.
-   Distributed training.
-   Full visual architecture editing.
-   Universal support for all model formats.
-   Automatic deployment or serving.
-   Automatic arbitrary Python-code execution.
-   General plugin marketplace.
-   Full experiment-tracking server.

------------------------------------------------------------------------

# 3. Functional requirements

Priority: - **P0:** MVP blocker. - **P1:** next major release. - **P2:**
advanced/later.

## 3.1 Application shell and workspace

  -----------------------------------------------------------------------
  ID                      Requirement             Priority
  ----------------------- ----------------------- -----------------------
  APP-001                 Run as a desktop        P0
                          application on Windows, 
                          macOS, and Linux.       

  APP-002                 Provide a multi-panel   P0
                          workspace with          
                          resizable panels.       

  APP-003                 Support multiple open   P0
                          resources in tabs.      

  APP-004                 Provide project         P0
                          navigation and a        
                          central content area.   

  APP-005                 Persist window and      P1
                          workspace state.        

  APP-006                 Provide command search  P1
                          and keyboard shortcuts. 

  APP-007                 Display background      P0
                          tasks and worker state. 

  APP-008                 Provide light and dark  P1
                          themes.                 

  APP-009                 Provide accessible      P1
                          labels and keyboard     
                          navigation.             

  APP-010                 Avoid showing           P0
                          unimplemented features  
                          as working controls.    
  -----------------------------------------------------------------------

## 3.2 Project management

  -----------------------------------------------------------------------
  ID                      Requirement             Priority
  ----------------------- ----------------------- -----------------------
  PRJ-001                 Create, open, close,    P0
                          and delete projects.    

  PRJ-002                 Organize model          P0
                          references, datasets,   
                          runs, and artifacts.    

  PRJ-003                 Register a local        P0
                          artifact by reference   
                          or copy it into project 
                          storage.                

  PRJ-004                 Persist project         P0
                          metadata in SQLite.     

  PRJ-005                 Detect missing or moved P1
                          artifact paths.         

  PRJ-006                 Export project metadata P1
                          and provide a           
                          backup/relocation       
                          workflow.               
  -----------------------------------------------------------------------

## 3.3 Artifact import and model formats

  ---------------------------------------------------------------------------
  ID                      Requirement                 Priority
  ----------------------- --------------------------- -----------------------
  MOD-001                 Import supported local      P0
                          model artifacts.            

  MOD-002                 Detect format, file size,   P0
                          and available metadata.     

  MOD-003                 Distinguish graph-only,     P0
                          weights-only, and complete  
                          model artifacts.            

  MOD-004                 Report partial support and  P0
                          unsupported operators.      

  MOD-005                 Inspect ONNX graph          P0
                          metadata.                   

  MOD-006                 Inspect SafeTensors         P0
                          metadata and tensors.       

  MOD-007                 Inspect supported PyTorch   P0
                          state                       
                          dictionaries/checkpoints.   

  MOD-008                 Preserve source artifact    P0
                          without modifying it.       

  MOD-009                 Add TensorFlow/Keras,       P1/P2
                          JAX/Flax, TFLite, GGUF,     
                          scikit-learn, XGBoost, and  
                          LightGBM adapters later.    

  MOD-010                 Warn and require explicit   P0
                          consent before unsafe       
                          deserialization.            
  ---------------------------------------------------------------------------

A PyTorch state dictionary contains parameters but does not necessarily
contain enough information to reconstruct the architecture. The UI must
explain this distinction.

Pickle-based formats may execute code during deserialization. Prefer
safer formats and restricted metadata inspection. Never automatically
unpickle an untrusted artifact.

## 3.4 Architecture and graph explorer

  -----------------------------------------------------------------------
  ID                      Requirement             Priority
  ----------------------- ----------------------- -----------------------
  GRAPH-001               Render nodes and edges  P0
                          for supported graph     
                          formats.                

  GRAPH-002               Pan, zoom, fit-to-view, P0
                          and select nodes.       

  GRAPH-003               Show selected node      P0
                          attributes and operator 
                          type.                   

  GRAPH-004               Show known inputs,      P0
                          outputs, and tensor     
                          metadata.               

  GRAPH-005               Search by node name and P0
                          operator.               

  GRAPH-006               Highlight               P1
                          upstream/downstream     
                          dependencies.           

  GRAPH-007               Support nested graphs   P1
                          where the format        
                          exposes them.           

  GRAPH-008               Display parameter count P1
                          and estimated           
                          operations where valid. 

  GRAPH-009               Handle large graphs     P0
                          without blocking the    
                          UI.                     

  GRAPH-010               Mark dynamic, inferred, P0
                          missing, and unknown    
                          values distinctly.      

  GRAPH-011               Preserve source node    P0
                          identifiers for         
                          traceability.           
  -----------------------------------------------------------------------

## 3.5 Tensor and weight inspector

  -----------------------------------------------------------------------
  ID                      Requirement             Priority
  ----------------------- ----------------------- -----------------------
  TENSOR-001              Browse named tensors,   P0
                          parameters, and         
                          buffers.                

  TENSOR-002              Show shape, rank,       P0
                          dtype, byte size, and   
                          source.                 

  TENSOR-003              Retrieve bounded tensor P0
                          slices.                 

  TENSOR-004              Calculate min, max,     P0
                          mean, standard          
                          deviation, and finite   
                          counts.                 

  TENSOR-005              Detect NaN and          P0
                          infinity.               

  TENSOR-006              Display histograms.     P1

  TENSOR-007              Estimate sparsity and   P1
                          zero ratio.             

  TENSOR-008              Compare compatible      P1
                          tensors across          
                          checkpoints.            

  TENSOR-009              Use lazy access,        P0
                          paging, and bounded     
                          caches.                 

  TENSOR-010              Distinguish exact       P0
                          statistics from         
                          sampled/estimated       
                          statistics.             
  -----------------------------------------------------------------------

## 3.6 Dataset Explorer

  -----------------------------------------------------------------------
  ID                      Requirement             Priority
  ----------------------- ----------------------- -----------------------
  DATA-001                Register local datasets P1
                          and locations.          

  DATA-002                Preview samples without P1
                          loading the full        
                          dataset.                

  DATA-003                Display schema,         P1
                          dimensions, and basic   
                          statistics.             

  DATA-004                Display class           P1
                          distributions where     
                          applicable.             

  DATA-005                Configure               P1
                          train/validation/test   
                          splits.                 

  DATA-006                Detect missing values   P2
                          and duplicates where    
                          applicable.             

  DATA-007                Preview image datasets  P2
                          and annotations.        

  DATA-008                Record dataset          P1
                          identity/version in     
                          experiment metadata.    
  -----------------------------------------------------------------------

## 3.7 Training Studio

  -----------------------------------------------------------------------
  ID                      Requirement             Priority
  ----------------------- ----------------------- -----------------------
  TRAIN-001               Configure a supported   P1
                          training workload.      

  TRAIN-002               Configure model,        P1
                          dataset, optimizer,     
                          loss, batch size,       
                          epochs, and learning    
                          rate where applicable.  

  TRAIN-003               Start and cancel a run. P1

  TRAIN-004               Execute training        P0
                          outside the UI process. 

  TRAIN-005               Stream logs, status,    P1
                          and metrics.            

  TRAIN-006               Display training and    P1
                          validation curves.      

  TRAIN-007               Save checkpoints and    P1
                          run metadata.           

  TRAIN-008               Record framework        P1
                          version, environment,   
                          seed, and dataset       
                          reference.              

  TRAIN-009               Retain diagnostics for  P0
                          failed runs.            

  TRAIN-010               Support mixed           P2
                          precision,              
                          accumulation, clipping, 
                          and schedulers when     
                          adapter-supported.      

  TRAIN-011               Support distributed     P2
                          configuration through a 
                          later adapter.          
  -----------------------------------------------------------------------

## 3.8 Fine-tuning Studio

-   Transfer learning and feature extraction. P2
-   Layer freezing/unfreezing. P2
-   LoRA and PEFT integrations. P2
-   Fine-tuning configuration and run tracking. P2
-   Base-model/checkpoint lineage. P2
-   Base-vs-fine-tuned evaluation comparison. P2

## 3.9 Evaluation Lab

-   Single-input inference for supported models. P1
-   Dataset evaluation. P1
-   Classification metrics: accuracy, precision, recall, F1, confusion
    matrix. P1
-   Regression metrics: MAE, MSE, RMSE, R² where applicable. P1
-   Per-class metrics. P1
-   Prediction comparison across model versions. P1
-   Persist evaluation configuration and results. P1
-   Custom metrics via adapter/plugin. P2

Metrics must be task-aware. Do not show classification metrics for
regression tasks unless explicitly configured.

## 3.10 Performance Lab

-   Inference latency and throughput benchmarking. P1
-   CPU, memory, and accelerator discovery. P1
-   Worker resource monitoring. P1
-   Framework operator profiling. P2
-   Memory profiling. P2
-   Quantization and pruning integrations. P2
-   Record benchmark hardware, software, warm-up, iteration count, batch
    size, and precision. P1

## 3.11 Experiment Manager

-   Create and list runs. P1
-   Store configuration, status, metrics, timestamps, logs, and
    artifacts. P1
-   Compare runs and checkpoints. P1
-   Track model and checkpoint lineage. P1
-   Store notes and reproducibility metadata. P1
-   Export experiment reports. P2

## 3.12 Runtime and hardware manager

-   Detect available Python environments. P1
-   Detect installed framework versions. P1
-   Detect system CPU and memory. P1
-   Report framework-visible devices separately from system-detected
    devices. P1
-   Allow device selection where supported. P1
-   Explain missing drivers/backends and dependency conflicts. P0
-   Avoid modifying global Python environments silently. P0
-   Provide concurrency/resource limits where feasible. P1

------------------------------------------------------------------------

# 4. System architecture

## 4.1 Architectural style

Use a modular desktop application with separate worker processes:

-   Flutter process: presentation, navigation, UI state, user
    interaction.
-   Application service process: project metadata, task orchestration,
    persistence, capability registry.
-   C++ library: performance-sensitive algorithms and utilities where
    profiling justifies native code.
-   Python worker processes: framework-specific inspection, training,
    evaluation, inference, and profiling.
-   SQLite: local metadata persistence.
-   Local filesystem: model files, datasets, checkpoints, logs, and
    artifacts.

The application service may initially run in the Flutter process if it
is cleanly separated by interfaces. Do not add a separate always-running
service process unless it materially improves isolation or lifecycle
management. Python ML workers must remain separate processes.

## 4.2 Architecture diagram

``` text
+-----------------------------------------------------------+
|                  Flutter Desktop Process                  |
|                                                           |
|  Workspace / Navigation / Model Graph / Tensor Inspector |
|  Charts / Dataset UI / Training UI / Settings             |
|                                                           |
|  Dart application services + state management            |
+------------------------------+----------------------------+
                               |
                        typed IPC client
                         gRPC / Protobuf
                               |
+------------------------------v----------------------------+
|                Local Application Services                 |
|                                                           |
| Project Service | Artifact Registry | Task Orchestrator   |
| Metadata Store  | Capability Catalog | Event Router       |
+-----------+-------------------------+---------------------+
            |                         |
            | C ABI / FFI             | Worker process API
            |                         |
+-----------v------------+   +--------v---------------------+
|       C++ Core         |   |      Python Runtime Workers  |
|                       |   |                              |
| Graph algorithms      |   | ONNX adapter                 |
| Tensor utilities      |   | SafeTensors adapter          |
| Layout/data utilities |   | PyTorch adapter              |
| Profiling utilities   |   | Training/evaluation workers  |
+-----------------------+   +------------------------------+
            |                         |
            +-------------+-----------+
                          |
+-------------------------v-------------------------------+
|                 Local machine resources                 |
| CPU / RAM / GPU / OS accelerator APIs / filesystem       |
+---------------------------------------------------------+
```

## 4.3 Component responsibilities

### Flutter presentation layer

Owns: - Window and workspace layout. - Navigation and tab management. -
User interaction and validation feedback. - Graph and tensor
visualization. - Charts and tables. - Task progress presentation. -
Accessibility and themes.

Must not own: - ML framework imports. - Long-running training loops. -
Unbounded tensor storage. - Blocking file parsing. - Direct database
access scattered across widgets.

### Dart application layer

Owns: - Application use cases. - Project and artifact workflows. - IPC
client. - UI-facing repository interfaces. - Task state and event
handling. - Local preference management.

Use clear separation between widgets, application services, domain
models, and data/IPC implementations.

### C++ core

Use C++ only for components with a clear performance or interoperability
reason: - Graph traversal and transformations. - Graph layout support if
profiling justifies it. - Tensor metadata and bounded buffer
utilities. - Large-data processing helpers. - Shared algorithms needed
by multiple runtimes.

Do not duplicate NumPy/PyTorch tensor computation unnecessarily. Do not
build a second ML framework.

Expose a narrow, versioned C ABI if Dart FFI is used. Avoid exposing C++
classes, STL containers, exceptions, or compiler-specific ABI details
directly to Dart.

### Python runtime

Owns: - Framework discovery. - ONNX parsing/runtime integration. -
SafeTensors reading. - PyTorch checkpoint inspection. -
Framework-specific graph/model metadata extraction. - Training,
inference, evaluation, and profiling. - Python package/environment
diagnostics.

Python worker processes must not depend on Flutter UI code.

### Application services

Own: - Project lifecycle. - SQLite persistence. - Artifact references. -
Task lifecycle and worker supervision. - Capability discovery. - IPC
server/client boundary. - Event delivery and error normalization.

------------------------------------------------------------------------

# 5. IPC and runtime contract

## 5.1 Communication principles

-   Use gRPC with Protocol Buffers for typed request/response and
    streaming events.
-   Version the service package and messages.
-   Include `request_id` and `task_id` where relevant.
-   Use explicit error codes and structured details.
-   Use streaming for logs, metrics, progress, and task events.
-   Do not send large tensor payloads as ordinary protobuf messages.
-   Use bounded chunks or file-backed/shared-memory descriptors for
    large data.
-   Authenticate local IPC connections using OS-appropriate local
    security mechanisms where supported.
-   Bind only to loopback or a local IPC transport; never expose an
    unauthenticated public network listener.

## 5.2 Initial service methods

Illustrative contract; refine the `.proto` files during R0.

``` protobuf
syntax = "proto3";

package mlstudio.runtime.v1;

service RuntimeService {
  rpc GetHealth(HealthRequest) returns (HealthResponse);
  rpc GetCapabilities(CapabilitiesRequest) returns (CapabilitiesResponse);
  rpc InspectArtifact(InspectArtifactRequest) returns (InspectArtifactResponse);
  rpc GetGraph(GetGraphRequest) returns (GraphResponse);
  rpc GetTensorMetadata(GetTensorMetadataRequest)
      returns (TensorMetadataResponse);
  rpc ReadTensorSlice(ReadTensorSliceRequest)
      returns (ReadTensorSliceResponse);
  rpc StartTask(StartTaskRequest) returns (StartTaskResponse);
  rpc CancelTask(CancelTaskRequest) returns (CancelTaskResponse);
  rpc StreamTaskEvents(StreamTaskEventsRequest)
      returns (stream TaskEvent);
}

message HealthRequest {}
message HealthResponse {
  string worker_version = 1;
  bool ready = 2;
}

message CapabilitiesRequest {}
message CapabilitiesResponse {
  repeated string supported_formats = 1;
  repeated string supported_operations = 2;
  repeated string frameworks = 3;
}

message InspectArtifactRequest {
  string artifact_uri = 1;
  string requested_adapter = 2;
  bool metadata_only = 3;
}

message InspectArtifactResponse {
  string artifact_id = 1;
  string artifact_kind = 2;
  string format = 3;
  string framework = 4;
  string framework_version = 5;
  string support_level = 6;
  repeated string warnings = 7;
}

message GetGraphRequest {
  string artifact_id = 1;
}

message GraphResponse {
  string graph_id = 1;
  bytes graph_payload = 2;
  string payload_format = 3;
}

message GetTensorMetadataRequest {
  string artifact_id = 1;
  string tensor_key = 2;
}

message TensorMetadataResponse {
  string tensor_key = 1;
  repeated int64 shape = 2;
  string dtype = 3;
  uint64 byte_size = 4;
  string storage_kind = 5;
}

message ReadTensorSliceRequest {
  string artifact_id = 1;
  string tensor_key = 2;
  repeated int64 starts = 3;
  repeated int64 lengths = 4;
}

message ReadTensorSliceResponse {
  repeated double values = 1;
  repeated int64 shape = 2;
  string dtype = 3;
  bool values_converted_to_double = 4;
}

message StartTaskRequest {
  string task_type = 1;
  bytes configuration_json = 2;
}

message StartTaskResponse {
  string task_id = 1;
  string status = 2;
}

message CancelTaskRequest {
  string task_id = 1;
}

message CancelTaskResponse {
  bool accepted = 1;
}

message StreamTaskEventsRequest {
  string task_id = 1;
}

message TaskEvent {
  string task_id = 1;
  string event_type = 2;
  int64 timestamp_unix_ms = 3;
  bytes payload_json = 4;
}
```

Important: this is a starting example, not a finalized schema. For
production, tensor slice responses should use a typed binary encoding or
shared-memory/file descriptor rather than `repeated double` for large
tensors. Preserve integer precision and original dtype.

## 5.3 Task lifecycle

Define a state machine:

``` text
CREATED
   |
   v
QUEUED ---> REJECTED
   |
   v
STARTING ---> FAILED
   |
   v
RUNNING ---> CANCELLING ---> CANCELLED
   |              |
   |              +-------> FAILED
   v
COMPLETED
```

Requirements: - Invalid transitions must be rejected. - Every terminal
state must include timestamps and final diagnostics. - Cancellation must
be idempotent. - A worker crash must mark active tasks as failed or
interrupted. - The UI must distinguish queued, starting, running,
cancelling, completed, cancelled, failed, and interrupted states. -
Recovery must never claim a workload resumed unless the framework
adapter confirms it.

## 5.4 Worker lifecycle

1.  Application starts and checks worker availability.
2.  Runtime manager selects a configured Python environment.
3.  Worker is spawned with explicit arguments and a controlled
    environment.
4.  Worker reports protocol version, runtime version, and capabilities.
5.  Application validates compatibility.
6.  Requests are sent over local IPC.
7.  Worker emits structured events and logs.
8.  Cancellation is requested cooperatively.
9.  Worker shuts down cleanly or is terminated after a documented
    timeout.
10. Application records final status and diagnostics.

------------------------------------------------------------------------

# 6. Unified model representation (IR)

## 6.1 Purpose

The internal model representation supports graph visualization, metadata
exchange, search, and cross-module navigation. It is not an executable
universal model format and must not erase framework-specific semantics.

## 6.2 Required concepts

-   Model identity and source artifact.
-   Source framework, version, and format.
-   Graphs and subgraphs.
-   Nodes and edges.
-   Operator name and domain.
-   Operator attributes.
-   Graph inputs and outputs.
-   Tensor metadata.
-   Parameter and buffer references.
-   Dynamic and symbolic dimensions.
-   Source node identifiers.
-   Unknown/unmapped attributes.
-   Warnings and support level.
-   Provenance for each property: source-declared, inferred, computed,
    or unknown.

## 6.3 Illustrative model IR

``` json
{
  "schema_version": "1.0",
  "model": {
    "id": "model_001",
    "name": "ImageClassifier",
    "source_format": "onnx",
    "framework": "pytorch",
    "framework_version": null,
    "artifact_uri": "file:///models/classifier.onnx",
    "graphs": [
      {
        "id": "main",
        "name": "main",
        "inputs": [
          {
            "name": "input",
            "shape": [1, 3, 224, 224],
            "dtype": "float32"
          }
        ],
        "outputs": [],
        "nodes": [
          {
            "id": "node_001",
            "source_id": "Conv_0",
            "name": "conv_1",
            "domain": "ai.onnx",
            "operator": "Conv",
            "inputs": ["input"],
            "outputs": ["conv_1_out"],
            "attributes": {
              "kernel_shape": [3, 3],
              "strides": [1, 1]
            },
            "parameters": [],
            "metadata": {
              "support_level": "full"
            }
          }
        ],
        "edges": []
      }
    ]
  }
}
```

## 6.4 IR rules

-   Shapes may contain symbolic or unknown dimensions.
-   Dtypes must use a documented canonical vocabulary while retaining
    source dtype strings.
-   Unknown attributes must not be discarded.
-   Graph order must preserve source order when meaningful.
-   Tensor data must be referenced, not embedded in the IR.
-   The IR schema must be versioned and validated.
-   Importers must retain source artifact identity and traceability.

------------------------------------------------------------------------

# 7. Data model and persistence

## 7.1 Storage strategy

SQLite stores metadata; the filesystem stores large artifacts.

Do not put model weights, datasets, or large logs into SQLite blobs by
default.

## 7.2 Initial entities

### Project

-   `id`
-   `name`
-   `root_path`
-   `created_at`
-   `updated_at`
-   `schema_version`

### Artifact

-   `id`
-   `project_id`
-   `display_name`
-   `uri`
-   `format`
-   `artifact_kind`
-   `size_bytes`
-   `checksum` (optional and computed asynchronously)
-   `created_at`
-   `availability_status`

### Model

-   `id`
-   `project_id`
-   `artifact_id`
-   `name`
-   `framework`
-   `framework_version`
-   `support_level`
-   `metadata_json`
-   `created_at`

### ExperimentRun

-   `id`
-   `project_id`
-   `model_id`
-   `run_name`
-   `task_type`
-   `status`
-   `configuration_json`
-   `environment_json`
-   `started_at`
-   `ended_at`

### Metric

-   `id`
-   `run_id`
-   `name`
-   `value`
-   `step`
-   `timestamp`

### RunArtifact

-   `id`
-   `run_id`
-   `artifact_id`
-   `role`

### Dataset

-   `id`
-   `project_id`
-   `name`
-   `uri`
-   `format`
-   `metadata_json`
-   `version_label`

### Task

-   `id`
-   `project_id`
-   `task_type`
-   `status`
-   `worker_id`
-   `created_at`
-   `updated_at`
-   `error_json`

## 7.3 Database requirements

-   Use migrations.
-   Use foreign keys.
-   Use transactions for multi-record operations.
-   Add indexes for project, run, status, and timestamp queries.
-   Store timestamps in UTC.
-   Store paths/URIs in a normalized, documented form.
-   Never assume a registered file still exists.
-   Validate JSON before persisting structured metadata.
-   Keep database access behind repositories/services.

------------------------------------------------------------------------

# 8. UI and interaction specification

## 8.1 Main navigation

Planned navigation: 1. Home 2. Projects 3. Models 4. Architecture 5.
Weights 6. Datasets 7. Training 8. Fine-tuning 9. Evaluation 10.
Profiling 11. Experiments 12. Hardware 13. Extensions 14. Settings

Only implement active destinations for delivered features.

## 8.2 Main application layout

Recommended desktop layout: - Top: application menu, project title,
global commands, runtime status. - Left: project explorer and
navigation. - Center: tabbed work area. - Right: contextual
properties/inspector. - Bottom: task output, logs, diagnostics, and
background tasks.

The layout must be responsive to smaller desktop windows and allow
panels to collapse.

## 8.3 Model Explorer screen

Required regions: - Artifact summary header. - Model/graph tree. -
Central graph canvas. - Node property inspector. - Search/filter
controls. - Import warnings and support status.

Interactions: - Select node. - Search node. - Pan/zoom graph. - Fit
graph. - Focus upstream/downstream. - Open connected tensor metadata. -
Navigate from a parameter to its tensor in the tensor inspector.

## 8.4 Tensor Inspector screen

Required regions: - Tensor list with search. - Metadata header. -
Dimension/shape display. - Bounded value table. - Summary statistics. -
Histogram (later milestone). - Loading and sampling indicators.

Interactions: - Select tensor. - Choose dimension/slice. - Page through
values. - Copy selected values/metadata. - Export a bounded slice where
appropriate.

## 8.5 Training screen (later release)

Required regions: - Configuration editor. - Runtime/device selector. -
Start/cancel controls. - Task status. - Live metrics. - Logs. -
Checkpoint list. - Resource monitoring.

## 8.6 UX rules

-   Every asynchronous operation shows pending/running/completed/failed
    state.
-   Destructive actions require confirmation.
-   Errors include a human-readable explanation and diagnostic
    identifier.
-   Empty states explain the next action.
-   Unknown/inferred values are visibly distinguished.
-   Charts include units, labels, and meaningful legends.
-   Do not claim exact values when they are sampled or estimated.
-   UI state must recover gracefully from worker disconnection.

------------------------------------------------------------------------

# 9. Security, privacy, and trust boundaries

## 9.1 Threat assumptions

Treat imported model files, datasets, project metadata, plugins, and
Python environments as potentially untrusted.

## 9.2 Requirements

-   Never automatically execute imported Python code.
-   Do not automatically unpickle unknown artifacts.
-   Explain the risks of executable serialization formats.
-   Prefer ONNX and SafeTensors for supported metadata/weight workflows.
-   Keep worker execution local by default.
-   Do not expose unauthenticated network listeners.
-   Validate paths and reject path traversal.
-   Avoid shell-string command construction; use argument arrays.
-   Sanitize log output and do not log credentials.
-   Clearly disclose any telemetry or network transfer.
-   Keep plugin support out of MVP unless trust/permission handling is
    designed.

Isolation is not a substitute for a security boundary. Document what a
worker can access and avoid claiming sandboxing unless the OS-level
controls are actually implemented.

------------------------------------------------------------------------

# 10. Performance and reliability requirements

## 10.1 Performance

-   UI must remain interactive while a worker imports or inspects a
    model.
-   Graph layout must run off the UI thread or incrementally.
-   Tensor access must be bounded and lazy.
-   Large files must not be copied into memory without a justified
    operation.
-   Use cancellation for expensive operations where possible.
-   Avoid high-frequency IPC updates that overwhelm the UI; batch or
    throttle metrics.
-   Establish benchmark fixtures for small, medium, and large artifacts.

## 10.2 Reliability

-   Worker crash must not crash the UI.
-   Every task must reach a terminal or interrupted state.
-   Persist task/run status transitions.
-   Recover project metadata after restart.
-   Report corrupt and unsupported artifacts clearly.
-   Avoid silent partial import.
-   Add timeouts and health checks.
-   Use transactional metadata writes.

## 10.3 Initial measurable targets

These are engineering targets to validate, not guarantees for every
machine: - UI interactions should not synchronously wait for model
parsing or training. - Small fixture model import should complete within
a few seconds on a typical developer workstation. - Tensor slice
requests should return only requested data. - A worker crash should
leave the main application usable. - Memory use should be measured
against artifact size and should not scale as a full extra copy of every
inspected artifact. - Benchmark performance should be recorded on
documented hardware.

Do not hard-code arbitrary maximum model sizes. Detect constraints and
report them.

------------------------------------------------------------------------

# 11. Testing strategy

## 11.1 Flutter/Dart tests

-   Widget tests for shell, navigation, import flow, graph selection,
    tensor view, task state.
-   Unit tests for domain models, state management, repositories,
    validation.
-   Integration tests for IPC and project workflows.

## 11.2 C++ tests

-   Graph traversal and dependency tests.
-   Tensor bounds and shape validation.
-   Serialization/ABI boundary tests.
-   Large-input and malformed-input tests.

## 11.3 Python tests

-   Adapter tests using small checked-in fixtures.
-   ONNX graph metadata tests.
-   SafeTensors metadata and slice tests.
-   PyTorch state-dictionary metadata tests.
-   Worker lifecycle and protocol tests.
-   Unsafe artifact handling tests.

## 11.4 End-to-end tests

-   Create project.
-   Import ONNX model.
-   Browse graph.
-   Inspect node.
-   Inspect tensor metadata.
-   Read bounded tensor slice.
-   Restart app and reopen project.
-   Kill worker and verify UI remains alive.
-   Import malformed artifact and verify safe failure.

## 11.5 Performance tests

-   Graph with many nodes.
-   Checkpoint with many tensor entries.
-   Large tensor slice access.
-   Repeated model imports and memory reclamation.
-   IPC progress-event throughput.
-   UI frame responsiveness during graph interaction.

## 11.6 Test fixture policy

-   Use small, redistributable fixtures.
-   Document fixture source and license.
-   Never commit large proprietary models or datasets.
-   Add synthetic fixtures for edge cases.
-   Test dynamic shapes, unknown dimensions, unsupported operators, and
    malformed files.

------------------------------------------------------------------------

# 12. Observability and diagnostics

-   Use structured logs with timestamp, severity, component, task ID,
    and diagnostic code.
-   Provide a UI log viewer for active tasks.
-   Rotate local log files.
-   Keep logs free of secrets and tensor contents by default.
-   Include worker startup diagnostics.
-   Include Python executable and environment details in diagnostic
    reports, excluding secrets.
-   Provide a user-initiated diagnostic bundle export.
-   Distinguish application errors, adapter errors, unsupported
    features, and artifact validation errors.

------------------------------------------------------------------------

# 13. Build, packaging, and developer workflow

## 13.1 Toolchain

-   Flutter stable channel, pinned in project documentation.
-   Dart version compatible with the selected Flutter release.
-   CMake for C++ builds.
-   A documented C++ standard (proposed C++20).
-   Python version range documented and tested.
-   Protocol Buffers compiler and gRPC code generation
    pinned/documented.
-   SQLite.
-   Platform-specific packaging tools.

Exact version pins must be chosen during R0 based on compatibility and
verified on CI. Do not invent version numbers in code without checking
the toolchain.

## 13.2 Build targets

-   Flutter desktop app for Windows.
-   Flutter desktop app for macOS.
-   Flutter desktop app for Linux.
-   C++ library for each supported target.
-   Python worker package/environment.
-   Generated protobuf bindings.

## 13.3 CI requirements

-   Format and lint Dart.
-   Run Flutter unit/widget tests.
-   Build C++ and run native tests.
-   Run Python formatting, linting, and tests.
-   Verify protobuf generation is reproducible.
-   Build at least one desktop target on each corresponding CI runner.
-   Publish test and build artifacts for debugging.

## 13.4 Packaging

Packaging must account for: - Flutter desktop runtime. - Native C++
libraries. - Python worker/runtime strategy. - Required Python
packages. - OS-specific dynamic libraries. - Code signing/notarization
where required. - User data and project locations. - Upgrade and
migration behavior.

Do not assume that bundling every ML framework and CUDA runtime into the
installer is practical. MVP should document the supported Python
environment setup clearly.

------------------------------------------------------------------------

# 14. Error model

Use a common structured error envelope across application services and
workers.

Suggested fields: - `code`: stable machine-readable code. - `message`:
user-facing summary. - `details`: safe diagnostic context. -
`component`: source component. - `task_id`: optional associated task. -
`recoverable`: whether retry/recovery may be possible. -
`documentation_ref`: optional help topic.

Initial error categories: - `INVALID_REQUEST` - `UNSUPPORTED_FORMAT` -
`UNSUPPORTED_OPERATOR` - `ARTIFACT_CORRUPT` - `ARTIFACT_NOT_FOUND` -
`UNSAFE_FORMAT_REQUIRES_CONSENT` - `DEPENDENCY_MISSING` -
`FRAMEWORK_UNAVAILABLE` - `DEVICE_UNAVAILABLE` - `RESOURCE_EXHAUSTED` -
`WORKER_DISCONNECTED` - `TASK_CANCELLED` - `INTERNAL_ERROR`

Never expose stack traces directly as the primary user-facing error.
Keep technical diagnostics available in logs.

------------------------------------------------------------------------

# 15. Adapter architecture

## 15.1 Adapter contract

Each adapter should declare: - Adapter ID and version. - Supported
formats/frameworks. - Compatible framework versions. - Supported
capabilities. - Required dependencies. - Device/backend support if
relevant. - Security/trust requirements. - Known limitations.

Capabilities should be granular, for example: - `artifact_metadata` -
`graph_inspection` - `tensor_metadata` - `tensor_values` - `training` -
`inference` - `evaluation` - `profiling` - `fine_tuning`

The UI must query capabilities and enable only supported actions.

## 15.2 Initial adapters

### ONNX adapter

-   Read model metadata and graph.
-   Enumerate nodes, edges, inputs, outputs, initializers.
-   Expose operator domains and attributes.
-   Preserve unknown attributes.
-   Report unsupported or external-data requirements.
-   Do not execute inference as part of graph inspection.

### SafeTensors adapter

-   Read header and tensor metadata.
-   Enumerate tensor names, shapes, dtypes, and offsets.
-   Retrieve bounded tensor slices.
-   Calculate statistics in bounded chunks.
-   Avoid loading the complete file into memory.
-   Validate offsets and bounds.

### PyTorch adapter

-   Inspect supported state dictionaries/checkpoints using safe loading
    APIs where available.
-   Identify tensor entries and metadata.
-   Do not claim architecture reconstruction from weights alone.
-   Require explicit trust/consent for unsafe pickle-based loading.
-   Keep framework import/version failures actionable.
-   Training integration is a later milestone.

------------------------------------------------------------------------

# 16. Acceptance criteria by milestone

## R0 --- Foundation

-   [ ] Repository structure created.
-   [ ] Flutter desktop app launches on at least one development OS.
-   [ ] C++ library builds independently.
-   [ ] Python worker starts and reports health/capabilities.
-   [ ] IPC request/response works.
-   [ ] Worker can be stopped and restarted.
-   [ ] Project metadata can be created and persisted in SQLite.
-   [ ] CI or documented local scripts run formatting and tests.
-   [ ] Architecture decisions and setup instructions documented.

## R1 --- Inspection MVP

-   [ ] User can create/open a project.
-   [ ] User can import an ONNX file.
-   [ ] ONNX graph is parsed into the internal representation.
-   [ ] Graph renders with pan, zoom, fit, and node selection.
-   [ ] Node inspector shows operator and known attributes.
-   [ ] User can import a SafeTensors file.
-   [ ] Tensor list shows name, shape, dtype, and byte size.
-   [ ] User can inspect a bounded tensor slice.
-   [ ] User can inspect supported PyTorch checkpoint metadata safely.
-   [ ] Weights-only artifacts are not misrepresented as complete
    models.
-   [ ] Unsupported and malformed artifacts show useful diagnostics.
-   [ ] Worker crash does not crash the UI.
-   [ ] Project reopens with imported artifact references.

## R2 --- Tensor analysis

-   [ ] Basic statistics are available.
-   [ ] NaN/Inf detection is available.
-   [ ] Histogram is displayed.
-   [ ] Sampling vs exact computation is indicated.
-   [ ] Large tensor reads are bounded.
-   [ ] Memory use is benchmarked.
-   [ ] Compatible checkpoint tensors can be compared.

## R3 --- Training and evaluation

-   [ ] User can configure a supported PyTorch training workflow.
-   [ ] Training runs in a worker.
-   [ ] Logs and metrics stream to the UI.
-   [ ] User can cancel a run.
-   [ ] Checkpoints are saved and registered.
-   [ ] Run configuration and environment are persisted.
-   [ ] User can evaluate a checkpoint on a supported dataset.
-   [ ] Metrics and evaluation configuration are persisted.

------------------------------------------------------------------------

# 17. Recommended repository structure

``` text
ml-studio/
├── apps/
│   └── desktop/
│       ├── lib/
│       │   ├── app/
│       │   ├── core/
│       │   ├── features/
│       │   │   ├── home/
│       │   │   ├── projects/
│       │   │   ├── models/
│       │   │   ├── graph/
│       │   │   ├── tensors/
│       │   │   ├── tasks/
│       │   │   └── settings/
│       │   └── main.dart
│       ├── test/
│       └── pubspec.yaml
├── packages/
│   ├── design_system/
│   ├── graph_view/
│   ├── tensor_view/
│   ├── ipc_client/
│   └── domain/
├── native/
│   ├── core/
│   ├── graph/
│   ├── tensor/
│   ├── include/
│   ├── tests/
│   └── CMakeLists.txt
├── runtime/
│   ├── worker/
│   ├── adapters/
│   │   ├── base/
│   │   ├── onnx/
│   │   ├── safetensors/
│   │   └── pytorch/
│   ├── tests/
│   └── pyproject.toml
├── proto/
│   └── mlstudio/runtime/v1/
├── schemas/
│   ├── model-ir/
│   └── project/
├── docs/
│   ├── architecture/
│   ├── decisions/
│   ├── development/
│   └── user/
├── scripts/
├── fixtures/
├── tests/
│   ├── integration/
│   └── e2e/
├── CMakeLists.txt
├── README.md
├── requirements.md
├── IMPLEMENTATION_PLAN.md
└── DECISIONS.md
```

Adjust this structure if the selected Flutter monorepo tooling or
packaging strategy makes a different layout more maintainable. Avoid
empty packages created only for symmetry.

------------------------------------------------------------------------

# 18. Implementation task breakdown

## R0.1 --- Repository and toolchain

-   Inspect installed toolchains.
-   Pin/document Flutter, Dart, CMake, C++ standard, Python range,
    protobuf, and gRPC versions.
-   Initialize Flutter desktop targets.
-   Initialize CMake project.
-   Initialize Python package.
-   Add format/lint/test scripts.
-   Add README developer setup.

## R0.2 --- Application shell

-   Add main window.
-   Add navigation and workspace layout.
-   Add theme system.
-   Add task/status area.
-   Add routing and error presentation.
-   Add widget tests.

## R0.3 --- Domain and persistence

-   Define project/artifact/task domain types.
-   Define repository interfaces.
-   Implement SQLite schema and migrations.
-   Implement project create/open/list.
-   Add persistence tests.

## R0.4 --- Worker and IPC

-   Define initial protobuf contract.
-   Generate Dart and Python bindings.
-   Implement Python worker health endpoint.
-   Implement worker process manager.
-   Implement IPC client/server.
-   Add timeout, cancellation, disconnect, and restart tests.

## R0.5 --- ONNX import

-   Implement ONNX adapter.
-   Validate input artifact.
-   Extract graph metadata.
-   Map graph into IR.
-   Add fixture-based tests.
-   Surface import warnings and support level.

## R1.1 --- Graph viewer

-   Implement graph domain presentation.
-   Implement pan/zoom/fit.
-   Implement node selection.
-   Implement node property inspector.
-   Implement search.
-   Benchmark a large synthetic graph.

## R1.2 --- SafeTensors

-   Implement metadata reader.
-   Implement bounded slice access.
-   Implement tensor list.
-   Implement tensor metadata panel.
-   Test malformed headers and out-of-range slices.

## R1.3 --- PyTorch checkpoint metadata

-   Implement safe inspection path.
-   Add explicit unsafe-format consent flow where needed.
-   Show tensor keys and metadata.
-   Explain weights-only vs complete model.
-   Test missing dependencies and malformed artifacts.

## R2 --- Tensor analysis

-   Implement chunked statistics.
-   Implement NaN/Inf detection.
-   Implement histogram.
-   Implement bounded tensor table.
-   Implement checkpoint comparison.
-   Add memory/performance benchmarks.

Only after these milestones should training, evaluation, fine-tuning,
and advanced profiling be scheduled.

------------------------------------------------------------------------

# 19. Open decisions requiring product-owner confirmation

Do not silently make high-impact product decisions. Record a proposed
default and ask for confirmation when the decision affects scope or
architecture.

  Decision                     Proposed default
  ---------------------------- -----------------------------------------------
  Product name                 ML Studio (working name)
  UI framework                 Flutter
  Native code                  C++20, only where justified
  ML runtime                   Python worker processes
  IPC                          gRPC + Protocol Buffers
  Metadata database            SQLite
  First model formats          ONNX, SafeTensors, PyTorch state dictionaries
  Execution model              Local-first
  Initial training framework   PyTorch
  Initial release focus        Read-only model inspection
  Visual model editing         Not in MVP
  Remote execution             Later release
  Plugin SDK                   Later release

------------------------------------------------------------------------

# 20. Definition of done

A feature is complete only when: - Its behavior is documented. - Its
interface and ownership are clear. - Loading, success, empty,
unsupported, and failure states are handled. - It has automated tests
appropriate to its layer. - It does not block the UI. - It respects
memory and security requirements. - It works with the supported fixture
artifacts. - It has been tested on the relevant target platform. - Known
limitations are visible to users and documented.

The MVP is successful when a user can create a project, import supported
ONNX/SafeTensors/PyTorch artifacts, explore model structure and tensor
metadata, inspect bounded values, understand unsupported features, and
continue using the application even if a worker fails.

**The coding agent should begin with R0 only. Do not implement the
entire roadmap in one generation.**
