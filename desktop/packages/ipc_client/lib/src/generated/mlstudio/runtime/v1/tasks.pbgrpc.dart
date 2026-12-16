// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/tasks.proto.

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

import 'tasks.pb.dart' as $0;

export 'tasks.pb.dart';

/// Long-running work with progress and cancellation.
@$pb.GrpcServiceName('mlstudio.runtime.v1.TaskService')
class TaskServiceClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  TaskServiceClient(super.channel, {super.options, super.interceptors});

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

  static final _$startTask =
      $grpc.ClientMethod<$0.StartTaskRequest, $0.StartTaskResponse>(
          '/mlstudio.runtime.v1.TaskService/StartTask',
          ($0.StartTaskRequest value) => value.writeToBuffer(),
          $0.StartTaskResponse.fromBuffer);
  static final _$cancelTask =
      $grpc.ClientMethod<$0.CancelTaskRequest, $0.CancelTaskResponse>(
          '/mlstudio.runtime.v1.TaskService/CancelTask',
          ($0.CancelTaskRequest value) => value.writeToBuffer(),
          $0.CancelTaskResponse.fromBuffer);
  static final _$streamTaskEvents =
      $grpc.ClientMethod<$0.StreamTaskEventsRequest, $0.TaskEvent>(
          '/mlstudio.runtime.v1.TaskService/StreamTaskEvents',
          ($0.StreamTaskEventsRequest value) => value.writeToBuffer(),
          $0.TaskEvent.fromBuffer);
}

@$pb.GrpcServiceName('mlstudio.runtime.v1.TaskService')
abstract class TaskServiceBase extends $grpc.Service {
  $core.String get $name => 'mlstudio.runtime.v1.TaskService';

  TaskServiceBase() {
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
