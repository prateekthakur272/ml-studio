// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/inspector.proto.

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

  /// "complete" (graph and weights), "graph_only" or "weights_only".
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

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
