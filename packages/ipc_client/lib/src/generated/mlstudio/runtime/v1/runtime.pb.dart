// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/runtime.proto.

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
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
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
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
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
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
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
  }) {
    final result = CapabilitiesResponse._();
    if (supportedFormats != null)
      result.supportedFormats.addAll(supportedFormats);
    if (supportedOperations != null)
      result.supportedOperations.addAll(supportedOperations);
    if (frameworks != null) result.frameworks.addAll(frameworks);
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
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: CapabilitiesResponse.$_createMessage)
    ..pPS(1, _omitFieldNames ? '' : 'supportedFormats')
    ..pPS(2, _omitFieldNames ? '' : 'supportedOperations')
    ..pPS(3, _omitFieldNames ? '' : 'frameworks')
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
}

class InspectArtifactRequest extends $pb.GeneratedMessage {
  factory InspectArtifactRequest({
    $core.String? requestId,
    $core.String? path,
  }) {
    final result = InspectArtifactRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    return result;
  }

  InspectArtifactRequest._();

  factory InspectArtifactRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      InspectArtifactRequest()..mergeFromBuffer(data, registry);
  factory InspectArtifactRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      InspectArtifactRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'InspectArtifactRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: InspectArtifactRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InspectArtifactRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InspectArtifactRequest copyWith(
          void Function(InspectArtifactRequest) updates) =>
      super.copyWith((message) => updates(message as InspectArtifactRequest))
          as InspectArtifactRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use InspectArtifactRequest() / InspectArtifactRequest.new instead')
  static InspectArtifactRequest create() => InspectArtifactRequest._();
  static $pb.GeneratedMessage $_createMessage() => InspectArtifactRequest._();
  @$core.override
  InspectArtifactRequest createEmptyInstance() => InspectArtifactRequest._();
  @$core.pragma('dart2js:noInline')
  static InspectArtifactRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<InspectArtifactRequest>(
          InspectArtifactRequest.$_createMessage);
  static InspectArtifactRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  /// Absolute local path. The worker only reads it.
  @$pb.TagNumber(2)
  $core.String get path => $_getSZ(1);
  @$pb.TagNumber(2)
  set path($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPath() => $_has(1);
  @$pb.TagNumber(2)
  void clearPath() => $_clearField(2);
}

class InspectArtifactResponse extends $pb.GeneratedMessage {
  factory InspectArtifactResponse({
    $core.String? format,
    $core.String? artifactKind,
    $core.String? modelName,
    $core.String? framework,
    $core.String? frameworkVersion,
    $core.String? supportLevel,
    $core.Iterable<$core.String>? warnings,
    $fixnum.Int64? sizeBytes,
    $fixnum.Int64? nodeCount,
  }) {
    final result = InspectArtifactResponse._();
    if (format != null) result.format = format;
    if (artifactKind != null) result.artifactKind = artifactKind;
    if (modelName != null) result.modelName = modelName;
    if (framework != null) result.framework = framework;
    if (frameworkVersion != null) result.frameworkVersion = frameworkVersion;
    if (supportLevel != null) result.supportLevel = supportLevel;
    if (warnings != null) result.warnings.addAll(warnings);
    if (sizeBytes != null) result.sizeBytes = sizeBytes;
    if (nodeCount != null) result.nodeCount = nodeCount;
    return result;
  }

  InspectArtifactResponse._();

