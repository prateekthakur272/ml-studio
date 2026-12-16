// This is a generated file - do not edit.
//
// Generated from mlstudio/binder/v1/service_manager.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

class HealthRequest extends $pb.GeneratedMessage {
  factory HealthRequest({
    $core.String? requestId,
  }) {
    final result = HealthRequest._();
    if (requestId != null) result.requestId = requestId;
    return result;
  }

  HealthRequest._();

  factory HealthRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      HealthRequest()..mergeFromBuffer(data, registry);
  factory HealthRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      HealthRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'HealthRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.binder.v1'),
      createEmptyInstance: HealthRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HealthRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HealthRequest copyWith(void Function(HealthRequest) updates) =>
      super.copyWith((message) => updates(message as HealthRequest))
          as HealthRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use HealthRequest() / HealthRequest.new instead')
  static HealthRequest create() => HealthRequest._();
  static $pb.GeneratedMessage $_createMessage() => HealthRequest._();
  @$core.override
  HealthRequest createEmptyInstance() => HealthRequest._();
  @$core.pragma('dart2js:noInline')
  static HealthRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<HealthRequest>(
          HealthRequest.$_createMessage);
  static HealthRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);
}

class HealthResponse extends $pb.GeneratedMessage {
  factory HealthResponse({
    $core.String? workerVersion,
    $core.bool? ready,
    $core.int? protocolVersion,
    $core.String? pythonVersion,
    $core.String? pythonExecutable,
  }) {
    final result = HealthResponse._();
    if (workerVersion != null) result.workerVersion = workerVersion;
    if (ready != null) result.ready = ready;
    if (protocolVersion != null) result.protocolVersion = protocolVersion;
    if (pythonVersion != null) result.pythonVersion = pythonVersion;
    if (pythonExecutable != null) result.pythonExecutable = pythonExecutable;
    return result;
  }

  HealthResponse._();

