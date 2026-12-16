// This is a generated file - do not edit.
//
// Generated from mlstudio/binder/v1/service_manager.proto.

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

import 'service_manager.pb.dart' as $0;

export 'service_manager.pb.dart';

/// What a client asks about the system as a whole. Served by the runtime until
/// the binder exists (docs/architecture/migration.md).
@$pb.GrpcServiceName('mlstudio.binder.v1.ServiceManager')
class ServiceManagerClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  ServiceManagerClient(super.channel, {super.options, super.interceptors});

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

  // method descriptors

  static final _$getHealth =
      $grpc.ClientMethod<$0.HealthRequest, $0.HealthResponse>(
          '/mlstudio.binder.v1.ServiceManager/GetHealth',
          ($0.HealthRequest value) => value.writeToBuffer(),
          $0.HealthResponse.fromBuffer);
  static final _$getCapabilities =
      $grpc.ClientMethod<$0.CapabilitiesRequest, $0.CapabilitiesResponse>(
          '/mlstudio.binder.v1.ServiceManager/GetCapabilities',
          ($0.CapabilitiesRequest value) => value.writeToBuffer(),
          $0.CapabilitiesResponse.fromBuffer);
}

@$pb.GrpcServiceName('mlstudio.binder.v1.ServiceManager')
abstract class ServiceManagerServiceBase extends $grpc.Service {
  $core.String get $name => 'mlstudio.binder.v1.ServiceManager';

  ServiceManagerServiceBase() {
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
}
