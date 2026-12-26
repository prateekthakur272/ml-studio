// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/inference.proto.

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

import 'inference.pb.dart' as $0;

export 'inference.pb.dart';

/// Running a model (docs/architecture/playground.md). `path` must stay field 2
/// of every request: it decides which process serves the call.
@$pb.GrpcServiceName('mlstudio.runtime.v1.InferenceService')
class InferenceServiceClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  InferenceServiceClient(super.channel, {super.options, super.interceptors});

  $grpc.ResponseFuture<$0.DescribeModelResponse> describeModel(
    $0.DescribeModelRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$describeModel, request, options: options);
  }

  $grpc.ResponseFuture<$0.RunInferenceResponse> runInference(
    $0.RunInferenceRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$runInference, request, options: options);
  }

  /// Frames and results until the client cancels the call.
  $grpc.ResponseStream<$0.CameraFrame> streamCamera(
    $0.StreamCameraRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(
        _$streamCamera, $async.Stream.fromIterable([request]),
        options: options);
  }

  /// A language model's answer, token by token, until it ends or the client
  /// cancels (docs/architecture/playground.md, "Chat").
  $grpc.ResponseStream<$0.GenerateEvent> generate(
    $0.GenerateRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(
        _$generate, $async.Stream.fromIterable([request]),
        options: options);
  }

  // method descriptors

  static final _$describeModel =
      $grpc.ClientMethod<$0.DescribeModelRequest, $0.DescribeModelResponse>(
          '/mlstudio.runtime.v1.InferenceService/DescribeModel',
          ($0.DescribeModelRequest value) => value.writeToBuffer(),
          $0.DescribeModelResponse.fromBuffer);
  static final _$runInference =
      $grpc.ClientMethod<$0.RunInferenceRequest, $0.RunInferenceResponse>(
          '/mlstudio.runtime.v1.InferenceService/RunInference',
          ($0.RunInferenceRequest value) => value.writeToBuffer(),
          $0.RunInferenceResponse.fromBuffer);
  static final _$streamCamera =
      $grpc.ClientMethod<$0.StreamCameraRequest, $0.CameraFrame>(
          '/mlstudio.runtime.v1.InferenceService/StreamCamera',
          ($0.StreamCameraRequest value) => value.writeToBuffer(),
          $0.CameraFrame.fromBuffer);
  static final _$generate =
      $grpc.ClientMethod<$0.GenerateRequest, $0.GenerateEvent>(
          '/mlstudio.runtime.v1.InferenceService/Generate',
          ($0.GenerateRequest value) => value.writeToBuffer(),
          $0.GenerateEvent.fromBuffer);
}

@$pb.GrpcServiceName('mlstudio.runtime.v1.InferenceService')
abstract class InferenceServiceBase extends $grpc.Service {
  $core.String get $name => 'mlstudio.runtime.v1.InferenceService';

  InferenceServiceBase() {
    $addMethod(
        $grpc.ServiceMethod<$0.DescribeModelRequest, $0.DescribeModelResponse>(
            'DescribeModel',
            describeModel_Pre,
            false,
            false,
            ($core.List<$core.int> value) =>
                $0.DescribeModelRequest.fromBuffer(value),
            ($0.DescribeModelResponse value) => value.writeToBuffer()));
    $addMethod(
        $grpc.ServiceMethod<$0.RunInferenceRequest, $0.RunInferenceResponse>(
            'RunInference',
            runInference_Pre,
            false,
            false,
            ($core.List<$core.int> value) =>
                $0.RunInferenceRequest.fromBuffer(value),
            ($0.RunInferenceResponse value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.StreamCameraRequest, $0.CameraFrame>(
        'StreamCamera',
        streamCamera_Pre,
        false,
        true,
        ($core.List<$core.int> value) =>
            $0.StreamCameraRequest.fromBuffer(value),
        ($0.CameraFrame value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.GenerateRequest, $0.GenerateEvent>(
        'Generate',
        generate_Pre,
        false,
        true,
        ($core.List<$core.int> value) => $0.GenerateRequest.fromBuffer(value),
        ($0.GenerateEvent value) => value.writeToBuffer()));
  }

  $async.Future<$0.DescribeModelResponse> describeModel_Pre(
      $grpc.ServiceCall $call,
      $async.Future<$0.DescribeModelRequest> $request) async {
    return describeModel($call, await $request);
  }

  $async.Future<$0.DescribeModelResponse> describeModel(
      $grpc.ServiceCall call, $0.DescribeModelRequest request);

  $async.Future<$0.RunInferenceResponse> runInference_Pre(
      $grpc.ServiceCall $call,
      $async.Future<$0.RunInferenceRequest> $request) async {
    return runInference($call, await $request);
  }

  $async.Future<$0.RunInferenceResponse> runInference(
      $grpc.ServiceCall call, $0.RunInferenceRequest request);

  $async.Stream<$0.CameraFrame> streamCamera_Pre($grpc.ServiceCall $call,
      $async.Future<$0.StreamCameraRequest> $request) async* {
    yield* streamCamera($call, await $request);
  }

  $async.Stream<$0.CameraFrame> streamCamera(
      $grpc.ServiceCall call, $0.StreamCameraRequest request);

  $async.Stream<$0.GenerateEvent> generate_Pre($grpc.ServiceCall $call,
      $async.Future<$0.GenerateRequest> $request) async* {
    yield* generate($call, await $request);
  }

  $async.Stream<$0.GenerateEvent> generate(
      $grpc.ServiceCall call, $0.GenerateRequest request);
}
