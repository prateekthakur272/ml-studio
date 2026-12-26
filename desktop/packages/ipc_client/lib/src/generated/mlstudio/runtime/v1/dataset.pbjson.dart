// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/dataset.proto.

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

@$core.Deprecated('Use describeDatasetRequestDescriptor instead')
const DescribeDatasetRequest$json = {
  '1': 'DescribeDatasetRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'options_json', '3': 3, '4': 1, '5': 9, '10': 'optionsJson'},
    {'1': 'refresh', '3': 4, '4': 1, '5': 8, '10': 'refresh'},
  ],
};

/// Descriptor for `DescribeDatasetRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List describeDatasetRequestDescriptor = $convert.base64Decode(
    'ChZEZXNjcmliZURhdGFzZXRSZXF1ZXN0Eh0KCnJlcXVlc3RfaWQYASABKAlSCXJlcXVlc3RJZB'
    'ISCgRwYXRoGAIgASgJUgRwYXRoEiEKDG9wdGlvbnNfanNvbhgDIAEoCVILb3B0aW9uc0pzb24S'
    'GAoHcmVmcmVzaBgEIAEoCFIHcmVmcmVzaA==');

@$core.Deprecated('Use describeDatasetResponseDescriptor instead')
const DescribeDatasetResponse$json = {
  '1': 'DescribeDatasetResponse',
  '2': [
    {'1': 'description_json', '3': 1, '4': 1, '5': 9, '10': 'descriptionJson'},
  ],
};

/// Descriptor for `DescribeDatasetResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List describeDatasetResponseDescriptor =
    $convert.base64Decode(
        'ChdEZXNjcmliZURhdGFzZXRSZXNwb25zZRIpChBkZXNjcmlwdGlvbl9qc29uGAEgASgJUg9kZX'
        'NjcmlwdGlvbkpzb24=');

@$core.Deprecated('Use listSamplesRequestDescriptor instead')
const ListSamplesRequest$json = {
  '1': 'ListSamplesRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'options_json', '3': 3, '4': 1, '5': 9, '10': 'optionsJson'},
    {'1': 'split', '3': 4, '4': 1, '5': 9, '10': 'split'},
    {
      '1': 'class_index',
      '3': 5,
      '4': 1,
      '5': 5,
      '9': 0,
      '10': 'classIndex',
      '17': true
    },
    {'1': 'problems_only', '3': 6, '4': 1, '5': 8, '10': 'problemsOnly'},
    {'1': 'offset', '3': 7, '4': 1, '5': 13, '10': 'offset'},
    {'1': 'limit', '3': 8, '4': 1, '5': 13, '10': 'limit'},
  ],
  '8': [
    {'1': '_class_index'},
  ],
};

/// Descriptor for `ListSamplesRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listSamplesRequestDescriptor = $convert.base64Decode(
    'ChJMaXN0U2FtcGxlc1JlcXVlc3QSHQoKcmVxdWVzdF9pZBgBIAEoCVIJcmVxdWVzdElkEhIKBH'
    'BhdGgYAiABKAlSBHBhdGgSIQoMb3B0aW9uc19qc29uGAMgASgJUgtvcHRpb25zSnNvbhIUCgVz'
    'cGxpdBgEIAEoCVIFc3BsaXQSJAoLY2xhc3NfaW5kZXgYBSABKAVIAFIKY2xhc3NJbmRleIgBAR'
    'IjCg1wcm9ibGVtc19vbmx5GAYgASgIUgxwcm9ibGVtc09ubHkSFgoGb2Zmc2V0GAcgASgNUgZv'
    'ZmZzZXQSFAoFbGltaXQYCCABKA1SBWxpbWl0Qg4KDF9jbGFzc19pbmRleA==');

@$core.Deprecated('Use listSamplesResponseDescriptor instead')
const ListSamplesResponse$json = {
  '1': 'ListSamplesResponse',
  '2': [
    {'1': 'page_json', '3': 1, '4': 1, '5': 9, '10': 'pageJson'},
  ],
};

/// Descriptor for `ListSamplesResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listSamplesResponseDescriptor =
    $convert.base64Decode(
        'ChNMaXN0U2FtcGxlc1Jlc3BvbnNlEhsKCXBhZ2VfanNvbhgBIAEoCVIIcGFnZUpzb24=');

@$core.Deprecated('Use readSampleRequestDescriptor instead')
const ReadSampleRequest$json = {
  '1': 'ReadSampleRequest',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'options_json', '3': 3, '4': 1, '5': 9, '10': 'optionsJson'},
    {'1': 'sample_id', '3': 4, '4': 1, '5': 13, '10': 'sampleId'},
    {'1': 'max_side', '3': 5, '4': 1, '5': 13, '10': 'maxSide'},
  ],
};

/// Descriptor for `ReadSampleRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List readSampleRequestDescriptor = $convert.base64Decode(
    'ChFSZWFkU2FtcGxlUmVxdWVzdBIdCgpyZXF1ZXN0X2lkGAEgASgJUglyZXF1ZXN0SWQSEgoEcG'
    'F0aBgCIAEoCVIEcGF0aBIhCgxvcHRpb25zX2pzb24YAyABKAlSC29wdGlvbnNKc29uEhsKCXNh'
    'bXBsZV9pZBgEIAEoDVIIc2FtcGxlSWQSGQoIbWF4X3NpZGUYBSABKA1SB21heFNpZGU=');

@$core.Deprecated('Use readSampleResponseDescriptor instead')
const ReadSampleResponse$json = {
  '1': 'ReadSampleResponse',
  '2': [
    {'1': 'image', '3': 1, '4': 1, '5': 12, '10': 'image'},
    {'1': 'sample_json', '3': 2, '4': 1, '5': 9, '10': 'sampleJson'},
  ],
};

/// Descriptor for `ReadSampleResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List readSampleResponseDescriptor = $convert.base64Decode(
    'ChJSZWFkU2FtcGxlUmVzcG9uc2USFAoFaW1hZ2UYASABKAxSBWltYWdlEh8KC3NhbXBsZV9qc2'
    '9uGAIgASgJUgpzYW1wbGVKc29u');
