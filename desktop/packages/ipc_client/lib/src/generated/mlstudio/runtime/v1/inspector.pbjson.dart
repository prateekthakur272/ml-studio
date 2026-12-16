// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/inspector.proto.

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
