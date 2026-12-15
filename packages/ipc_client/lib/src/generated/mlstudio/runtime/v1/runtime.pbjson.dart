// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/runtime.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports
// ignore_for_file: unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use healthRequestDescriptor instead')
const HealthRequest$json = {
  '1': 'HealthRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
  ],
};

/// Descriptor for `HealthRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List healthRequestDescriptor = $convert.base64Decode(
    'Cg1IZWFsdGhSZXF1ZXN0Eh0KCnJlcXVlc3RfaWQYASABKAlSCXJlcXVlc3RJZA==');

@$core.Deprecated('Use healthResponseDescriptor instead')
const HealthResponse$json = {
  '1': 'HealthResponse',
  '2': [
    {'1': 'worker_version', '3': 1, '4': 1, '5': 9, '10': 'workerVersion'},
    {'1': 'ready', '3': 2, '4': 1, '5': 8, '10': 'ready'},
    {'1': 'protocol_version', '3': 3, '4': 1, '5': 13, '10': 'protocolVersion'},
    {'1': 'python_version', '3': 4, '4': 1, '5': 9, '10': 'pythonVersion'},
    {
      '1': 'python_executable',
      '3': 5,
      '4': 1,
      '5': 9,
      '10': 'pythonExecutable'
    },
  ],
};

/// Descriptor for `HealthResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List healthResponseDescriptor = $convert.base64Decode(
    'Cg5IZWFsdGhSZXNwb25zZRIlCg53b3JrZXJfdmVyc2lvbhgBIAEoCVINd29ya2VyVmVyc2lvbh'
    'IUCgVyZWFkeRgCIAEoCFIFcmVhZHkSKQoQcHJvdG9jb2xfdmVyc2lvbhgDIAEoDVIPcHJvdG9j'
    'b2xWZXJzaW9uEiUKDnB5dGhvbl92ZXJzaW9uGAQgASgJUg1weXRob25WZXJzaW9uEisKEXB5dG'
    'hvbl9leGVjdXRhYmxlGAUgASgJUhBweXRob25FeGVjdXRhYmxl');

@$core.Deprecated('Use capabilitiesRequestDescriptor instead')
const CapabilitiesRequest$json = {
  '1': 'CapabilitiesRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
  ],
};

/// Descriptor for `CapabilitiesRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List capabilitiesRequestDescriptor = $convert.base64Decode(
    'ChNDYXBhYmlsaXRpZXNSZXF1ZXN0Eh0KCnJlcXVlc3RfaWQYASABKAlSCXJlcXVlc3RJZA==');

@$core.Deprecated('Use capabilitiesResponseDescriptor instead')
const CapabilitiesResponse$json = {
  '1': 'CapabilitiesResponse',
  '2': [
    {
      '1': 'supported_formats',
      '3': 1,
      '4': 3,
      '5': 9,
      '10': 'supportedFormats'
    },
    {
      '1': 'supported_operations',
      '3': 2,
      '4': 3,
      '5': 9,
      '10': 'supportedOperations'
    },
    {'1': 'frameworks', '3': 3, '4': 3, '5': 9, '10': 'frameworks'},
  ],
};

/// Descriptor for `CapabilitiesResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List capabilitiesResponseDescriptor = $convert.base64Decode(
    'ChRDYXBhYmlsaXRpZXNSZXNwb25zZRIrChFzdXBwb3J0ZWRfZm9ybWF0cxgBIAMoCVIQc3VwcG'
    '9ydGVkRm9ybWF0cxIxChRzdXBwb3J0ZWRfb3BlcmF0aW9ucxgCIAMoCVITc3VwcG9ydGVkT3Bl'
    'cmF0aW9ucxIeCgpmcmFtZXdvcmtzGAMgAygJUgpmcmFtZXdvcmtz');

@$core.Deprecated('Use inspectArtifactRequestDescriptor instead')
const InspectArtifactRequest$json = {
  '1': 'InspectArtifactRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
  ],
};

/// Descriptor for `InspectArtifactRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List inspectArtifactRequestDescriptor =
    $convert.base64Decode(
        'ChZJbnNwZWN0QXJ0aWZhY3RSZXF1ZXN0Eh0KCnJlcXVlc3RfaWQYASABKAlSCXJlcXVlc3RJZB'
        'ISCgRwYXRoGAIgASgJUgRwYXRo');

