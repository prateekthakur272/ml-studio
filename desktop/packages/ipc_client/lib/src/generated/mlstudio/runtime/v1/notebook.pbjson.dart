// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/notebook.proto.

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

@$core.Deprecated('Use kernelRequestDescriptor instead')
const KernelRequest$json = {
  '1': 'KernelRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
  ],
};

/// Descriptor for `KernelRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List kernelRequestDescriptor = $convert.base64Decode(
    'Cg1LZXJuZWxSZXF1ZXN0Eh0KCnJlcXVlc3RfaWQYASABKAlSCXJlcXVlc3RJZBISCgRwYXRoGA'
    'IgASgJUgRwYXRo');

@$core.Deprecated('Use startKernelRequestDescriptor instead')
const StartKernelRequest$json = {
  '1': 'StartKernelRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'python', '3': 3, '4': 1, '5': 9, '10': 'python'},
    {'1': 'working_dir', '3': 4, '4': 1, '5': 9, '10': 'workingDir'},
    {'1': 'env_json', '3': 5, '4': 1, '5': 9, '10': 'envJson'},
    {'1': 'sandbox_json', '3': 6, '4': 1, '5': 9, '10': 'sandboxJson'},
  ],
};

/// Descriptor for `StartKernelRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List startKernelRequestDescriptor = $convert.base64Decode(
    'ChJTdGFydEtlcm5lbFJlcXVlc3QSHQoKcmVxdWVzdF9pZBgBIAEoCVIJcmVxdWVzdElkEhIKBH'
    'BhdGgYAiABKAlSBHBhdGgSFgoGcHl0aG9uGAMgASgJUgZweXRob24SHwoLd29ya2luZ19kaXIY'
    'BCABKAlSCndvcmtpbmdEaXISGQoIZW52X2pzb24YBSABKAlSB2Vudkpzb24SIQoMc2FuZGJveF'
    '9qc29uGAYgASgJUgtzYW5kYm94SnNvbg==');

@$core.Deprecated('Use kernelInfoDescriptor instead')
const KernelInfo$json = {
  '1': 'KernelInfo',
  '2': [
    {'1': 'state', '3': 1, '4': 1, '5': 9, '10': 'state'},
    {'1': 'python', '3': 2, '4': 1, '5': 9, '10': 'python'},
    {'1': 'python_version', '3': 3, '4': 1, '5': 9, '10': 'pythonVersion'},
    {'1': 'problem', '3': 4, '4': 1, '5': 9, '10': 'problem'},
    {'1': 'sandbox', '3': 5, '4': 1, '5': 9, '10': 'sandbox'},
  ],
};

/// Descriptor for `KernelInfo`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List kernelInfoDescriptor = $convert.base64Decode(
    'CgpLZXJuZWxJbmZvEhQKBXN0YXRlGAEgASgJUgVzdGF0ZRIWCgZweXRob24YAiABKAlSBnB5dG'
    'hvbhIlCg5weXRob25fdmVyc2lvbhgDIAEoCVINcHl0aG9uVmVyc2lvbhIYCgdwcm9ibGVtGAQg'
    'ASgJUgdwcm9ibGVtEhgKB3NhbmRib3gYBSABKAlSB3NhbmRib3g=');

@$core.Deprecated('Use executeRequestDescriptor instead')
const ExecuteRequest$json = {
  '1': 'ExecuteRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'code', '3': 3, '4': 1, '5': 9, '10': 'code'},
  ],
};

/// Descriptor for `ExecuteRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List executeRequestDescriptor = $convert.base64Decode(
    'Cg5FeGVjdXRlUmVxdWVzdBIdCgpyZXF1ZXN0X2lkGAEgASgJUglyZXF1ZXN0SWQSEgoEcGF0aB'
    'gCIAEoCVIEcGF0aBISCgRjb2RlGAMgASgJUgRjb2Rl');

@$core.Deprecated('Use executeEventDescriptor instead')
const ExecuteEvent$json = {
  '1': 'ExecuteEvent',
  '2': [
    {'1': 'event_json', '3': 1, '4': 1, '5': 9, '10': 'eventJson'},
  ],
};

/// Descriptor for `ExecuteEvent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List executeEventDescriptor = $convert.base64Decode(
    'CgxFeGVjdXRlRXZlbnQSHQoKZXZlbnRfanNvbhgBIAEoCVIJZXZlbnRKc29u');
