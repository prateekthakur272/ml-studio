// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/notebook.proto.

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

import 'notebook.pb.dart' as $0;

export 'notebook.pb.dart';

/// Running notebook cells (docs/architecture/notebooks.md). Each notebook has a
/// Python kernel of its own, in a process of its own. `path`, the notebook file,
/// must stay field 2 of every request: it decides which process serves the call.
///
/// The notebook file itself is read and written by the app. This service only
/// runs code.
@$pb.GrpcServiceName('mlstudio.runtime.v1.NotebookService')
class NotebookServiceClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  NotebookServiceClient(super.channel, {super.options, super.interceptors});

  /// Starts the notebook's kernel with the given Python, unless it is running.
  $grpc.ResponseFuture<$0.KernelInfo> startKernel(
    $0.StartKernelRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$startKernel, request, options: options);
  }

  /// Runs code and streams what it prints and shows, until it finishes. If the
  /// client cancels the call the kernel is interrupted.
  $grpc.ResponseStream<$0.ExecuteEvent> execute(
    $0.ExecuteRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(
        _$execute, $async.Stream.fromIterable([request]),
        options: options);
  }

  $grpc.ResponseFuture<$0.KernelInfo> interrupt(
    $0.KernelRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$interrupt, request, options: options);
  }

  /// Stops the kernel and starts a new one, which forgets every variable.
  $grpc.ResponseFuture<$0.KernelInfo> restart(
    $0.StartKernelRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$restart, request, options: options);
  }

  $grpc.ResponseFuture<$0.KernelInfo> stop(
    $0.KernelRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$stop, request, options: options);
  }

  $grpc.ResponseFuture<$0.KernelInfo> getKernel(
    $0.KernelRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$getKernel, request, options: options);
  }

  // method descriptors

  static final _$startKernel =
      $grpc.ClientMethod<$0.StartKernelRequest, $0.KernelInfo>(
          '/mlstudio.runtime.v1.NotebookService/StartKernel',
          ($0.StartKernelRequest value) => value.writeToBuffer(),
          $0.KernelInfo.fromBuffer);
  static final _$execute =
      $grpc.ClientMethod<$0.ExecuteRequest, $0.ExecuteEvent>(
          '/mlstudio.runtime.v1.NotebookService/Execute',
          ($0.ExecuteRequest value) => value.writeToBuffer(),
          $0.ExecuteEvent.fromBuffer);
  static final _$interrupt =
      $grpc.ClientMethod<$0.KernelRequest, $0.KernelInfo>(
          '/mlstudio.runtime.v1.NotebookService/Interrupt',
          ($0.KernelRequest value) => value.writeToBuffer(),
          $0.KernelInfo.fromBuffer);
  static final _$restart =
      $grpc.ClientMethod<$0.StartKernelRequest, $0.KernelInfo>(
          '/mlstudio.runtime.v1.NotebookService/Restart',
          ($0.StartKernelRequest value) => value.writeToBuffer(),
          $0.KernelInfo.fromBuffer);
  static final _$stop = $grpc.ClientMethod<$0.KernelRequest, $0.KernelInfo>(
      '/mlstudio.runtime.v1.NotebookService/Stop',
      ($0.KernelRequest value) => value.writeToBuffer(),
      $0.KernelInfo.fromBuffer);
  static final _$getKernel =
      $grpc.ClientMethod<$0.KernelRequest, $0.KernelInfo>(
          '/mlstudio.runtime.v1.NotebookService/GetKernel',
          ($0.KernelRequest value) => value.writeToBuffer(),
          $0.KernelInfo.fromBuffer);
}

@$pb.GrpcServiceName('mlstudio.runtime.v1.NotebookService')
abstract class NotebookServiceBase extends $grpc.Service {
  $core.String get $name => 'mlstudio.runtime.v1.NotebookService';

  NotebookServiceBase() {
    $addMethod($grpc.ServiceMethod<$0.StartKernelRequest, $0.KernelInfo>(
        'StartKernel',
        startKernel_Pre,
        false,
        false,
        ($core.List<$core.int> value) =>
            $0.StartKernelRequest.fromBuffer(value),
        ($0.KernelInfo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.ExecuteRequest, $0.ExecuteEvent>(
        'Execute',
        execute_Pre,
        false,
        true,
        ($core.List<$core.int> value) => $0.ExecuteRequest.fromBuffer(value),
        ($0.ExecuteEvent value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.KernelRequest, $0.KernelInfo>(
        'Interrupt',
        interrupt_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.KernelRequest.fromBuffer(value),
        ($0.KernelInfo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.StartKernelRequest, $0.KernelInfo>(
        'Restart',
        restart_Pre,
        false,
        false,
        ($core.List<$core.int> value) =>
            $0.StartKernelRequest.fromBuffer(value),
        ($0.KernelInfo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.KernelRequest, $0.KernelInfo>(
        'Stop',
        stop_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.KernelRequest.fromBuffer(value),
        ($0.KernelInfo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.KernelRequest, $0.KernelInfo>(
        'GetKernel',
        getKernel_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.KernelRequest.fromBuffer(value),
        ($0.KernelInfo value) => value.writeToBuffer()));
  }

  $async.Future<$0.KernelInfo> startKernel_Pre($grpc.ServiceCall $call,
      $async.Future<$0.StartKernelRequest> $request) async {
    return startKernel($call, await $request);
  }

  $async.Future<$0.KernelInfo> startKernel(
      $grpc.ServiceCall call, $0.StartKernelRequest request);

  $async.Stream<$0.ExecuteEvent> execute_Pre($grpc.ServiceCall $call,
      $async.Future<$0.ExecuteRequest> $request) async* {
    yield* execute($call, await $request);
  }

  $async.Stream<$0.ExecuteEvent> execute(
      $grpc.ServiceCall call, $0.ExecuteRequest request);

  $async.Future<$0.KernelInfo> interrupt_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.KernelRequest> $request) async {
    return interrupt($call, await $request);
  }

  $async.Future<$0.KernelInfo> interrupt(
      $grpc.ServiceCall call, $0.KernelRequest request);

  $async.Future<$0.KernelInfo> restart_Pre($grpc.ServiceCall $call,
      $async.Future<$0.StartKernelRequest> $request) async {
    return restart($call, await $request);
  }

  $async.Future<$0.KernelInfo> restart(
      $grpc.ServiceCall call, $0.StartKernelRequest request);

  $async.Future<$0.KernelInfo> stop_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.KernelRequest> $request) async {
    return stop($call, await $request);
  }

  $async.Future<$0.KernelInfo> stop(
      $grpc.ServiceCall call, $0.KernelRequest request);

  $async.Future<$0.KernelInfo> getKernel_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.KernelRequest> $request) async {
    return getKernel($call, await $request);
  }

  $async.Future<$0.KernelInfo> getKernel(
      $grpc.ServiceCall call, $0.KernelRequest request);
}
