// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/runtime.proto.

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

import 'runtime.pb.dart' as $0;

export 'runtime.pb.dart';

/// Protocol version is negotiated through HealthResponse.protocol_version.
/// Tensor methods are added with the SafeTensors and PyTorch adapters.
@$pb.GrpcServiceName('mlstudio.runtime.v1.RuntimeService')
class RuntimeServiceClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  RuntimeServiceClient(super.channel, {super.options, super.interceptors});

  $grpc.ResponseFuture<$0.HealthResponse> getHealth(
    $0.HealthRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$getHealth, request, options: options);
  }

  $grpc.ResponseFuture<$0.CapabilitiesResponse> getCapabilities(
    $0.CapabilitiesRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$getCapabilities, request, options: options);
  }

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

  $grpc.ResponseFuture<$0.StartTaskResponse> startTask(
    $0.StartTaskRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$startTask, request, options: options);
  }

  $grpc.ResponseFuture<$0.CancelTaskResponse> cancelTask(
    $0.CancelTaskRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$cancelTask, request, options: options);
  }

  $grpc.ResponseStream<$0.TaskEvent> streamTaskEvents(
    $0.StreamTaskEventsRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(
        _$streamTaskEvents, $async.Stream.fromIterable([request]),
        options: options);
  }

  // method descriptors

  static final _$getHealth =
      $grpc.ClientMethod<$0.HealthRequest, $0.HealthResponse>(
          '/mlstudio.runtime.v1.RuntimeService/GetHealth',
          ($0.HealthRequest value) => value.writeToBuffer(),
          $0.HealthResponse.fromBuffer);
  static final _$getCapabilities =
      $grpc.ClientMethod<$0.CapabilitiesRequest, $0.CapabilitiesResponse>(
          '/mlstudio.runtime.v1.RuntimeService/GetCapabilities',
          ($0.CapabilitiesRequest value) => value.writeToBuffer(),
          $0.CapabilitiesResponse.fromBuffer);
  static final _$inspectArtifact =
      $grpc.ClientMethod<$0.InspectArtifactRequest, $0.InspectArtifactResponse>(
          '/mlstudio.runtime.v1.RuntimeService/InspectArtifact',
          ($0.InspectArtifactRequest value) => value.writeToBuffer(),
          $0.InspectArtifactResponse.fromBuffer);
  static final _$getGraph =
      $grpc.ClientMethod<$0.GetGraphRequest, $0.GraphChunk>(
          '/mlstudio.runtime.v1.RuntimeService/GetGraph',
          ($0.GetGraphRequest value) => value.writeToBuffer(),
          $0.GraphChunk.fromBuffer);
  static final _$startTask =
      $grpc.ClientMethod<$0.StartTaskRequest, $0.StartTaskResponse>(
          '/mlstudio.runtime.v1.RuntimeService/StartTask',
          ($0.StartTaskRequest value) => value.writeToBuffer(),
          $0.StartTaskResponse.fromBuffer);
  static final _$cancelTask =
      $grpc.ClientMethod<$0.CancelTaskRequest, $0.CancelTaskResponse>(
          '/mlstudio.runtime.v1.RuntimeService/CancelTask',
          ($0.CancelTaskRequest value) => value.writeToBuffer(),
          $0.CancelTaskResponse.fromBuffer);
  static final _$streamTaskEvents =
      $grpc.ClientMethod<$0.StreamTaskEventsRequest, $0.TaskEvent>(
          '/mlstudio.runtime.v1.RuntimeService/StreamTaskEvents',
          ($0.StreamTaskEventsRequest value) => value.writeToBuffer(),
          $0.TaskEvent.fromBuffer);
}

@$pb.GrpcServiceName('mlstudio.runtime.v1.RuntimeService')
abstract class RuntimeServiceBase extends $grpc.Service {
  $core.String get $name => 'mlstudio.runtime.v1.RuntimeService';

  RuntimeServiceBase() {
    $addMethod($grpc.ServiceMethod<$0.HealthRequest, $0.HealthResponse>(
        'GetHealth',
        getHealth_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.HealthRequest.fromBuffer(value),
        ($0.HealthResponse value) => value.writeToBuffer()));
    $addMethod(
        $grpc.ServiceMethod<$0.CapabilitiesRequest, $0.CapabilitiesResponse>(
            'GetCapabilities',
            getCapabilities_Pre,
            false,
            false,
            ($core.List<$core.int> value) =>
                $0.CapabilitiesRequest.fromBuffer(value),
            ($0.CapabilitiesResponse value) => value.writeToBuffer()));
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
    $addMethod($grpc.ServiceMethod<$0.StartTaskRequest, $0.StartTaskResponse>(
        'StartTask',
        startTask_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.StartTaskRequest.fromBuffer(value),
        ($0.StartTaskResponse value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.CancelTaskRequest, $0.CancelTaskResponse>(
        'CancelTask',
        cancelTask_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.CancelTaskRequest.fromBuffer(value),
        ($0.CancelTaskResponse value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.StreamTaskEventsRequest, $0.TaskEvent>(
        'StreamTaskEvents',
        streamTaskEvents_Pre,
        false,
        true,
        ($core.List<$core.int> value) =>
            $0.StreamTaskEventsRequest.fromBuffer(value),
        ($0.TaskEvent value) => value.writeToBuffer()));
  }

  $async.Future<$0.HealthResponse> getHealth_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.HealthRequest> $request) async {
    return getHealth($call, await $request);
  }

  $async.Future<$0.HealthResponse> getHealth(
      $grpc.ServiceCall call, $0.HealthRequest request);

  $async.Future<$0.CapabilitiesResponse> getCapabilities_Pre(
      $grpc.ServiceCall $call,
      $async.Future<$0.CapabilitiesRequest> $request) async {
    return getCapabilities($call, await $request);
  }

  $async.Future<$0.CapabilitiesResponse> getCapabilities(
      $grpc.ServiceCall call, $0.CapabilitiesRequest request);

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

  $async.Future<$0.StartTaskResponse> startTask_Pre($grpc.ServiceCall $call,
      $async.Future<$0.StartTaskRequest> $request) async {
    return startTask($call, await $request);
  }

  $async.Future<$0.StartTaskResponse> startTask(
      $grpc.ServiceCall call, $0.StartTaskRequest request);

  $async.Future<$0.CancelTaskResponse> cancelTask_Pre($grpc.ServiceCall $call,
      $async.Future<$0.CancelTaskRequest> $request) async {
    return cancelTask($call, await $request);
  }

  $async.Future<$0.CancelTaskResponse> cancelTask(
      $grpc.ServiceCall call, $0.CancelTaskRequest request);

  $async.Stream<$0.TaskEvent> streamTaskEvents_Pre($grpc.ServiceCall $call,
      $async.Future<$0.StreamTaskEventsRequest> $request) async* {
    yield* streamTaskEvents($call, await $request);
  }

  $async.Stream<$0.TaskEvent> streamTaskEvents(
      $grpc.ServiceCall call, $0.StreamTaskEventsRequest request);
}
