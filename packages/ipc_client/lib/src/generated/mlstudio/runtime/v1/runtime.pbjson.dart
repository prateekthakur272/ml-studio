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

@$core.Deprecated('Use readTensorSliceRequestDescriptor instead')
const ReadTensorSliceRequest$json = {
  '1': 'ReadTensorSliceRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'tensor_name', '3': 3, '4': 1, '5': 9, '10': 'tensorName'},
    {'1': 'starts', '3': 4, '4': 3, '5': 3, '10': 'starts'},
    {'1': 'lengths', '3': 5, '4': 3, '5': 3, '10': 'lengths'},
  ],
};

/// Descriptor for `ReadTensorSliceRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List readTensorSliceRequestDescriptor = $convert.base64Decode(
    'ChZSZWFkVGVuc29yU2xpY2VSZXF1ZXN0Eh0KCnJlcXVlc3RfaWQYASABKAlSCXJlcXVlc3RJZB'
    'ISCgRwYXRoGAIgASgJUgRwYXRoEh8KC3RlbnNvcl9uYW1lGAMgASgJUgp0ZW5zb3JOYW1lEhYK'
    'BnN0YXJ0cxgEIAMoA1IGc3RhcnRzEhgKB2xlbmd0aHMYBSADKANSB2xlbmd0aHM=');

@$core.Deprecated('Use readTensorSliceResponseDescriptor instead')
const ReadTensorSliceResponse$json = {
  '1': 'ReadTensorSliceResponse',
  '2': [
    {'1': 'dtype', '3': 1, '4': 1, '5': 9, '10': 'dtype'},
    {'1': 'shape', '3': 2, '4': 3, '5': 3, '10': 'shape'},
    {'1': 'values_json', '3': 3, '4': 1, '5': 9, '10': 'valuesJson'},
    {'1': 'exact', '3': 4, '4': 1, '5': 8, '10': 'exact'},
    {'1': 'note', '3': 5, '4': 1, '5': 9, '10': 'note'},
  ],
};

/// Descriptor for `ReadTensorSliceResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List readTensorSliceResponseDescriptor = $convert.base64Decode(
    'ChdSZWFkVGVuc29yU2xpY2VSZXNwb25zZRIUCgVkdHlwZRgBIAEoCVIFZHR5cGUSFAoFc2hhcG'
    'UYAiADKANSBXNoYXBlEh8KC3ZhbHVlc19qc29uGAMgASgJUgp2YWx1ZXNKc29uEhQKBWV4YWN0'
    'GAQgASgIUgVleGFjdBISCgRub3RlGAUgASgJUgRub3Rl');

@$core.Deprecated('Use getTensorStatsRequestDescriptor instead')
const GetTensorStatsRequest$json = {
  '1': 'GetTensorStatsRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'tensor_name', '3': 3, '4': 1, '5': 9, '10': 'tensorName'},
  ],
};

/// Descriptor for `GetTensorStatsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getTensorStatsRequestDescriptor = $convert.base64Decode(
    'ChVHZXRUZW5zb3JTdGF0c1JlcXVlc3QSHQoKcmVxdWVzdF9pZBgBIAEoCVIJcmVxdWVzdElkEh'
    'IKBHBhdGgYAiABKAlSBHBhdGgSHwoLdGVuc29yX25hbWUYAyABKAlSCnRlbnNvck5hbWU=');

@$core.Deprecated('Use getTensorStatsResponseDescriptor instead')
const GetTensorStatsResponse$json = {
  '1': 'GetTensorStatsResponse',
  '2': [
    {'1': 'stats_json', '3': 1, '4': 1, '5': 9, '10': 'statsJson'},
  ],
};

/// Descriptor for `GetTensorStatsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getTensorStatsResponseDescriptor =
    $convert.base64Decode(
        'ChZHZXRUZW5zb3JTdGF0c1Jlc3BvbnNlEh0KCnN0YXRzX2pzb24YASABKAlSCXN0YXRzSnNvbg'
        '==');

@$core.Deprecated('Use describeModelRequestDescriptor instead')
const DescribeModelRequest$json = {
  '1': 'DescribeModelRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
  ],
};

/// Descriptor for `DescribeModelRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List describeModelRequestDescriptor = $convert.base64Decode(
    'ChREZXNjcmliZU1vZGVsUmVxdWVzdBIdCgpyZXF1ZXN0X2lkGAEgASgJUglyZXF1ZXN0SWQSEg'
    'oEcGF0aBgCIAEoCVIEcGF0aA==');

@$core.Deprecated('Use describeModelResponseDescriptor instead')
const DescribeModelResponse$json = {
  '1': 'DescribeModelResponse',
  '2': [
    {'1': 'signature_json', '3': 1, '4': 1, '5': 9, '10': 'signatureJson'},
  ],
};

/// Descriptor for `DescribeModelResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List describeModelResponseDescriptor = $convert.base64Decode(
    'ChVEZXNjcmliZU1vZGVsUmVzcG9uc2USJQoOc2lnbmF0dXJlX2pzb24YASABKAlSDXNpZ25hdH'
    'VyZUpzb24=');

@$core.Deprecated('Use runInferenceRequestDescriptor instead')
const RunInferenceRequest$json = {
  '1': 'RunInferenceRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'mode', '3': 3, '4': 1, '5': 9, '10': 'mode'},
    {'1': 'options_json', '3': 4, '4': 1, '5': 9, '10': 'optionsJson'},
    {'1': 'image', '3': 5, '4': 1, '5': 12, '10': 'image'},
    {'1': 'provider', '3': 6, '4': 1, '5': 9, '10': 'provider'},
  ],
};

