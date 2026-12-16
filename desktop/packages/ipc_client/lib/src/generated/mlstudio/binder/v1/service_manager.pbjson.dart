// This is a generated file - do not edit.
//
// Generated from mlstudio/binder/v1/service_manager.proto.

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
    {
      '1': 'formats',
      '3': 4,
      '4': 3,
      '5': 11,
      '6': '.mlstudio.binder.v1.FormatInfo',
      '10': 'formats'
    },
  ],
};

/// Descriptor for `CapabilitiesResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List capabilitiesResponseDescriptor = $convert.base64Decode(
    'ChRDYXBhYmlsaXRpZXNSZXNwb25zZRIrChFzdXBwb3J0ZWRfZm9ybWF0cxgBIAMoCVIQc3VwcG'
    '9ydGVkRm9ybWF0cxIxChRzdXBwb3J0ZWRfb3BlcmF0aW9ucxgCIAMoCVITc3VwcG9ydGVkT3Bl'
    'cmF0aW9ucxIeCgpmcmFtZXdvcmtzGAMgAygJUgpmcmFtZXdvcmtzEjgKB2Zvcm1hdHMYBCADKA'
    'syHi5tbHN0dWRpby5iaW5kZXIudjEuRm9ybWF0SW5mb1IHZm9ybWF0cw==');

@$core.Deprecated('Use formatInfoDescriptor instead')
const FormatInfo$json = {
  '1': 'FormatInfo',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'display_name', '3': 2, '4': 1, '5': 9, '10': 'displayName'},
    {'1': 'extensions', '3': 3, '4': 3, '5': 9, '10': 'extensions'},
    {'1': 'artifact_kind', '3': 4, '4': 1, '5': 9, '10': 'artifactKind'},
    {'1': 'can_run', '3': 5, '4': 1, '5': 8, '10': 'canRun'},
  ],
};

/// Descriptor for `FormatInfo`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List formatInfoDescriptor = $convert.base64Decode(
    'CgpGb3JtYXRJbmZvEg4KAmlkGAEgASgJUgJpZBIhCgxkaXNwbGF5X25hbWUYAiABKAlSC2Rpc3'
    'BsYXlOYW1lEh4KCmV4dGVuc2lvbnMYAyADKAlSCmV4dGVuc2lvbnMSIwoNYXJ0aWZhY3Rfa2lu'
    'ZBgEIAEoCVIMYXJ0aWZhY3RLaW5kEhcKB2Nhbl9ydW4YBSABKAhSBmNhblJ1bg==');
