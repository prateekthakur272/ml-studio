// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/inference.proto.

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

@$core.Deprecated('Use generateRequestDescriptor instead')
const GenerateRequest$json = {
  '1': 'GenerateRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'request_json', '3': 3, '4': 1, '5': 9, '10': 'requestJson'},
  ],
};

/// Descriptor for `GenerateRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List generateRequestDescriptor = $convert.base64Decode(
    'Cg9HZW5lcmF0ZVJlcXVlc3QSHQoKcmVxdWVzdF9pZBgBIAEoCVIJcmVxdWVzdElkEhIKBHBhdG'
    'gYAiABKAlSBHBhdGgSIQoMcmVxdWVzdF9qc29uGAMgASgJUgtyZXF1ZXN0SnNvbg==');

@$core.Deprecated('Use generateEventDescriptor instead')
const GenerateEvent$json = {
  '1': 'GenerateEvent',
  '2': [
    {'1': 'event_json', '3': 1, '4': 1, '5': 9, '10': 'eventJson'},
  ],
};

/// Descriptor for `GenerateEvent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List generateEventDescriptor = $convert.base64Decode(
    'Cg1HZW5lcmF0ZUV2ZW50Eh0KCmV2ZW50X2pzb24YASABKAlSCWV2ZW50SnNvbg==');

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