  factory InspectArtifactResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      InspectArtifactResponse()..mergeFromBuffer(data, registry);
  factory InspectArtifactResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      InspectArtifactResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'InspectArtifactResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: InspectArtifactResponse.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'format')
    ..aOS(2, _omitFieldNames ? '' : 'artifactKind')
    ..aOS(3, _omitFieldNames ? '' : 'modelName')
    ..aOS(4, _omitFieldNames ? '' : 'framework')
    ..aOS(5, _omitFieldNames ? '' : 'frameworkVersion')
    ..aOS(6, _omitFieldNames ? '' : 'supportLevel')
    ..pPS(7, _omitFieldNames ? '' : 'warnings')
    ..a<$fixnum.Int64>(
        8, _omitFieldNames ? '' : 'sizeBytes', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(
        9, _omitFieldNames ? '' : 'nodeCount', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InspectArtifactResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InspectArtifactResponse copyWith(
          void Function(InspectArtifactResponse) updates) =>
      super.copyWith((message) => updates(message as InspectArtifactResponse))
          as InspectArtifactResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use InspectArtifactResponse() / InspectArtifactResponse.new instead')
  static InspectArtifactResponse create() => InspectArtifactResponse._();
  static $pb.GeneratedMessage $_createMessage() => InspectArtifactResponse._();
  @$core.override
  InspectArtifactResponse createEmptyInstance() => InspectArtifactResponse._();
  @$core.pragma('dart2js:noInline')
  static InspectArtifactResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<InspectArtifactResponse>(
          InspectArtifactResponse.$_createMessage);
  static InspectArtifactResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get format => $_getSZ(0);
  @$pb.TagNumber(1)
  set format($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasFormat() => $_has(0);
  @$pb.TagNumber(1)
  void clearFormat() => $_clearField(1);

  /// "complete" (graph and weights) or "graph_only".
  @$pb.TagNumber(2)
  $core.String get artifactKind => $_getSZ(1);
  @$pb.TagNumber(2)
  set artifactKind($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasArtifactKind() => $_has(1);
  @$pb.TagNumber(2)
  void clearArtifactKind() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get modelName => $_getSZ(2);
  @$pb.TagNumber(3)
  set modelName($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasModelName() => $_has(2);
  @$pb.TagNumber(3)
  void clearModelName() => $_clearField(3);

  /// Producer as declared by the file; may be empty.
  @$pb.TagNumber(4)
  $core.String get framework => $_getSZ(3);
  @$pb.TagNumber(4)
  set framework($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasFramework() => $_has(3);
  @$pb.TagNumber(4)
  void clearFramework() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get frameworkVersion => $_getSZ(4);
  @$pb.TagNumber(5)
  set frameworkVersion($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasFrameworkVersion() => $_has(4);
  @$pb.TagNumber(5)
  void clearFrameworkVersion() => $_clearField(5);

  /// "full" or "partial".
  @$pb.TagNumber(6)
  $core.String get supportLevel => $_getSZ(5);
  @$pb.TagNumber(6)
  set supportLevel($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasSupportLevel() => $_has(5);
  @$pb.TagNumber(6)
  void clearSupportLevel() => $_clearField(6);

  @$pb.TagNumber(7)
  $pb.PbList<$core.String> get warnings => $_getList(6);

  @$pb.TagNumber(8)
  $fixnum.Int64 get sizeBytes => $_getI64(7);
  @$pb.TagNumber(8)
  set sizeBytes($fixnum.Int64 value) => $_setInt64(7, value);
  @$pb.TagNumber(8)
  $core.bool hasSizeBytes() => $_has(7);
  @$pb.TagNumber(8)
  void clearSizeBytes() => $_clearField(8);

  @$pb.TagNumber(9)
  $fixnum.Int64 get nodeCount => $_getI64(8);
  @$pb.TagNumber(9)
  set nodeCount($fixnum.Int64 value) => $_setInt64(8, value);
  @$pb.TagNumber(9)
  $core.bool hasNodeCount() => $_has(8);
  @$pb.TagNumber(9)
  void clearNodeCount() => $_clearField(9);
}

class GetGraphRequest extends $pb.GeneratedMessage {
  factory GetGraphRequest({
    $core.String? requestId,
    $core.String? path,
  }) {
    final result = GetGraphRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    return result;
  }

  GetGraphRequest._();

  factory GetGraphRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GetGraphRequest()..mergeFromBuffer(data, registry);
  factory GetGraphRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GetGraphRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GetGraphRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: GetGraphRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetGraphRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetGraphRequest copyWith(void Function(GetGraphRequest) updates) =>
      super.copyWith((message) => updates(message as GetGraphRequest))
          as GetGraphRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use GetGraphRequest() / GetGraphRequest.new instead')
  static GetGraphRequest create() => GetGraphRequest._();
  static $pb.GeneratedMessage $_createMessage() => GetGraphRequest._();
  @$core.override
  GetGraphRequest createEmptyInstance() => GetGraphRequest._();
  @$core.pragma('dart2js:noInline')
  static GetGraphRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetGraphRequest>(
          GetGraphRequest.$_createMessage);
  static GetGraphRequest? _defaultInstance;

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
}

class GraphChunk extends $pb.GeneratedMessage {
  factory GraphChunk({
    $core.List<$core.int>? data,
  }) {
    final result = GraphChunk._();
    if (data != null) result.data = data;
    return result;
  }

  GraphChunk._();

  factory GraphChunk.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GraphChunk()..mergeFromBuffer(data, registry);
  factory GraphChunk.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GraphChunk()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GraphChunk',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: GraphChunk.$_createMessage)
    ..a<$core.List<$core.int>>(
        1, _omitFieldNames ? '' : 'data', $pb.PbFieldType.OY)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GraphChunk clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GraphChunk copyWith(void Function(GraphChunk) updates) =>
      super.copyWith((message) => updates(message as GraphChunk)) as GraphChunk;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use GraphChunk() / GraphChunk.new instead')
  static GraphChunk create() => GraphChunk._();
  static $pb.GeneratedMessage $_createMessage() => GraphChunk._();
  @$core.override
  GraphChunk createEmptyInstance() => GraphChunk._();
  @$core.pragma('dart2js:noInline')
  static GraphChunk getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GraphChunk>(GraphChunk.$_createMessage);
  static GraphChunk? _defaultInstance;

  /// Consecutive pieces of one UTF-8 JSON document (schemas/model-ir).
  @$pb.TagNumber(1)
  $core.List<$core.int> get data => $_getN(0);
  @$pb.TagNumber(1)
  set data($core.List<$core.int> value) => $_setBytes(0, value);
  @$pb.TagNumber(1)
  $core.bool hasData() => $_has(0);
  @$pb.TagNumber(1)
  void clearData() => $_clearField(1);
}

class ReadTensorSliceRequest extends $pb.GeneratedMessage {
  factory ReadTensorSliceRequest({
    $core.String? requestId,
    $core.String? path,
    $core.String? tensorName,
    $core.Iterable<$fixnum.Int64>? starts,
    $core.Iterable<$fixnum.Int64>? lengths,
  }) {
    final result = ReadTensorSliceRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    if (tensorName != null) result.tensorName = tensorName;
    if (starts != null) result.starts.addAll(starts);
    if (lengths != null) result.lengths.addAll(lengths);
    return result;
  }

  ReadTensorSliceRequest._();

  factory ReadTensorSliceRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReadTensorSliceRequest()..mergeFromBuffer(data, registry);
  factory ReadTensorSliceRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReadTensorSliceRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ReadTensorSliceRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: ReadTensorSliceRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..aOS(3, _omitFieldNames ? '' : 'tensorName')
    ..p<$fixnum.Int64>(4, _omitFieldNames ? '' : 'starts', $pb.PbFieldType.K6)
    ..p<$fixnum.Int64>(5, _omitFieldNames ? '' : 'lengths', $pb.PbFieldType.K6)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadTensorSliceRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadTensorSliceRequest copyWith(
          void Function(ReadTensorSliceRequest) updates) =>
      super.copyWith((message) => updates(message as ReadTensorSliceRequest))
          as ReadTensorSliceRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use ReadTensorSliceRequest() / ReadTensorSliceRequest.new instead')
  static ReadTensorSliceRequest create() => ReadTensorSliceRequest._();
  static $pb.GeneratedMessage $_createMessage() => ReadTensorSliceRequest._();
  @$core.override
  ReadTensorSliceRequest createEmptyInstance() => ReadTensorSliceRequest._();
  @$core.pragma('dart2js:noInline')
  static ReadTensorSliceRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ReadTensorSliceRequest>(
          ReadTensorSliceRequest.$_createMessage);
  static ReadTensorSliceRequest? _defaultInstance;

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
  $core.String get tensorName => $_getSZ(2);
  @$pb.TagNumber(3)
  set tensorName($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTensorName() => $_has(2);
  @$pb.TagNumber(3)
  void clearTensorName() => $_clearField(3);

  /// One entry per dimension; both empty means the first elements in row-major
  /// order, up to the limit.
  @$pb.TagNumber(4)
  $pb.PbList<$fixnum.Int64> get starts => $_getList(3);

  @$pb.TagNumber(5)
  $pb.PbList<$fixnum.Int64> get lengths => $_getList(4);
}

class ReadTensorSliceResponse extends $pb.GeneratedMessage {
  factory ReadTensorSliceResponse({
    $core.String? dtype,
    $core.Iterable<$fixnum.Int64>? shape,
    $core.String? valuesJson,
    $core.bool? exact,
    $core.String? note,
  }) {
    final result = ReadTensorSliceResponse._();
    if (dtype != null) result.dtype = dtype;
    if (shape != null) result.shape.addAll(shape);
    if (valuesJson != null) result.valuesJson = valuesJson;
    if (exact != null) result.exact = exact;
    if (note != null) result.note = note;
    return result;
  }

  ReadTensorSliceResponse._();

  factory ReadTensorSliceResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReadTensorSliceResponse()..mergeFromBuffer(data, registry);
  factory ReadTensorSliceResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReadTensorSliceResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ReadTensorSliceResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: ReadTensorSliceResponse.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'dtype')
    ..p<$fixnum.Int64>(2, _omitFieldNames ? '' : 'shape', $pb.PbFieldType.K6)
    ..aOS(3, _omitFieldNames ? '' : 'valuesJson')
    ..aOB(4, _omitFieldNames ? '' : 'exact')
    ..aOS(5, _omitFieldNames ? '' : 'note')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadTensorSliceResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadTensorSliceResponse copyWith(
          void Function(ReadTensorSliceResponse) updates) =>
      super.copyWith((message) => updates(message as ReadTensorSliceResponse))
          as ReadTensorSliceResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use ReadTensorSliceResponse() / ReadTensorSliceResponse.new instead')
  static ReadTensorSliceResponse create() => ReadTensorSliceResponse._();
  static $pb.GeneratedMessage $_createMessage() => ReadTensorSliceResponse._();
  @$core.override
  ReadTensorSliceResponse createEmptyInstance() => ReadTensorSliceResponse._();
  @$core.pragma('dart2js:noInline')
  static ReadTensorSliceResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ReadTensorSliceResponse>(
          ReadTensorSliceResponse.$_createMessage);
  static ReadTensorSliceResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get dtype => $_getSZ(0);
  @$pb.TagNumber(1)
  set dtype($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDtype() => $_has(0);
  @$pb.TagNumber(1)
  void clearDtype() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<$fixnum.Int64> get shape => $_getList(1);

  /// Flat JSON array, row-major. At most 4096 elements.
  @$pb.TagNumber(3)
  $core.String get valuesJson => $_getSZ(2);
  @$pb.TagNumber(3)
  set valuesJson($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasValuesJson() => $_has(2);
  @$pb.TagNumber(3)
  void clearValuesJson() => $_clearField(3);

  /// False when values could not be represented exactly.
  @$pb.TagNumber(4)
  $core.bool get exact => $_getBF(3);
  @$pb.TagNumber(4)
  set exact($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasExact() => $_has(3);
  @$pb.TagNumber(4)
  void clearExact() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get note => $_getSZ(4);
  @$pb.TagNumber(5)
  set note($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasNote() => $_has(4);
  @$pb.TagNumber(5)
  void clearNote() => $_clearField(5);
}

class GetTensorStatsRequest extends $pb.GeneratedMessage {
  factory GetTensorStatsRequest({
    $core.String? requestId,
    $core.String? path,
    $core.String? tensorName,
  }) {
    final result = GetTensorStatsRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    if (tensorName != null) result.tensorName = tensorName;
    return result;
  }

  GetTensorStatsRequest._();

  factory GetTensorStatsRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GetTensorStatsRequest()..mergeFromBuffer(data, registry);
  factory GetTensorStatsRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GetTensorStatsRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GetTensorStatsRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: GetTensorStatsRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..aOS(3, _omitFieldNames ? '' : 'tensorName')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetTensorStatsRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetTensorStatsRequest copyWith(
          void Function(GetTensorStatsRequest) updates) =>
      super.copyWith((message) => updates(message as GetTensorStatsRequest))
          as GetTensorStatsRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use GetTensorStatsRequest() / GetTensorStatsRequest.new instead')
  static GetTensorStatsRequest create() => GetTensorStatsRequest._();
  static $pb.GeneratedMessage $_createMessage() => GetTensorStatsRequest._();
  @$core.override
  GetTensorStatsRequest createEmptyInstance() => GetTensorStatsRequest._();
  @$core.pragma('dart2js:noInline')
  static GetTensorStatsRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GetTensorStatsRequest>(
          GetTensorStatsRequest.$_createMessage);
  static GetTensorStatsRequest? _defaultInstance;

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
  $core.String get tensorName => $_getSZ(2);
  @$pb.TagNumber(3)
  set tensorName($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTensorName() => $_has(2);
  @$pb.TagNumber(3)
  void clearTensorName() => $_clearField(3);
}

class GetTensorStatsResponse extends $pb.GeneratedMessage {
  factory GetTensorStatsResponse({
    $core.String? statsJson,
  }) {
    final result = GetTensorStatsResponse._();
    if (statsJson != null) result.statsJson = statsJson;
    return result;
  }

  GetTensorStatsResponse._();

  factory GetTensorStatsResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GetTensorStatsResponse()..mergeFromBuffer(data, registry);
  factory GetTensorStatsResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GetTensorStatsResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GetTensorStatsResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: GetTensorStatsResponse.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'statsJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetTensorStatsResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetTensorStatsResponse copyWith(
          void Function(GetTensorStatsResponse) updates) =>
      super.copyWith((message) => updates(message as GetTensorStatsResponse))
          as GetTensorStatsResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use GetTensorStatsResponse() / GetTensorStatsResponse.new instead')
  static GetTensorStatsResponse create() => GetTensorStatsResponse._();
  static $pb.GeneratedMessage $_createMessage() => GetTensorStatsResponse._();
  @$core.override
  GetTensorStatsResponse createEmptyInstance() => GetTensorStatsResponse._();
  @$core.pragma('dart2js:noInline')
  static GetTensorStatsResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GetTensorStatsResponse>(
          GetTensorStatsResponse.$_createMessage);
  static GetTensorStatsResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get statsJson => $_getSZ(0);
  @$pb.TagNumber(1)
  set statsJson($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasStatsJson() => $_has(0);
  @$pb.TagNumber(1)
  void clearStatsJson() => $_clearField(1);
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

  /// Absolute path of an ONNX model.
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

class ListCamerasRequest extends $pb.GeneratedMessage {
  factory ListCamerasRequest({
    $core.String? requestId,
  }) {
    final result = ListCamerasRequest._();
    if (requestId != null) result.requestId = requestId;
    return result;
  }

  ListCamerasRequest._();

  factory ListCamerasRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListCamerasRequest()..mergeFromBuffer(data, registry);
  factory ListCamerasRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListCamerasRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ListCamerasRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: ListCamerasRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListCamerasRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListCamerasRequest copyWith(void Function(ListCamerasRequest) updates) =>
      super.copyWith((message) => updates(message as ListCamerasRequest))
          as ListCamerasRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ListCamerasRequest() / ListCamerasRequest.new instead')
  static ListCamerasRequest create() => ListCamerasRequest._();
  static $pb.GeneratedMessage $_createMessage() => ListCamerasRequest._();
  @$core.override
  ListCamerasRequest createEmptyInstance() => ListCamerasRequest._();
  @$core.pragma('dart2js:noInline')
  static ListCamerasRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ListCamerasRequest>(
          ListCamerasRequest.$_createMessage);
  static ListCamerasRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);
}

class CameraInfo extends $pb.GeneratedMessage {
  factory CameraInfo({
    $core.int? index,
    $core.String? name,
  }) {
    final result = CameraInfo._();
    if (index != null) result.index = index;
    if (name != null) result.name = name;
    return result;
  }

  CameraInfo._();

  factory CameraInfo.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CameraInfo()..mergeFromBuffer(data, registry);
  factory CameraInfo.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CameraInfo()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CameraInfo',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: CameraInfo.$_createMessage)
    ..aI(1, _omitFieldNames ? '' : 'index')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CameraInfo clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CameraInfo copyWith(void Function(CameraInfo) updates) =>
      super.copyWith((message) => updates(message as CameraInfo)) as CameraInfo;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use CameraInfo() / CameraInfo.new instead')
  static CameraInfo create() => CameraInfo._();
  static $pb.GeneratedMessage $_createMessage() => CameraInfo._();
  @$core.override
  CameraInfo createEmptyInstance() => CameraInfo._();
  @$core.pragma('dart2js:noInline')
  static CameraInfo getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CameraInfo>(CameraInfo.$_createMessage);
  static CameraInfo? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get index => $_getIZ(0);
  @$pb.TagNumber(1)
  set index($core.int value) => $_setSignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasIndex() => $_has(0);
  @$pb.TagNumber(1)
  void clearIndex() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);
}

class ListCamerasResponse extends $pb.GeneratedMessage {
  factory ListCamerasResponse({
    $core.Iterable<CameraInfo>? cameras,
    $core.String? problem,
  }) {
    final result = ListCamerasResponse._();
    if (cameras != null) result.cameras.addAll(cameras);
    if (problem != null) result.problem = problem;
    return result;
  }

  ListCamerasResponse._();

  factory ListCamerasResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListCamerasResponse()..mergeFromBuffer(data, registry);
  factory ListCamerasResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListCamerasResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ListCamerasResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: ListCamerasResponse.$_createMessage)
    ..pPM<CameraInfo>(1, _omitFieldNames ? '' : 'cameras',
        subBuilder: CameraInfo.$_createMessage)
    ..aOS(2, _omitFieldNames ? '' : 'problem')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListCamerasResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListCamerasResponse copyWith(void Function(ListCamerasResponse) updates) =>
      super.copyWith((message) => updates(message as ListCamerasResponse))
          as ListCamerasResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core
      .Deprecated('Use ListCamerasResponse() / ListCamerasResponse.new instead')
  static ListCamerasResponse create() => ListCamerasResponse._();
  static $pb.GeneratedMessage $_createMessage() => ListCamerasResponse._();
  @$core.override
  ListCamerasResponse createEmptyInstance() => ListCamerasResponse._();
  @$core.pragma('dart2js:noInline')
  static ListCamerasResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ListCamerasResponse>(
          ListCamerasResponse.$_createMessage);
  static ListCamerasResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<CameraInfo> get cameras => $_getList(0);

  /// Why no camera can be used (missing package, permission), if so.
  @$pb.TagNumber(2)
  $core.String get problem => $_getSZ(1);
  @$pb.TagNumber(2)
  set problem($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasProblem() => $_has(1);
  @$pb.TagNumber(2)
  void clearProblem() => $_clearField(2);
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

class StartTaskRequest extends $pb.GeneratedMessage {
  factory StartTaskRequest({
    $core.String? requestId,
    $core.String? taskId,
    $core.String? taskType,
    $core.List<$core.int>? configurationJson,
  }) {
    final result = StartTaskRequest._();
    if (requestId != null) result.requestId = requestId;
    if (taskId != null) result.taskId = taskId;
    if (taskType != null) result.taskType = taskType;
    if (configurationJson != null) result.configurationJson = configurationJson;
    return result;
  }

  StartTaskRequest._();

  factory StartTaskRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StartTaskRequest()..mergeFromBuffer(data, registry);
  factory StartTaskRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StartTaskRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'StartTaskRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: StartTaskRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'taskId')
    ..aOS(3, _omitFieldNames ? '' : 'taskType')
    ..a<$core.List<$core.int>>(
        4, _omitFieldNames ? '' : 'configurationJson', $pb.PbFieldType.OY)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StartTaskRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StartTaskRequest copyWith(void Function(StartTaskRequest) updates) =>
      super.copyWith((message) => updates(message as StartTaskRequest))
          as StartTaskRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use StartTaskRequest() / StartTaskRequest.new instead')
  static StartTaskRequest create() => StartTaskRequest._();
  static $pb.GeneratedMessage $_createMessage() => StartTaskRequest._();
  @$core.override
  StartTaskRequest createEmptyInstance() => StartTaskRequest._();
  @$core.pragma('dart2js:noInline')
  static StartTaskRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<StartTaskRequest>(
          StartTaskRequest.$_createMessage);
  static StartTaskRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  /// Chosen by the client so it can be persisted before the call.
  @$pb.TagNumber(2)
  $core.String get taskId => $_getSZ(1);
  @$pb.TagNumber(2)
  set taskId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTaskId() => $_has(1);
  @$pb.TagNumber(2)
  void clearTaskId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get taskType => $_getSZ(2);
  @$pb.TagNumber(3)
  set taskType($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTaskType() => $_has(2);
  @$pb.TagNumber(3)
  void clearTaskType() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.List<$core.int> get configurationJson => $_getN(3);
  @$pb.TagNumber(4)
  set configurationJson($core.List<$core.int> value) => $_setBytes(3, value);
  @$pb.TagNumber(4)
  $core.bool hasConfigurationJson() => $_has(3);
  @$pb.TagNumber(4)
  void clearConfigurationJson() => $_clearField(4);
}

class StartTaskResponse extends $pb.GeneratedMessage {
  factory StartTaskResponse({
    $core.String? taskId,
    $core.String? status,
  }) {
    final result = StartTaskResponse._();
    if (taskId != null) result.taskId = taskId;
    if (status != null) result.status = status;
    return result;
  }

  StartTaskResponse._();

  factory StartTaskResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StartTaskResponse()..mergeFromBuffer(data, registry);
  factory StartTaskResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StartTaskResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'StartTaskResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: StartTaskResponse.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'taskId')
    ..aOS(2, _omitFieldNames ? '' : 'status')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StartTaskResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StartTaskResponse copyWith(void Function(StartTaskResponse) updates) =>
      super.copyWith((message) => updates(message as StartTaskResponse))
          as StartTaskResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use StartTaskResponse() / StartTaskResponse.new instead')
  static StartTaskResponse create() => StartTaskResponse._();
  static $pb.GeneratedMessage $_createMessage() => StartTaskResponse._();
  @$core.override
  StartTaskResponse createEmptyInstance() => StartTaskResponse._();
  @$core.pragma('dart2js:noInline')
  static StartTaskResponse getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<StartTaskResponse>(
          StartTaskResponse.$_createMessage);
  static StartTaskResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get taskId => $_getSZ(0);
  @$pb.TagNumber(1)
  set taskId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasTaskId() => $_has(0);
  @$pb.TagNumber(1)
  void clearTaskId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get status => $_getSZ(1);
  @$pb.TagNumber(2)
  set status($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasStatus() => $_has(1);
  @$pb.TagNumber(2)
  void clearStatus() => $_clearField(2);
}

class CancelTaskRequest extends $pb.GeneratedMessage {
  factory CancelTaskRequest({
    $core.String? requestId,
    $core.String? taskId,
  }) {
    final result = CancelTaskRequest._();
    if (requestId != null) result.requestId = requestId;
    if (taskId != null) result.taskId = taskId;
    return result;
  }

  CancelTaskRequest._();

  factory CancelTaskRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CancelTaskRequest()..mergeFromBuffer(data, registry);
  factory CancelTaskRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CancelTaskRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CancelTaskRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: CancelTaskRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'taskId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CancelTaskRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CancelTaskRequest copyWith(void Function(CancelTaskRequest) updates) =>
      super.copyWith((message) => updates(message as CancelTaskRequest))
          as CancelTaskRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use CancelTaskRequest() / CancelTaskRequest.new instead')
  static CancelTaskRequest create() => CancelTaskRequest._();
  static $pb.GeneratedMessage $_createMessage() => CancelTaskRequest._();
  @$core.override
  CancelTaskRequest createEmptyInstance() => CancelTaskRequest._();
  @$core.pragma('dart2js:noInline')
  static CancelTaskRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CancelTaskRequest>(
          CancelTaskRequest.$_createMessage);
  static CancelTaskRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get taskId => $_getSZ(1);
  @$pb.TagNumber(2)
  set taskId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTaskId() => $_has(1);
  @$pb.TagNumber(2)
  void clearTaskId() => $_clearField(2);
}

class CancelTaskResponse extends $pb.GeneratedMessage {
  factory CancelTaskResponse({
    $core.bool? accepted,
  }) {
    final result = CancelTaskResponse._();
    if (accepted != null) result.accepted = accepted;
    return result;
  }

  CancelTaskResponse._();

  factory CancelTaskResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CancelTaskResponse()..mergeFromBuffer(data, registry);
  factory CancelTaskResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CancelTaskResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CancelTaskResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: CancelTaskResponse.$_createMessage)
    ..aOB(1, _omitFieldNames ? '' : 'accepted')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CancelTaskResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CancelTaskResponse copyWith(void Function(CancelTaskResponse) updates) =>
      super.copyWith((message) => updates(message as CancelTaskResponse))
          as CancelTaskResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use CancelTaskResponse() / CancelTaskResponse.new instead')
  static CancelTaskResponse create() => CancelTaskResponse._();
  static $pb.GeneratedMessage $_createMessage() => CancelTaskResponse._();
  @$core.override
  CancelTaskResponse createEmptyInstance() => CancelTaskResponse._();
  @$core.pragma('dart2js:noInline')
  static CancelTaskResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CancelTaskResponse>(
          CancelTaskResponse.$_createMessage);
  static CancelTaskResponse? _defaultInstance;

  /// False when the task is unknown. Cancelling a finished task is accepted.
  @$pb.TagNumber(1)
  $core.bool get accepted => $_getBF(0);
  @$pb.TagNumber(1)
  set accepted($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasAccepted() => $_has(0);
  @$pb.TagNumber(1)
  void clearAccepted() => $_clearField(1);
}

class StreamTaskEventsRequest extends $pb.GeneratedMessage {
  factory StreamTaskEventsRequest({
    $core.String? taskId,
  }) {
    final result = StreamTaskEventsRequest._();
    if (taskId != null) result.taskId = taskId;
    return result;
  }

  StreamTaskEventsRequest._();

  factory StreamTaskEventsRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StreamTaskEventsRequest()..mergeFromBuffer(data, registry);
  factory StreamTaskEventsRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StreamTaskEventsRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'StreamTaskEventsRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: StreamTaskEventsRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'taskId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StreamTaskEventsRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StreamTaskEventsRequest copyWith(
          void Function(StreamTaskEventsRequest) updates) =>
      super.copyWith((message) => updates(message as StreamTaskEventsRequest))
          as StreamTaskEventsRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use StreamTaskEventsRequest() / StreamTaskEventsRequest.new instead')
  static StreamTaskEventsRequest create() => StreamTaskEventsRequest._();
  static $pb.GeneratedMessage $_createMessage() => StreamTaskEventsRequest._();
  @$core.override
  StreamTaskEventsRequest createEmptyInstance() => StreamTaskEventsRequest._();
  @$core.pragma('dart2js:noInline')
  static StreamTaskEventsRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<StreamTaskEventsRequest>(
          StreamTaskEventsRequest.$_createMessage);
  static StreamTaskEventsRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get taskId => $_getSZ(0);
  @$pb.TagNumber(1)
  set taskId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasTaskId() => $_has(0);
  @$pb.TagNumber(1)
  void clearTaskId() => $_clearField(1);
}

class TaskEvent extends $pb.GeneratedMessage {
  factory TaskEvent({
    $core.String? taskId,
    $core.String? eventType,
    $fixnum.Int64? timestampUnixMs,
    $core.List<$core.int>? payloadJson,
  }) {
    final result = TaskEvent._();
    if (taskId != null) result.taskId = taskId;
    if (eventType != null) result.eventType = eventType;
    if (timestampUnixMs != null) result.timestampUnixMs = timestampUnixMs;
    if (payloadJson != null) result.payloadJson = payloadJson;
    return result;
  }

  TaskEvent._();

  factory TaskEvent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      TaskEvent()..mergeFromBuffer(data, registry);
  factory TaskEvent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      TaskEvent()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'TaskEvent',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: TaskEvent.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'taskId')
    ..aOS(2, _omitFieldNames ? '' : 'eventType')
    ..aInt64(3, _omitFieldNames ? '' : 'timestampUnixMs')
    ..a<$core.List<$core.int>>(
        4, _omitFieldNames ? '' : 'payloadJson', $pb.PbFieldType.OY)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskEvent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TaskEvent copyWith(void Function(TaskEvent) updates) =>
      super.copyWith((message) => updates(message as TaskEvent)) as TaskEvent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use TaskEvent() / TaskEvent.new instead')
  static TaskEvent create() => TaskEvent._();
  static $pb.GeneratedMessage $_createMessage() => TaskEvent._();
  @$core.override
  TaskEvent createEmptyInstance() => TaskEvent._();
  @$core.pragma('dart2js:noInline')
  static TaskEvent getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<TaskEvent>(TaskEvent.$_createMessage);
  static TaskEvent? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get taskId => $_getSZ(0);
  @$pb.TagNumber(1)
  set taskId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasTaskId() => $_has(0);
  @$pb.TagNumber(1)
  void clearTaskId() => $_clearField(1);

  /// "status" or "progress".
  @$pb.TagNumber(2)
  $core.String get eventType => $_getSZ(1);
  @$pb.TagNumber(2)
  set eventType($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasEventType() => $_has(1);
  @$pb.TagNumber(2)
  void clearEventType() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get timestampUnixMs => $_getI64(2);
  @$pb.TagNumber(3)
  set timestampUnixMs($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasTimestampUnixMs() => $_has(2);
  @$pb.TagNumber(3)
  void clearTimestampUnixMs() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.List<$core.int> get payloadJson => $_getN(3);
  @$pb.TagNumber(4)
  set payloadJson($core.List<$core.int> value) => $_setBytes(3, value);
  @$pb.TagNumber(4)
  $core.bool hasPayloadJson() => $_has(3);
  @$pb.TagNumber(4)
  void clearPayloadJson() => $_clearField(4);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
