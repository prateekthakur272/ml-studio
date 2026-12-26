// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/dataset.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:grpc/service_api.dart' as $grpc;
import 'package:protobuf/protobuf.dart' as $pb;

import 'dataset.pb.dart' as $0;

export 'dataset.pb.dart';

/// Read-only access to a dataset on disk (docs/architecture/datasets.md).
/// Payloads are JSON described there. `options_json` is
/// {"split": {"train", "val", "test", "seed"}?, "target": column?}.
@$pb.GrpcServiceName('mlstudio.runtime.v1.DatasetService')
class DatasetServiceClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  DatasetServiceClient(super.channel, {super.options, super.interceptors});

  $grpc.ResponseFuture<$0.DescribeDatasetResponse> describeDataset(
    $0.DescribeDatasetRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$describeDataset, request, options: options);
  }

  $grpc.ResponseFuture<$0.ListSamplesResponse> listSamples(
    $0.ListSamplesRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$listSamples, request, options: options);
  }

  $grpc.ResponseFuture<$0.ReadSampleResponse> readSample(
    $0.ReadSampleRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$readSample, request, options: options);
  }

  // method descriptors

  static final _$describeDataset =
      $grpc.ClientMethod<$0.DescribeDatasetRequest, $0.DescribeDatasetResponse>(
          '/mlstudio.runtime.v1.DatasetService/DescribeDataset',
          ($0.DescribeDatasetRequest value) => value.writeToBuffer(),
          $0.DescribeDatasetResponse.fromBuffer);
  static final _$listSamples =
      $grpc.ClientMethod<$0.ListSamplesRequest, $0.ListSamplesResponse>(
          '/mlstudio.runtime.v1.DatasetService/ListSamples',
          ($0.ListSamplesRequest value) => value.writeToBuffer(),
          $0.ListSamplesResponse.fromBuffer);
  static final _$readSample =
      $grpc.ClientMethod<$0.ReadSampleRequest, $0.ReadSampleResponse>(
          '/mlstudio.runtime.v1.DatasetService/ReadSample',
          ($0.ReadSampleRequest value) => value.writeToBuffer(),
          $0.ReadSampleResponse.fromBuffer);
}

@$pb.GrpcServiceName('mlstudio.runtime.v1.DatasetService')
abstract class DatasetServiceBase extends $grpc.Service {
  $core.String get $name => 'mlstudio.runtime.v1.DatasetService';

  DatasetServiceBase() {
    $addMethod($grpc.ServiceMethod<$0.DescribeDatasetRequest,
            $0.DescribeDatasetResponse>(
        'DescribeDataset',
        describeDataset_Pre,
        false,
        false,
        ($core.List<$core.int> value) =>
            $0.DescribeDatasetRequest.fromBuffer(value),
        ($0.DescribeDatasetResponse value) => value.writeToBuffer()));
    $addMethod(
        $grpc.ServiceMethod<$0.ListSamplesRequest, $0.ListSamplesResponse>(
            'ListSamples',
            listSamples_Pre,
            false,
            false,
            ($core.List<$core.int> value) =>
                $0.ListSamplesRequest.fromBuffer(value),
            ($0.ListSamplesResponse value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.ReadSampleRequest, $0.ReadSampleResponse>(
        'ReadSample',
        readSample_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.ReadSampleRequest.fromBuffer(value),
        ($0.ReadSampleResponse value) => value.writeToBuffer()));
  }

  $async.Future<$0.DescribeDatasetResponse> describeDataset_Pre(
      $grpc.ServiceCall $call,
      $async.Future<$0.DescribeDatasetRequest> $request) async {
    return describeDataset($call, await $request);
  }

  $async.Future<$0.DescribeDatasetResponse> describeDataset(
      $grpc.ServiceCall call, $0.DescribeDatasetRequest request);

  $async.Future<$0.ListSamplesResponse> listSamples_Pre($grpc.ServiceCall $call,
      $async.Future<$0.ListSamplesRequest> $request) async {
    return listSamples($call, await $request);
  }

  $async.Future<$0.ListSamplesResponse> listSamples(
      $grpc.ServiceCall call, $0.ListSamplesRequest request);

  $async.Future<$0.ReadSampleResponse> readSample_Pre($grpc.ServiceCall $call,
      $async.Future<$0.ReadSampleRequest> $request) async {
    return readSample($call, await $request);
  }

  $async.Future<$0.ReadSampleResponse> readSample(
      $grpc.ServiceCall call, $0.ReadSampleRequest request);
}