/// Descriptor for `RunInferenceRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List runInferenceRequestDescriptor = $convert.base64Decode(
    'ChNSdW5JbmZlcmVuY2VSZXF1ZXN0Eh0KCnJlcXVlc3RfaWQYASABKAlSCXJlcXVlc3RJZBISCg'
    'RwYXRoGAIgASgJUgRwYXRoEhIKBG1vZGUYAyABKAlSBG1vZGUSIQoMb3B0aW9uc19qc29uGAQg'
    'ASgJUgtvcHRpb25zSnNvbhIUCgVpbWFnZRgFIAEoDFIFaW1hZ2USGgoIcHJvdmlkZXIYBiABKA'
    'lSCHByb3ZpZGVy');

@$core.Deprecated('Use runInferenceResponseDescriptor instead')
const RunInferenceResponse$json = {
  '1': 'RunInferenceResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `RunInferenceResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List runInferenceResponseDescriptor = $convert.base64Decode(
    'ChRSdW5JbmZlcmVuY2VSZXNwb25zZRIfCgtyZXN1bHRfanNvbhgBIAEoCVIKcmVzdWx0SnNvbg'
    '==');

@$core.Deprecated('Use listCamerasRequestDescriptor instead')
const ListCamerasRequest$json = {
  '1': 'ListCamerasRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
  ],
};

/// Descriptor for `ListCamerasRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listCamerasRequestDescriptor =
    $convert.base64Decode(
        'ChJMaXN0Q2FtZXJhc1JlcXVlc3QSHQoKcmVxdWVzdF9pZBgBIAEoCVIJcmVxdWVzdElk');

@$core.Deprecated('Use cameraInfoDescriptor instead')
const CameraInfo$json = {
  '1': 'CameraInfo',
  '2': [
    {'1': 'index', '3': 1, '4': 1, '5': 5, '10': 'index'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
  ],
};

/// Descriptor for `CameraInfo`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List cameraInfoDescriptor = $convert.base64Decode(
    'CgpDYW1lcmFJbmZvEhQKBWluZGV4GAEgASgFUgVpbmRleBISCgRuYW1lGAIgASgJUgRuYW1l');

@$core.Deprecated('Use listCamerasResponseDescriptor instead')
const ListCamerasResponse$json = {
  '1': 'ListCamerasResponse',
  '2': [
    {
      '1': 'cameras',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.mlstudio.runtime.v1.CameraInfo',
      '10': 'cameras'
    },
    {'1': 'problem', '3': 2, '4': 1, '5': 9, '10': 'problem'},
  ],
};

/// Descriptor for `ListCamerasResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listCamerasResponseDescriptor = $convert.base64Decode(
    'ChNMaXN0Q2FtZXJhc1Jlc3BvbnNlEjkKB2NhbWVyYXMYASADKAsyHy5tbHN0dWRpby5ydW50aW'
    '1lLnYxLkNhbWVyYUluZm9SB2NhbWVyYXMSGAoHcHJvYmxlbRgCIAEoCVIHcHJvYmxlbQ==');

@$core.Deprecated('Use streamCameraRequestDescriptor instead')
const StreamCameraRequest$json = {
  '1': 'StreamCameraRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'camera_index', '3': 3, '4': 1, '5': 5, '10': 'cameraIndex'},
    {'1': 'options_json', '3': 4, '4': 1, '5': 9, '10': 'optionsJson'},
    {'1': 'provider', '3': 5, '4': 1, '5': 9, '10': 'provider'},
    {'1': 'max_fps', '3': 6, '4': 1, '5': 1, '10': 'maxFps'},
  ],
};

/// Descriptor for `StreamCameraRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List streamCameraRequestDescriptor = $convert.base64Decode(
    'ChNTdHJlYW1DYW1lcmFSZXF1ZXN0Eh0KCnJlcXVlc3RfaWQYASABKAlSCXJlcXVlc3RJZBISCg'
    'RwYXRoGAIgASgJUgRwYXRoEiEKDGNhbWVyYV9pbmRleBgDIAEoBVILY2FtZXJhSW5kZXgSIQoM'
    'b3B0aW9uc19qc29uGAQgASgJUgtvcHRpb25zSnNvbhIaCghwcm92aWRlchgFIAEoCVIIcHJvdm'
    'lkZXISFwoHbWF4X2ZwcxgGIAEoAVIGbWF4RnBz');

@$core.Deprecated('Use cameraFrameDescriptor instead')
const CameraFrame$json = {
  '1': 'CameraFrame',
  '2': [
    {'1': 'jpeg', '3': 1, '4': 1, '5': 12, '10': 'jpeg'},
    {'1': 'result_json', '3': 2, '4': 1, '5': 9, '10': 'resultJson'},
    {'1': 'timestamp_unix_ms', '3': 3, '4': 1, '5': 3, '10': 'timestampUnixMs'},
    {'1': 'error', '3': 4, '4': 1, '5': 9, '10': 'error'},
  ],
};

/// Descriptor for `CameraFrame`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List cameraFrameDescriptor = $convert.base64Decode(
    'CgtDYW1lcmFGcmFtZRISCgRqcGVnGAEgASgMUgRqcGVnEh8KC3Jlc3VsdF9qc29uGAIgASgJUg'
    'pyZXN1bHRKc29uEioKEXRpbWVzdGFtcF91bml4X21zGAMgASgDUg90aW1lc3RhbXBVbml4TXMS'
    'FAoFZXJyb3IYBCABKAlSBWVycm9y');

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
