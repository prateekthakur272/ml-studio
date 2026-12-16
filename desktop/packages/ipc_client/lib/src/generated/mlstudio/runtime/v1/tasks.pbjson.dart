// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/tasks.proto.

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
