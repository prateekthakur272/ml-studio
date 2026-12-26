// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/inference.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

class GenerateRequest extends $pb.GeneratedMessage {
  factory GenerateRequest({
    $core.String? requestId,
    $core.String? path,
    $core.String? requestJson,
  }) {
    final result = GenerateRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    if (requestJson != null) result.requestJson = requestJson;
    return result;
  }

  GenerateRequest._();

  factory GenerateRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GenerateRequest()..mergeFromBuffer(data, registry);
  factory GenerateRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GenerateRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GenerateRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: GenerateRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..aOS(3, _omitFieldNames ? '' : 'requestJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GenerateRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GenerateRequest copyWith(void Function(GenerateRequest) updates) =>
      super.copyWith((message) => updates(message as GenerateRequest))
          as GenerateRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use GenerateRequest() / GenerateRequest.new instead')
  static GenerateRequest create() => GenerateRequest._();
  static $pb.GeneratedMessage $_createMessage() => GenerateRequest._();
  @$core.override
  GenerateRequest createEmptyInstance() => GenerateRequest._();
  @$core.pragma('dart2js:noInline')
  static GenerateRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GenerateRequest>(
          GenerateRequest.$_createMessage);
  static GenerateRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get path => $_getSZ(1);
  @$pb.TagNumber(2)
  set path($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPath() => $_has(1);
  @$pb.TagNumber(2)
  void clearPath() => $_clearField(2);

  /// {"mode": "chat" | "completion", "messages": [...], "prompt": "...",
  ///  "max_tokens", "temperature", "top_p", "top_k", "seed", "stop", "n_ctx", "gpu"}
  @$pb.TagNumber(3)
  $core.String get requestJson => $_getSZ(2);
  @$pb.TagNumber(3)
  set requestJson($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRequestJson() => $_has(2);
  @$pb.TagNumber(3)
  void clearRequestJson() => $_clearField(3);
}

class GenerateEvent extends $pb.GeneratedMessage {
  factory GenerateEvent({
    $core.String? eventJson,
  }) {
    final result = GenerateEvent._();
    if (eventJson != null) result.eventJson = eventJson;
    return result;
  }

  GenerateEvent._();

  factory GenerateEvent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GenerateEvent()..mergeFromBuffer(data, registry);
  factory GenerateEvent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GenerateEvent()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GenerateEvent',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: GenerateEvent.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'eventJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GenerateEvent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GenerateEvent copyWith(void Function(GenerateEvent) updates) =>
      super.copyWith((message) => updates(message as GenerateEvent))
          as GenerateEvent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use GenerateEvent() / GenerateEvent.new instead')
  static GenerateEvent create() => GenerateEvent._();
  static $pb.GeneratedMessage $_createMessage() => GenerateEvent._();
  @$core.override
  GenerateEvent createEmptyInstance() => GenerateEvent._();
  @$core.pragma('dart2js:noInline')
  static GenerateEvent getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GenerateEvent>(
          GenerateEvent.$_createMessage);
  static GenerateEvent? _defaultInstance;

  /// {"event": "token", "text"} ... {"event": "done", "stats": {...}}
  @$pb.TagNumber(1)
  $core.String get eventJson => $_getSZ(0);
  @$pb.TagNumber(1)
  set eventJson($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasEventJson() => $_has(0);
  @$pb.TagNumber(1)
  void clearEventJson() => $_clearField(1);
}

class DescribeModelRequest extends $pb.GeneratedMessage {
  factory DescribeModelRequest({
    $core.String? requestId,
    $core.String? path,
  }) {
    final result = DescribeModelRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    return result;
  }

  DescribeModelRequest._();

  factory DescribeModelRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      DescribeModelRequest()..mergeFromBuffer(data, registry);
  factory DescribeModelRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      DescribeModelRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DescribeModelRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: DescribeModelRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DescribeModelRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DescribeModelRequest copyWith(void Function(DescribeModelRequest) updates) =>
      super.copyWith((message) => updates(message as DescribeModelRequest))
          as DescribeModelRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use DescribeModelRequest() / DescribeModelRequest.new instead')
  static DescribeModelRequest create() => DescribeModelRequest._();
  static $pb.GeneratedMessage $_createMessage() => DescribeModelRequest._();
  @$core.override
  DescribeModelRequest createEmptyInstance() => DescribeModelRequest._();
  @$core.pragma('dart2js:noInline')
  static DescribeModelRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DescribeModelRequest>(
          DescribeModelRequest.$_createMessage);
  static DescribeModelRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  /// Absolute path of a model that can be run.
  @$pb.TagNumber(2)
  $core.String get path => $_getSZ(1);
  @$pb.TagNumber(2)
  set path($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPath() => $_has(1);
  @$pb.TagNumber(2)
  void clearPath() => $_clearField(2);
}

class DescribeModelResponse extends $pb.GeneratedMessage {
  factory DescribeModelResponse({
    $core.String? signatureJson,
  }) {
    final result = DescribeModelResponse._();
    if (signatureJson != null) result.signatureJson = signatureJson;
    return result;
  }

  DescribeModelResponse._();

  factory DescribeModelResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      DescribeModelResponse()..mergeFromBuffer(data, registry);
  factory DescribeModelResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      DescribeModelResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DescribeModelResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: DescribeModelResponse.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'signatureJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DescribeModelResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DescribeModelResponse copyWith(
          void Function(DescribeModelResponse) updates) =>
      super.copyWith((message) => updates(message as DescribeModelResponse))
          as DescribeModelResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use DescribeModelResponse() / DescribeModelResponse.new instead')
  static DescribeModelResponse create() => DescribeModelResponse._();
  static $pb.GeneratedMessage $_createMessage() => DescribeModelResponse._();
  @$core.override
  DescribeModelResponse createEmptyInstance() => DescribeModelResponse._();
  @$core.pragma('dart2js:noInline')
  static DescribeModelResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DescribeModelResponse>(
          DescribeModelResponse.$_createMessage);
  static DescribeModelResponse? _defaultInstance;

  /// Model signature and suggested modes (see the playground contract).
  @$pb.TagNumber(1)
  $core.String get signatureJson => $_getSZ(0);
  @$pb.TagNumber(1)
  set signatureJson($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasSignatureJson() => $_has(0);
  @$pb.TagNumber(1)
  void clearSignatureJson() => $_clearField(1);
}

class RunInferenceRequest extends $pb.GeneratedMessage {
  factory RunInferenceRequest({
    $core.String? requestId,
    $core.String? path,
    $core.String? mode,
    $core.String? optionsJson,
    $core.List<$core.int>? image,
    $core.String? provider,
  }) {
    final result = RunInferenceRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    if (mode != null) result.mode = mode;
    if (optionsJson != null) result.optionsJson = optionsJson;
    if (image != null) result.image = image;
    if (provider != null) result.provider = provider;
    return result;
  }

  RunInferenceRequest._();

  factory RunInferenceRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      RunInferenceRequest()..mergeFromBuffer(data, registry);
  factory RunInferenceRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      RunInferenceRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RunInferenceRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: RunInferenceRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..aOS(3, _omitFieldNames ? '' : 'mode')
    ..aOS(4, _omitFieldNames ? '' : 'optionsJson')
    ..a<$core.List<$core.int>>(
        5, _omitFieldNames ? '' : 'image', $pb.PbFieldType.OY)
    ..aOS(6, _omitFieldNames ? '' : 'provider')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RunInferenceRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RunInferenceRequest copyWith(void Function(RunInferenceRequest) updates) =>
      super.copyWith((message) => updates(message as RunInferenceRequest))
          as RunInferenceRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core
      .Deprecated('Use RunInferenceRequest() / RunInferenceRequest.new instead')
  static RunInferenceRequest create() => RunInferenceRequest._();
  static $pb.GeneratedMessage $_createMessage() => RunInferenceRequest._();
  @$core.override
  RunInferenceRequest createEmptyInstance() => RunInferenceRequest._();
  @$core.pragma('dart2js:noInline')
  static RunInferenceRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<RunInferenceRequest>(
          RunInferenceRequest.$_createMessage);
  static RunInferenceRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get path => $_getSZ(1);
  @$pb.TagNumber(2)
  set path($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPath() => $_has(1);
  @$pb.TagNumber(2)
  void clearPath() => $_clearField(2);

  /// "image", "text" or "tensors".
  @$pb.TagNumber(3)
  $core.String get mode => $_getSZ(2);
  @$pb.TagNumber(3)
  set mode($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasMode() => $_has(2);
  @$pb.TagNumber(3)
  void clearMode() => $_clearField(3);

  /// Mode-specific options.
  @$pb.TagNumber(4)
  $core.String get optionsJson => $_getSZ(3);
  @$pb.TagNumber(4)
  set optionsJson($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasOptionsJson() => $_has(3);
  @$pb.TagNumber(4)
  void clearOptionsJson() => $_clearField(4);

  /// Encoded image (PNG, JPEG, ...) for image mode; empty otherwise.
  @$pb.TagNumber(5)
  $core.List<$core.int> get image => $_getN(4);
  @$pb.TagNumber(5)
  set image($core.List<$core.int> value) => $_setBytes(4, value);
  @$pb.TagNumber(5)
  $core.bool hasImage() => $_has(4);
  @$pb.TagNumber(5)
  void clearImage() => $_clearField(5);

  /// Execution provider; empty means CPU.
  @$pb.TagNumber(6)
  $core.String get provider => $_getSZ(5);
  @$pb.TagNumber(6)
  set provider($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasProvider() => $_has(5);
  @$pb.TagNumber(6)
  void clearProvider() => $_clearField(6);
}

class RunInferenceResponse extends $pb.GeneratedMessage {
  factory RunInferenceResponse({
    $core.String? resultJson,
  }) {
    final result = RunInferenceResponse._();
    if (resultJson != null) result.resultJson = resultJson;
    return result;
  }

  RunInferenceResponse._();

  factory RunInferenceResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      RunInferenceResponse()..mergeFromBuffer(data, registry);
  factory RunInferenceResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      RunInferenceResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RunInferenceResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: RunInferenceResponse.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'resultJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RunInferenceResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RunInferenceResponse copyWith(void Function(RunInferenceResponse) updates) =>
      super.copyWith((message) => updates(message as RunInferenceResponse))
          as RunInferenceResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use RunInferenceResponse() / RunInferenceResponse.new instead')
  static RunInferenceResponse create() => RunInferenceResponse._();
  static $pb.GeneratedMessage $_createMessage() => RunInferenceResponse._();
  @$core.override
  RunInferenceResponse createEmptyInstance() => RunInferenceResponse._();
  @$core.pragma('dart2js:noInline')
  static RunInferenceResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<RunInferenceResponse>(
          RunInferenceResponse.$_createMessage);
  static RunInferenceResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get resultJson => $_getSZ(0);
  @$pb.TagNumber(1)
  set resultJson($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasResultJson() => $_has(0);
  @$pb.TagNumber(1)
  void clearResultJson() => $_clearField(1);
}

class StreamCameraRequest extends $pb.GeneratedMessage {
  factory StreamCameraRequest({
    $core.String? requestId,
    $core.String? path,
    $core.int? cameraIndex,
    $core.String? optionsJson,
    $core.String? provider,
    $core.double? maxFps,
  }) {
    final result = StreamCameraRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    if (cameraIndex != null) result.cameraIndex = cameraIndex;
    if (optionsJson != null) result.optionsJson = optionsJson;
    if (provider != null) result.provider = provider;
    if (maxFps != null) result.maxFps = maxFps;
    return result;
  }

  StreamCameraRequest._();

  factory StreamCameraRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StreamCameraRequest()..mergeFromBuffer(data, registry);
  factory StreamCameraRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StreamCameraRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'StreamCameraRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: StreamCameraRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..aI(3, _omitFieldNames ? '' : 'cameraIndex')
    ..aOS(4, _omitFieldNames ? '' : 'optionsJson')
    ..aOS(5, _omitFieldNames ? '' : 'provider')
    ..aD(6, _omitFieldNames ? '' : 'maxFps')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StreamCameraRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StreamCameraRequest copyWith(void Function(StreamCameraRequest) updates) =>
      super.copyWith((message) => updates(message as StreamCameraRequest))
          as StreamCameraRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core
      .Deprecated('Use StreamCameraRequest() / StreamCameraRequest.new instead')
  static StreamCameraRequest create() => StreamCameraRequest._();
  static $pb.GeneratedMessage $_createMessage() => StreamCameraRequest._();
  @$core.override
  StreamCameraRequest createEmptyInstance() => StreamCameraRequest._();
  @$core.pragma('dart2js:noInline')
  static StreamCameraRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<StreamCameraRequest>(
          StreamCameraRequest.$_createMessage);
  static StreamCameraRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get path => $_getSZ(1);
  @$pb.TagNumber(2)
  set path($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPath() => $_has(1);
  @$pb.TagNumber(2)
  void clearPath() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get cameraIndex => $_getIZ(2);
  @$pb.TagNumber(3)
  set cameraIndex($core.int value) => $_setSignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasCameraIndex() => $_has(2);
  @$pb.TagNumber(3)
  void clearCameraIndex() => $_clearField(3);

  /// Image options, as in image mode.
  @$pb.TagNumber(4)
  $core.String get optionsJson => $_getSZ(3);
  @$pb.TagNumber(4)
  set optionsJson($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasOptionsJson() => $_has(3);
  @$pb.TagNumber(4)
  void clearOptionsJson() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get provider => $_getSZ(4);
  @$pb.TagNumber(5)
  set provider($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasProvider() => $_has(4);
  @$pb.TagNumber(5)
  void clearProvider() => $_clearField(5);

  /// Upper bound on frames per second; 0 means the worker's default.
  @$pb.TagNumber(6)
  $core.double get maxFps => $_getN(5);
  @$pb.TagNumber(6)
  set maxFps($core.double value) => $_setDouble(5, value);
  @$pb.TagNumber(6)
  $core.bool hasMaxFps() => $_has(5);
  @$pb.TagNumber(6)
  void clearMaxFps() => $_clearField(6);
}

class CameraFrame extends $pb.GeneratedMessage {
  factory CameraFrame({
    $core.List<$core.int>? jpeg,
    $core.String? resultJson,
    $fixnum.Int64? timestampUnixMs,
    $core.String? error,
  }) {
    final result = CameraFrame._();
    if (jpeg != null) result.jpeg = jpeg;
    if (resultJson != null) result.resultJson = resultJson;
    if (timestampUnixMs != null) result.timestampUnixMs = timestampUnixMs;
    if (error != null) result.error = error;
    return result;
  }

  CameraFrame._();

  factory CameraFrame.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CameraFrame()..mergeFromBuffer(data, registry);
  factory CameraFrame.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CameraFrame()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CameraFrame',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: CameraFrame.$_createMessage)
    ..a<$core.List<$core.int>>(
        1, _omitFieldNames ? '' : 'jpeg', $pb.PbFieldType.OY)
    ..aOS(2, _omitFieldNames ? '' : 'resultJson')
    ..aInt64(3, _omitFieldNames ? '' : 'timestampUnixMs')
    ..aOS(4, _omitFieldNames ? '' : 'error')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CameraFrame clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CameraFrame copyWith(void Function(CameraFrame) updates) =>
      super.copyWith((message) => updates(message as CameraFrame))
          as CameraFrame;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use CameraFrame() / CameraFrame.new instead')
  static CameraFrame create() => CameraFrame._();
  static $pb.GeneratedMessage $_createMessage() => CameraFrame._();
  @$core.override
  CameraFrame createEmptyInstance() => CameraFrame._();
  @$core.pragma('dart2js:noInline')
  static CameraFrame getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CameraFrame>(
          CameraFrame.$_createMessage);
  static CameraFrame? _defaultInstance;

  /// Preview of the frame that was run, as JPEG.
  @$pb.TagNumber(1)
  $core.List<$core.int> get jpeg => $_getN(0);
  @$pb.TagNumber(1)
  set jpeg($core.List<$core.int> value) => $_setBytes(0, value);
  @$pb.TagNumber(1)
  $core.bool hasJpeg() => $_has(0);
  @$pb.TagNumber(1)
  void clearJpeg() => $_clearField(1);

  /// Predictions and timings for that frame.
  @$pb.TagNumber(2)
  $core.String get resultJson => $_getSZ(1);
  @$pb.TagNumber(2)
  set resultJson($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasResultJson() => $_has(1);
  @$pb.TagNumber(2)
  void clearResultJson() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get timestampUnixMs => $_getI64(2);
  @$pb.TagNumber(3)
  set timestampUnixMs($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTimestampUnixMs() => $_has(2);
  @$pb.TagNumber(3)
  void clearTimestampUnixMs() => $_clearField(3);

  /// Set instead of the above when a frame failed; the stream continues unless
  /// the call itself fails.
  @$pb.TagNumber(4)
  $core.String get error => $_getSZ(3);
  @$pb.TagNumber(4)
  set error($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasError() => $_has(3);
  @$pb.TagNumber(4)
  void clearError() => $_clearField(4);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