  factory HealthResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      HealthResponse()..mergeFromBuffer(data, registry);
  factory HealthResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      HealthResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'HealthResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.binder.v1'),
      createEmptyInstance: HealthResponse.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'workerVersion')
    ..aOB(2, _omitFieldNames ? '' : 'ready')
    ..aI(3, _omitFieldNames ? '' : 'protocolVersion',
        fieldType: $pb.PbFieldType.OU3)
    ..aOS(4, _omitFieldNames ? '' : 'pythonVersion')
    ..aOS(5, _omitFieldNames ? '' : 'pythonExecutable')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HealthResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  HealthResponse copyWith(void Function(HealthResponse) updates) =>
      super.copyWith((message) => updates(message as HealthResponse))
          as HealthResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use HealthResponse() / HealthResponse.new instead')
  static HealthResponse create() => HealthResponse._();
  static $pb.GeneratedMessage $_createMessage() => HealthResponse._();
  @$core.override
  HealthResponse createEmptyInstance() => HealthResponse._();
  @$core.pragma('dart2js:noInline')
  static HealthResponse getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<HealthResponse>(
          HealthResponse.$_createMessage);
  static HealthResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get workerVersion => $_getSZ(0);
  @$pb.TagNumber(1)
  set workerVersion($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasWorkerVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearWorkerVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get ready => $_getBF(1);
  @$pb.TagNumber(2)
  set ready($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasReady() => $_has(1);
  @$pb.TagNumber(2)
  void clearReady() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get protocolVersion => $_getIZ(2);
  @$pb.TagNumber(3)
  set protocolVersion($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasProtocolVersion() => $_has(2);
  @$pb.TagNumber(3)
  void clearProtocolVersion() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get pythonVersion => $_getSZ(3);
  @$pb.TagNumber(4)
  set pythonVersion($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasPythonVersion() => $_has(3);
  @$pb.TagNumber(4)
  void clearPythonVersion() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get pythonExecutable => $_getSZ(4);
  @$pb.TagNumber(5)
  set pythonExecutable($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasPythonExecutable() => $_has(4);
  @$pb.TagNumber(5)
  void clearPythonExecutable() => $_clearField(5);
}

class CapabilitiesRequest extends $pb.GeneratedMessage {
  factory CapabilitiesRequest({
    $core.String? requestId,
  }) {
    final result = CapabilitiesRequest._();
    if (requestId != null) result.requestId = requestId;
    return result;
  }

  CapabilitiesRequest._();

  factory CapabilitiesRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CapabilitiesRequest()..mergeFromBuffer(data, registry);
  factory CapabilitiesRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CapabilitiesRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CapabilitiesRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.binder.v1'),
      createEmptyInstance: CapabilitiesRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CapabilitiesRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CapabilitiesRequest copyWith(void Function(CapabilitiesRequest) updates) =>
      super.copyWith((message) => updates(message as CapabilitiesRequest))
          as CapabilitiesRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core
      .Deprecated('Use CapabilitiesRequest() / CapabilitiesRequest.new instead')
  static CapabilitiesRequest create() => CapabilitiesRequest._();
  static $pb.GeneratedMessage $_createMessage() => CapabilitiesRequest._();
  @$core.override
  CapabilitiesRequest createEmptyInstance() => CapabilitiesRequest._();
  @$core.pragma('dart2js:noInline')
  static CapabilitiesRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CapabilitiesRequest>(
          CapabilitiesRequest.$_createMessage);
  static CapabilitiesRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);
}

class CapabilitiesResponse extends $pb.GeneratedMessage {
  factory CapabilitiesResponse({
    $core.Iterable<$core.String>? supportedFormats,
    $core.Iterable<$core.String>? supportedOperations,
    $core.Iterable<$core.String>? frameworks,
    $core.Iterable<FormatInfo>? formats,
  }) {
    final result = CapabilitiesResponse._();
    if (supportedFormats != null)
      result.supportedFormats.addAll(supportedFormats);
    if (supportedOperations != null)
      result.supportedOperations.addAll(supportedOperations);
    if (frameworks != null) result.frameworks.addAll(frameworks);
    if (formats != null) result.formats.addAll(formats);
    return result;
  }

  CapabilitiesResponse._();

  factory CapabilitiesResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CapabilitiesResponse()..mergeFromBuffer(data, registry);
  factory CapabilitiesResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CapabilitiesResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CapabilitiesResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.binder.v1'),
      createEmptyInstance: CapabilitiesResponse.$_createMessage)
    ..pPS(1, _omitFieldNames ? '' : 'supportedFormats')
    ..pPS(2, _omitFieldNames ? '' : 'supportedOperations')
    ..pPS(3, _omitFieldNames ? '' : 'frameworks')
    ..pPM<FormatInfo>(4, _omitFieldNames ? '' : 'formats',
        subBuilder: FormatInfo.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CapabilitiesResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CapabilitiesResponse copyWith(void Function(CapabilitiesResponse) updates) =>
      super.copyWith((message) => updates(message as CapabilitiesResponse))
          as CapabilitiesResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use CapabilitiesResponse() / CapabilitiesResponse.new instead')
  static CapabilitiesResponse create() => CapabilitiesResponse._();
  static $pb.GeneratedMessage $_createMessage() => CapabilitiesResponse._();
  @$core.override
  CapabilitiesResponse createEmptyInstance() => CapabilitiesResponse._();
  @$core.pragma('dart2js:noInline')
  static CapabilitiesResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CapabilitiesResponse>(
          CapabilitiesResponse.$_createMessage);
  static CapabilitiesResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<$core.String> get supportedFormats => $_getList(0);

  @$pb.TagNumber(2)
  $pb.PbList<$core.String> get supportedOperations => $_getList(1);

  @$pb.TagNumber(3)
  $pb.PbList<$core.String> get frameworks => $_getList(2);

  @$pb.TagNumber(4)
  $pb.PbList<FormatInfo> get formats => $_getList(3);
}

/// A model format the runtime can read, so clients need no table of their own.
class FormatInfo extends $pb.GeneratedMessage {
  factory FormatInfo({
    $core.String? id,
    $core.String? displayName,
    $core.Iterable<$core.String>? extensions,
    $core.String? artifactKind,
    $core.bool? canRun,
  }) {
    final result = FormatInfo._();
    if (id != null) result.id = id;
    if (displayName != null) result.displayName = displayName;
    if (extensions != null) result.extensions.addAll(extensions);
    if (artifactKind != null) result.artifactKind = artifactKind;
    if (canRun != null) result.canRun = canRun;
    return result;
  }

  FormatInfo._();

  factory FormatInfo.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      FormatInfo()..mergeFromBuffer(data, registry);
  factory FormatInfo.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      FormatInfo()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FormatInfo',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.binder.v1'),
      createEmptyInstance: FormatInfo.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'displayName')
    ..pPS(3, _omitFieldNames ? '' : 'extensions')
    ..aOS(4, _omitFieldNames ? '' : 'artifactKind')
    ..aOB(5, _omitFieldNames ? '' : 'canRun')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FormatInfo clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FormatInfo copyWith(void Function(FormatInfo) updates) =>
      super.copyWith((message) => updates(message as FormatInfo)) as FormatInfo;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use FormatInfo() / FormatInfo.new instead')
  static FormatInfo create() => FormatInfo._();
  static $pb.GeneratedMessage $_createMessage() => FormatInfo._();
  @$core.override
  FormatInfo createEmptyInstance() => FormatInfo._();
  @$core.pragma('dart2js:noInline')
  static FormatInfo getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FormatInfo>(FormatInfo.$_createMessage);
  static FormatInfo? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get displayName => $_getSZ(1);
  @$pb.TagNumber(2)
  set displayName($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDisplayName() => $_has(1);
  @$pb.TagNumber(2)
  void clearDisplayName() => $_clearField(2);

  /// Lowercase, with the dot.
  @$pb.TagNumber(3)
  $pb.PbList<$core.String> get extensions => $_getList(2);

  /// "complete" (graph and weights) or "weights_only".
  @$pb.TagNumber(4)
  $core.String get artifactKind => $_getSZ(3);
  @$pb.TagNumber(4)
  set artifactKind($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasArtifactKind() => $_has(3);
  @$pb.TagNumber(4)
  void clearArtifactKind() => $_clearField(4);

  /// Whether models of this format can be run.
  @$pb.TagNumber(5)
  $core.bool get canRun => $_getBF(4);
  @$pb.TagNumber(5)
  set canRun($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasCanRun() => $_has(4);
  @$pb.TagNumber(5)
  void clearCanRun() => $_clearField(5);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
