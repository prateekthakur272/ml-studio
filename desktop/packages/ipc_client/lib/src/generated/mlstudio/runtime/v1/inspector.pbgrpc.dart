// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/inspector.proto.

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

import 'inspector.pb.dart' as $0;

export 'inspector.pb.dart';

/// Read-only inspection of model files. Never runs a model.
@$pb.GrpcServiceName('mlstudio.runtime.v1.InspectorService')
class InspectorServiceClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  InspectorServiceClient(super.channel, {super.options, super.interceptors});

  $grpc.ResponseFuture<$0.InspectArtifactResponse> inspectArtifact(
    $0.InspectArtifactRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$inspectArtifact, request, options: options);
  }

  /// The model IR is sent in chunks so large graphs are not one message.
  $grpc.ResponseStream<$0.GraphChunk> getGraph(
    $0.GetGraphRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(
        _$getGraph, $async.Stream.fromIterable([request]),
        options: options);
  }

  /// Bounded, lazy tensor access for any format (docs/architecture/formats.md).
  $grpc.ResponseFuture<$0.ReadTensorSliceResponse> readTensorSlice(
    $0.ReadTensorSliceRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$readTensorSlice, request, options: options);
  }

  $grpc.ResponseFuture<$0.GetTensorStatsResponse> getTensorStats(
    $0.GetTensorStatsRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$getTensorStats, request, options: options);
  }

  // method descriptors

  static final _$inspectArtifact =
      $grpc.ClientMethod<$0.InspectArtifactRequest, $0.InspectArtifactResponse>(
          '/mlstudio.runtime.v1.InspectorService/InspectArtifact',
          ($0.InspectArtifactRequest value) => value.writeToBuffer(),
          $0.InspectArtifactResponse.fromBuffer);
  static final _$getGraph =
      $grpc.ClientMethod<$0.GetGraphRequest, $0.GraphChunk>(
          '/mlstudio.runtime.v1.InspectorService/GetGraph',
          ($0.GetGraphRequest value) => value.writeToBuffer(),
          $0.GraphChunk.fromBuffer);
  static final _$readTensorSlice =
      $grpc.ClientMethod<$0.ReadTensorSliceRequest, $0.ReadTensorSliceResponse>(
          '/mlstudio.runtime.v1.InspectorService/ReadTensorSlice',
          ($0.ReadTensorSliceRequest value) => value.writeToBuffer(),
          $0.ReadTensorSliceResponse.fromBuffer);
  static final _$getTensorStats =
      $grpc.ClientMethod<$0.GetTensorStatsRequest, $0.GetTensorStatsResponse>(
          '/mlstudio.runtime.v1.InspectorService/GetTensorStats',
          ($0.GetTensorStatsRequest value) => value.writeToBuffer(),
          $0.GetTensorStatsResponse.fromBuffer);
}

@$pb.GrpcServiceName('mlstudio.runtime.v1.InspectorService')
abstract class InspectorServiceBase extends $grpc.Service {
  $core.String get $name => 'mlstudio.runtime.v1.InspectorService';

  InspectorServiceBase() {
    $addMethod($grpc.ServiceMethod<$0.InspectArtifactRequest,
            $0.InspectArtifactResponse>(
        'InspectArtifact',
        inspectArtifact_Pre,
        false,
        false,
        ($core.List<$core.int> value) =>
            $0.InspectArtifactRequest.fromBuffer(value),
        ($0.InspectArtifactResponse value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.GetGraphRequest, $0.GraphChunk>(
        'GetGraph',
        getGraph_Pre,
        false,
        true,
        ($core.List<$core.int> value) => $0.GetGraphRequest.fromBuffer(value),
        ($0.GraphChunk value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.ReadTensorSliceRequest,
            $0.ReadTensorSliceResponse>(
        'ReadTensorSlice',
        readTensorSlice_Pre,
        false,
        false,
        ($core.List<$core.int> value) =>
            $0.ReadTensorSliceRequest.fromBuffer(value),
        ($0.ReadTensorSliceResponse value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.GetTensorStatsRequest,
            $0.GetTensorStatsResponse>(
        'GetTensorStats',
        getTensorStats_Pre,
        false,
        false,
        ($core.List<$core.int> value) =>
            $0.GetTensorStatsRequest.fromBuffer(value),
        ($0.GetTensorStatsResponse value) => value.writeToBuffer()));
  }

  $async.Future<$0.InspectArtifactResponse> inspectArtifact_Pre(
      $grpc.ServiceCall $call,
      $async.Future<$0.InspectArtifactRequest> $request) async {
    return inspectArtifact($call, await $request);
  }

  $async.Future<$0.InspectArtifactResponse> inspectArtifact(
      $grpc.ServiceCall call, $0.InspectArtifactRequest request);

  $async.Stream<$0.GraphChunk> getGraph_Pre($grpc.ServiceCall $call,
      $async.Future<$0.GetGraphRequest> $request) async* {
    yield* getGraph($call, await $request);
  }

  $async.Stream<$0.GraphChunk> getGraph(
      $grpc.ServiceCall call, $0.GetGraphRequest request);

  $async.Future<$0.ReadTensorSliceResponse> readTensorSlice_Pre(
      $grpc.ServiceCall $call,
      $async.Future<$0.ReadTensorSliceRequest> $request) async {
    return readTensorSlice($call, await $request);
  }

  $async.Future<$0.ReadTensorSliceResponse> readTensorSlice(
      $grpc.ServiceCall call, $0.ReadTensorSliceRequest request);

  $async.Future<$0.GetTensorStatsResponse> getTensorStats_Pre(
      $grpc.ServiceCall $call,
      $async.Future<$0.GetTensorStatsRequest> $request) async {
    return getTensorStats($call, await $request);
  }

  $async.Future<$0.GetTensorStatsResponse> getTensorStats(
      $grpc.ServiceCall call, $0.GetTensorStatsRequest request);
}