@$core.Deprecated('Use inspectArtifactResponseDescriptor instead')
const InspectArtifactResponse$json = {
  '1': 'InspectArtifactResponse',
  '2': [
    {'1': 'format', '3': 1, '4': 1, '5': 9, '10': 'format'},
    {'1': 'artifact_kind', '3': 2, '4': 1, '5': 9, '10': 'artifactKind'},
    {'1': 'model_name', '3': 3, '4': 1, '5': 9, '10': 'modelName'},
    {'1': 'framework', '3': 4, '4': 1, '5': 9, '10': 'framework'},
    {
      '1': 'framework_version',
      '3': 5,
      '4': 1,
      '5': 9,
      '10': 'frameworkVersion'
    },
    {'1': 'support_level', '3': 6, '4': 1, '5': 9, '10': 'supportLevel'},
    {'1': 'warnings', '3': 7, '4': 3, '5': 9, '10': 'warnings'},
    {'1': 'size_bytes', '3': 8, '4': 1, '5': 4, '10': 'sizeBytes'},
    {'1': 'node_count', '3': 9, '4': 1, '5': 4, '10': 'nodeCount'},
  ],
};

/// Descriptor for `InspectArtifactResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List inspectArtifactResponseDescriptor = $convert.base64Decode(
    'ChdJbnNwZWN0QXJ0aWZhY3RSZXNwb25zZRIWCgZmb3JtYXQYASABKAlSBmZvcm1hdBIjCg1hcn'
    'RpZmFjdF9raW5kGAIgASgJUgxhcnRpZmFjdEtpbmQSHQoKbW9kZWxfbmFtZRgDIAEoCVIJbW9k'
    'ZWxOYW1lEhwKCWZyYW1ld29yaxgEIAEoCVIJZnJhbWV3b3JrEisKEWZyYW1ld29ya192ZXJzaW'
    '9uGAUgASgJUhBmcmFtZXdvcmtWZXJzaW9uEiMKDXN1cHBvcnRfbGV2ZWwYBiABKAlSDHN1cHBv'
    'cnRMZXZlbBIaCgh3YXJuaW5ncxgHIAMoCVIId2FybmluZ3MSHQoKc2l6ZV9ieXRlcxgIIAEoBF'
    'IJc2l6ZUJ5dGVzEh0KCm5vZGVfY291bnQYCSABKARSCW5vZGVDb3VudA==');

@$core.Deprecated('Use getGraphRequestDescriptor instead')
const GetGraphRequest$json = {
  '1': 'GetGraphRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
  ],
};

/// Descriptor for `GetGraphRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getGraphRequestDescriptor = $convert.base64Decode(
    'Cg9HZXRHcmFwaFJlcXVlc3QSHQoKcmVxdWVzdF9pZBgBIAEoCVIJcmVxdWVzdElkEhIKBHBhdG'
    'gYAiABKAlSBHBhdGg=');

@$core.Deprecated('Use graphChunkDescriptor instead')
const GraphChunk$json = {
  '1': 'GraphChunk',
  '2': [
    {'1': 'data', '3': 1, '4': 1, '5': 12, '10': 'data'},
  ],
};

/// Descriptor for `GraphChunk`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List graphChunkDescriptor =
    $convert.base64Decode('CgpHcmFwaENodW5rEhIKBGRhdGEYASABKAxSBGRhdGE=');

@$core.Deprecated('Use startTaskRequestDescriptor instead')
const StartTaskRequest$json = {
  '1': 'StartTaskRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'task_id', '3': 2, '4': 1, '5': 9, '10': 'taskId'},
    {'1': 'task_type', '3': 3, '4': 1, '5': 9, '10': 'taskType'},
    {
      '1': 'configuration_json',
      '3': 4,
      '4': 1,
      '5': 12,
      '10': 'configurationJson'
    },
  ],
};

