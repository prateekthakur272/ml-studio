# IPC interfaces

**Status: proposed.** gRPC and Protocol Buffers, as now. Interfaces play the
role of AIDL files. The binder exposes all of them on one local address.

Related: [system](system.md) · [binder](binder.md) · [services](services.md)

## Packages

All under `contracts/proto/mlstudio/`; each component generates its own
bindings.

| File | Package | Services |
|------|---------|----------|
| `binder/v1/service_manager.proto` | `mlstudio.binder.v1` | `ServiceManager` (binder), `ServiceControl` (every service) |
| `runtime/v1/inspector.proto` | `mlstudio.runtime.v1` | `InspectorService` |
| `runtime/v1/inference.proto` | `mlstudio.runtime.v1` | `InferenceService` |
| `runtime/v1/camera.proto` | `mlstudio.runtime.v1` | `CameraService` |
| `runtime/v1/tasks.proto` | `mlstudio.runtime.v1` | `TaskService` |

## Where today's 13 methods go

Source: `proto/mlstudio/runtime/v1/runtime.proto`, service `RuntimeService`.

| Today | Becomes | Note |
|-------|---------|------|
| `GetHealth` | `ServiceManager.GetHealth` | binder version; Python version and path from the probe |
| `GetCapabilities` | `ServiceManager.GetCapabilities` | same fields, plus format descriptions ([components.md](components.md)) |
| `InspectArtifact` | `InspectorService` | unchanged |
| `GetGraph` (stream) | `InspectorService` | unchanged |
| `ReadTensorSlice` | `InspectorService` | unchanged |
| `GetTensorStats` | `InspectorService` | unchanged |
| `DescribeModel` | `InferenceService` | unchanged; `path` is the instance key |
| `RunInference` | `InferenceService` | unchanged |
| `StreamCamera` (stream) | `InferenceService` | unchanged for the caller |
| `ListCameras` | `CameraService` | unchanged |
| `StartTask` | `TaskService` | unchanged |
| `CancelTask` | `TaskService` | unchanged |
| `StreamTaskEvents` (stream) | `TaskService` | unchanged |

Message definitions and field numbers are kept, so only service names change.
Two comments in the current file are out of date and are corrected during the
split: `DescribeModelRequest.path` says "ONNX model" (TFLite works too), and
`artifact_kind` omits `weights_only`.

Every `InferenceService` request must keep `path` as field 2, because the binder
reads it to choose the process.

## New methods

```proto
service ServiceManager {
  rpc GetHealth(HealthRequest) returns (HealthResponse);
  rpc GetCapabilities(CapabilitiesRequest) returns (CapabilitiesResponse);
  rpc ListServices(ListServicesRequest) returns (ListServicesResponse);
  rpc WatchServices(WatchServicesRequest) returns (stream ServiceEvent);
  rpc Restart(ServiceRef) returns (RestartResponse);   // also clears `failed`
  rpc Stop(ServiceRef) returns (StopResponse);
}

service ServiceControl {
  rpc Describe(DescribeRequest) returns (DescribeResponse);
  rpc Health(ControlHealthRequest) returns (ControlHealthResponse);
  rpc Shutdown(ShutdownRequest) returns (ShutdownResponse);
}

message ServiceRef  { string service = 1; string instance_key = 2; }
message ServiceInfo {
  string service = 1;
  string instance_key = 2;
  string state = 3;        // declared, starting, ready, busy, stopping, crashed, failed
  int64 process_id = 4;
  uint32 start_count = 5;
  uint32 active_calls = 6;
  uint64 resident_bytes = 7;
  string last_error = 8;
}

// Added to CameraService; called by inference services only.
rpc Capture(CaptureRequest) returns (stream RawFrame);

message CaptureRequest {
  string request_id = 1;
  int32 camera_index = 2;
  double max_fps = 3;
  uint32 max_side = 4;
}
message RawFrame {
  bytes bgr = 1;           // height * width * 3
  uint32 width = 2;
  uint32 height = 3;
  int64 timestamp_unix_ms = 4;
  string error = 5;        // set instead of pixels
}
```

`ServiceControl` is spoken by the binder to services only; it is not exposed to
the app, which uses `ServiceManager`.

## Conventions

| Topic | Rule |
|-------|------|
| Auth | header `x-mlstudio-token` |
| Errors | gRPC status and trailer `x-mlstudio-error-code` |
| Request id | header `x-mlstudio-request-id`, created by the SDK, logged by every hop |
| Deadlines and cancel | set by the caller, forwarded end to end |
| Message limit | 32 MiB |
| Large results | streamed in chunks (`GraphChunk`), never one huge message |
| JSON payloads | contracts in [playground.md](playground.md) and [formats.md](formats.md), unchanged |

## Versioning

The ready line and `GetHealth` report `protocol_version` 2 (today 1). Within
`v1` packages changes are additive: new fields and methods, never renumbering or
reusing. A breaking change means a `v2` package. The binder compares each
service's `Describe` versions with its own and refuses a mismatch.

## SDK

The UI's `ipc_client` keeps the public methods of `RuntimeClient`
(`inspectArtifact`, `getGraph`, `readTensorSlice`, `runInference`,
`streamCamera`, ...), so screens do not change. Internally it holds one channel
to the binder and one stub per interface. `WorkerManager` launches the binder
instead of Python, and gains `watchServices`, `restartService` and
`stopService`.
