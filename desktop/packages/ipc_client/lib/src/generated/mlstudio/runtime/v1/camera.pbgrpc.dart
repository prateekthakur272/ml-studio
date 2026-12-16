// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/camera.proto.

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

import 'camera.pb.dart' as $0;

export 'camera.pb.dart';

/// The camera devices.
@$pb.GrpcServiceName('mlstudio.runtime.v1.CameraService')
class CameraServiceClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  CameraServiceClient(super.channel, {super.options, super.interceptors});

  $grpc.ResponseFuture<$0.ListCamerasResponse> listCameras(
    $0.ListCamerasRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$listCameras, request, options: options);
  }

  // method descriptors

  static final _$listCameras =
      $grpc.ClientMethod<$0.ListCamerasRequest, $0.ListCamerasResponse>(
          '/mlstudio.runtime.v1.CameraService/ListCameras',
          ($0.ListCamerasRequest value) => value.writeToBuffer(),
          $0.ListCamerasResponse.fromBuffer);
}

@$pb.GrpcServiceName('mlstudio.runtime.v1.CameraService')
abstract class CameraServiceBase extends $grpc.Service {
  $core.String get $name => 'mlstudio.runtime.v1.CameraService';

  CameraServiceBase() {
    $addMethod(
        $grpc.ServiceMethod<$0.ListCamerasRequest, $0.ListCamerasResponse>(
            'ListCameras',
            listCameras_Pre,
            false,
            false,
            ($core.List<$core.int> value) =>
                $0.ListCamerasRequest.fromBuffer(value),
            ($0.ListCamerasResponse value) => value.writeToBuffer()));
  }

  $async.Future<$0.ListCamerasResponse> listCameras_Pre($grpc.ServiceCall $call,
      $async.Future<$0.ListCamerasRequest> $request) async {
    return listCameras($call, await $request);
  }

  $async.Future<$0.ListCamerasResponse> listCameras(
      $grpc.ServiceCall call, $0.ListCamerasRequest request);
}