/// Descriptor for `StartTaskRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List startTaskRequestDescriptor = $convert.base64Decode(
    'ChBTdGFydFRhc2tSZXF1ZXN0Eh0KCnJlcXVlc3RfaWQYASABKAlSCXJlcXVlc3RJZBIXCgd0YX'
    'NrX2lkGAIgASgJUgZ0YXNrSWQSGwoJdGFza190eXBlGAMgASgJUgh0YXNrVHlwZRItChJjb25m'
    'aWd1cmF0aW9uX2pzb24YBCABKAxSEWNvbmZpZ3VyYXRpb25Kc29u');

@$core.Deprecated('Use startTaskResponseDescriptor instead')
const StartTaskResponse$json = {
  '1': 'StartTaskResponse',
  '2': [
    {'1': 'task_id', '3': 1, '4': 1, '5': 9, '10': 'taskId'},
    {'1': 'status', '3': 2, '4': 1, '5': 9, '10': 'status'},
  ],
};

/// Descriptor for `StartTaskResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List startTaskResponseDescriptor = $convert.base64Decode(
    'ChFTdGFydFRhc2tSZXNwb25zZRIXCgd0YXNrX2lkGAEgASgJUgZ0YXNrSWQSFgoGc3RhdHVzGA'
    'IgASgJUgZzdGF0dXM=');

@$core.Deprecated('Use cancelTaskRequestDescriptor instead')
const CancelTaskRequest$json = {
  '1': 'CancelTaskRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'task_id', '3': 2, '4': 1, '5': 9, '10': 'taskId'},
  ],
};

/// Descriptor for `CancelTaskRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List cancelTaskRequestDescriptor = $convert.base64Decode(
    'ChFDYW5jZWxUYXNrUmVxdWVzdBIdCgpyZXF1ZXN0X2lkGAEgASgJUglyZXF1ZXN0SWQSFwoHdG'
    'Fza19pZBgCIAEoCVIGdGFza0lk');

@$core.Deprecated('Use cancelTaskResponseDescriptor instead')
const CancelTaskResponse$json = {
  '1': 'CancelTaskResponse',
  '2': [
    {'1': 'accepted', '3': 1, '4': 1, '5': 8, '10': 'accepted'},
  ],
};

/// Descriptor for `CancelTaskResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List cancelTaskResponseDescriptor =
    $convert.base64Decode(
        'ChJDYW5jZWxUYXNrUmVzcG9uc2USGgoIYWNjZXB0ZWQYASABKAhSCGFjY2VwdGVk');

@$core.Deprecated('Use streamTaskEventsRequestDescriptor instead')
const StreamTaskEventsRequest$json = {
  '1': 'StreamTaskEventsRequest',
  '2': [
    {'1': 'task_id', '3': 1, '4': 1, '5': 9, '10': 'taskId'},
  ],
};

/// Descriptor for `StreamTaskEventsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List streamTaskEventsRequestDescriptor =
    $convert.base64Decode(
        'ChdTdHJlYW1UYXNrRXZlbnRzUmVxdWVzdBIXCgd0YXNrX2lkGAEgASgJUgZ0YXNrSWQ=');

@$core.Deprecated('Use taskEventDescriptor instead')
const TaskEvent$json = {
  '1': 'TaskEvent',
  '2': [
    {'1': 'task_id', '3': 1, '4': 1, '5': 9, '10': 'taskId'},
    {'1': 'event_type', '3': 2, '4': 1, '5': 9, '10': 'eventType'},
    {'1': 'timestamp_unix_ms', '3': 3, '4': 1, '5': 3, '10': 'timestampUnixMs'},
    {'1': 'payload_json', '3': 4, '4': 1, '5': 12, '10': 'payloadJson'},
  ],
};

/// Descriptor for `TaskEvent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List taskEventDescriptor = $convert.base64Decode(
    'CglUYXNrRXZlbnQSFwoHdGFza19pZBgBIAEoCVIGdGFza0lkEh0KCmV2ZW50X3R5cGUYAiABKA'
    'lSCWV2ZW50VHlwZRIqChF0aW1lc3RhbXBfdW5peF9tcxgDIAEoA1IPdGltZXN0YW1wVW5peE1z'
    'EiEKDHBheWxvYWRfanNvbhgEIAEoDFILcGF5bG9hZEpzb24=');
