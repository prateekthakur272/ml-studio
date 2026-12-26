// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/dataset.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

class DescribeDatasetRequest extends $pb.GeneratedMessage {
  factory DescribeDatasetRequest({
    $core.String? requestId,
    $core.String? path,
    $core.String? optionsJson,
    $core.bool? refresh,
  }) {
    final result = DescribeDatasetRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    if (optionsJson != null) result.optionsJson = optionsJson;
    if (refresh != null) result.refresh = refresh;
    return result;
  }

  DescribeDatasetRequest._();

  factory DescribeDatasetRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      DescribeDatasetRequest()..mergeFromBuffer(data, registry);
  factory DescribeDatasetRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      DescribeDatasetRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DescribeDatasetRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: DescribeDatasetRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..aOS(3, _omitFieldNames ? '' : 'optionsJson')
    ..aOB(4, _omitFieldNames ? '' : 'refresh')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DescribeDatasetRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DescribeDatasetRequest copyWith(
          void Function(DescribeDatasetRequest) updates) =>
      super.copyWith((message) => updates(message as DescribeDatasetRequest))
          as DescribeDatasetRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use DescribeDatasetRequest() / DescribeDatasetRequest.new instead')
  static DescribeDatasetRequest create() => DescribeDatasetRequest._();
  static $pb.GeneratedMessage $_createMessage() => DescribeDatasetRequest._();
  @$core.override
  DescribeDatasetRequest createEmptyInstance() => DescribeDatasetRequest._();
  @$core.pragma('dart2js:noInline')
  static DescribeDatasetRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DescribeDatasetRequest>(
          DescribeDatasetRequest.$_createMessage);
  static DescribeDatasetRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get requestId => $_getSZ(0);
  @$pb.TagNumber(1)
  set requestId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  /// Absolute path of the dataset folder, or of its COCO or CSV file.
  @$pb.TagNumber(2)
  $core.String get path => $_getSZ(1);
  @$pb.TagNumber(2)
  set path($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPath() => $_has(1);
  @$pb.TagNumber(2)
  void clearPath() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get optionsJson => $_getSZ(2);
  @$pb.TagNumber(3)
  set optionsJson($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasOptionsJson() => $_has(2);
  @$pb.TagNumber(3)
  void clearOptionsJson() => $_clearField(3);

  /// Read the files again rather than use what was read before.
  @$pb.TagNumber(4)
  $core.bool get refresh => $_getBF(3);
  @$pb.TagNumber(4)
  set refresh($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasRefresh() => $_has(3);
  @$pb.TagNumber(4)
  void clearRefresh() => $_clearField(4);
}

class DescribeDatasetResponse extends $pb.GeneratedMessage {
  factory DescribeDatasetResponse({
    $core.String? descriptionJson,
  }) {
    final result = DescribeDatasetResponse._();
    if (descriptionJson != null) result.descriptionJson = descriptionJson;
    return result;
  }

  DescribeDatasetResponse._();

  factory DescribeDatasetResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      DescribeDatasetResponse()..mergeFromBuffer(data, registry);
  factory DescribeDatasetResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      DescribeDatasetResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DescribeDatasetResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: DescribeDatasetResponse.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'descriptionJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DescribeDatasetResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DescribeDatasetResponse copyWith(
          void Function(DescribeDatasetResponse) updates) =>
      super.copyWith((message) => updates(message as DescribeDatasetResponse))
          as DescribeDatasetResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use DescribeDatasetResponse() / DescribeDatasetResponse.new instead')
  static DescribeDatasetResponse create() => DescribeDatasetResponse._();
  static $pb.GeneratedMessage $_createMessage() => DescribeDatasetResponse._();
  @$core.override
  DescribeDatasetResponse createEmptyInstance() => DescribeDatasetResponse._();
  @$core.pragma('dart2js:noInline')
  static DescribeDatasetResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DescribeDatasetResponse>(
          DescribeDatasetResponse.$_createMessage);
  static DescribeDatasetResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get descriptionJson => $_getSZ(0);
  @$pb.TagNumber(1)
  set descriptionJson($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDescriptionJson() => $_has(0);
  @$pb.TagNumber(1)
  void clearDescriptionJson() => $_clearField(1);
}

class ListSamplesRequest extends $pb.GeneratedMessage {
  factory ListSamplesRequest({
    $core.String? requestId,
    $core.String? path,
    $core.String? optionsJson,
    $core.String? split,
    $core.int? classIndex,
    $core.bool? problemsOnly,
    $core.int? offset,
    $core.int? limit,
  }) {
    final result = ListSamplesRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    if (optionsJson != null) result.optionsJson = optionsJson;
    if (split != null) result.split = split;
    if (classIndex != null) result.classIndex = classIndex;
    if (problemsOnly != null) result.problemsOnly = problemsOnly;
    if (offset != null) result.offset = offset;
    if (limit != null) result.limit = limit;
    return result;
  }

  ListSamplesRequest._();

  factory ListSamplesRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListSamplesRequest()..mergeFromBuffer(data, registry);
  factory ListSamplesRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListSamplesRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ListSamplesRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: ListSamplesRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..aOS(3, _omitFieldNames ? '' : 'optionsJson')
    ..aOS(4, _omitFieldNames ? '' : 'split')
    ..aI(5, _omitFieldNames ? '' : 'classIndex')
    ..aOB(6, _omitFieldNames ? '' : 'problemsOnly')
    ..aI(7, _omitFieldNames ? '' : 'offset', fieldType: $pb.PbFieldType.OU3)
    ..aI(8, _omitFieldNames ? '' : 'limit', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListSamplesRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListSamplesRequest copyWith(void Function(ListSamplesRequest) updates) =>
      super.copyWith((message) => updates(message as ListSamplesRequest))
          as ListSamplesRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ListSamplesRequest() / ListSamplesRequest.new instead')
  static ListSamplesRequest create() => ListSamplesRequest._();
  static $pb.GeneratedMessage $_createMessage() => ListSamplesRequest._();
  @$core.override
  ListSamplesRequest createEmptyInstance() => ListSamplesRequest._();
  @$core.pragma('dart2js:noInline')
  static ListSamplesRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ListSamplesRequest>(
          ListSamplesRequest.$_createMessage);
  static ListSamplesRequest? _defaultInstance;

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
  $core.String get optionsJson => $_getSZ(2);
  @$pb.TagNumber(3)
  set optionsJson($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasOptionsJson() => $_has(2);
  @$pb.TagNumber(3)
  void clearOptionsJson() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get split => $_getSZ(3);
  @$pb.TagNumber(4)
  set split($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasSplit() => $_has(3);
  @$pb.TagNumber(4)
  void clearSplit() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get classIndex => $_getIZ(4);
  @$pb.TagNumber(5)
  set classIndex($core.int value) => $_setSignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasClassIndex() => $_has(4);
  @$pb.TagNumber(5)
  void clearClassIndex() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.bool get problemsOnly => $_getBF(5);
  @$pb.TagNumber(6)
  set problemsOnly($core.bool value) => $_setBool(5, value);
  @$pb.TagNumber(6)
  $core.bool hasProblemsOnly() => $_has(5);
  @$pb.TagNumber(6)
  void clearProblemsOnly() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.int get offset => $_getIZ(6);
  @$pb.TagNumber(7)
  set offset($core.int value) => $_setUnsignedInt32(6, value);
  @$pb.TagNumber(7)
  $core.bool hasOffset() => $_has(6);
  @$pb.TagNumber(7)
  void clearOffset() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.int get limit => $_getIZ(7);
  @$pb.TagNumber(8)
  set limit($core.int value) => $_setUnsignedInt32(7, value);
  @$pb.TagNumber(8)
  $core.bool hasLimit() => $_has(7);
  @$pb.TagNumber(8)
  void clearLimit() => $_clearField(8);
}

class ListSamplesResponse extends $pb.GeneratedMessage {
  factory ListSamplesResponse({
    $core.String? pageJson,
  }) {
    final result = ListSamplesResponse._();
    if (pageJson != null) result.pageJson = pageJson;
    return result;
  }

  ListSamplesResponse._();

  factory ListSamplesResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListSamplesResponse()..mergeFromBuffer(data, registry);
  factory ListSamplesResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListSamplesResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ListSamplesResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: ListSamplesResponse.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'pageJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListSamplesResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListSamplesResponse copyWith(void Function(ListSamplesResponse) updates) =>
      super.copyWith((message) => updates(message as ListSamplesResponse))
          as ListSamplesResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core
      .Deprecated('Use ListSamplesResponse() / ListSamplesResponse.new instead')
  static ListSamplesResponse create() => ListSamplesResponse._();
  static $pb.GeneratedMessage $_createMessage() => ListSamplesResponse._();
  @$core.override
  ListSamplesResponse createEmptyInstance() => ListSamplesResponse._();
  @$core.pragma('dart2js:noInline')
  static ListSamplesResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ListSamplesResponse>(
          ListSamplesResponse.$_createMessage);
  static ListSamplesResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get pageJson => $_getSZ(0);
  @$pb.TagNumber(1)
  set pageJson($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasPageJson() => $_has(0);
  @$pb.TagNumber(1)
  void clearPageJson() => $_clearField(1);
}

class ReadSampleRequest extends $pb.GeneratedMessage {
  factory ReadSampleRequest({
    $core.String? requestId,
    $core.String? path,
    $core.String? optionsJson,
    $core.int? sampleId,
    $core.int? maxSide,
  }) {
    final result = ReadSampleRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    if (optionsJson != null) result.optionsJson = optionsJson;
    if (sampleId != null) result.sampleId = sampleId;
    if (maxSide != null) result.maxSide = maxSide;
    return result;
  }

  ReadSampleRequest._();

  factory ReadSampleRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReadSampleRequest()..mergeFromBuffer(data, registry);
  factory ReadSampleRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReadSampleRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ReadSampleRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: ReadSampleRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..aOS(3, _omitFieldNames ? '' : 'optionsJson')
    ..aI(4, _omitFieldNames ? '' : 'sampleId', fieldType: $pb.PbFieldType.OU3)
    ..aI(5, _omitFieldNames ? '' : 'maxSide', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadSampleRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadSampleRequest copyWith(void Function(ReadSampleRequest) updates) =>
      super.copyWith((message) => updates(message as ReadSampleRequest))
          as ReadSampleRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ReadSampleRequest() / ReadSampleRequest.new instead')
  static ReadSampleRequest create() => ReadSampleRequest._();
  static $pb.GeneratedMessage $_createMessage() => ReadSampleRequest._();
  @$core.override
  ReadSampleRequest createEmptyInstance() => ReadSampleRequest._();
  @$core.pragma('dart2js:noInline')
  static ReadSampleRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ReadSampleRequest>(
          ReadSampleRequest.$_createMessage);
  static ReadSampleRequest? _defaultInstance;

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
  $core.String get optionsJson => $_getSZ(2);
  @$pb.TagNumber(3)
  set optionsJson($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasOptionsJson() => $_has(2);
  @$pb.TagNumber(3)
  void clearOptionsJson() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get sampleId => $_getIZ(3);
  @$pb.TagNumber(4)
  set sampleId($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasSampleId() => $_has(3);
  @$pb.TagNumber(4)
  void clearSampleId() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get maxSide => $_getIZ(4);
  @$pb.TagNumber(5)
  set maxSide($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasMaxSide() => $_has(4);
  @$pb.TagNumber(5)
  void clearMaxSide() => $_clearField(5);
}

class ReadSampleResponse extends $pb.GeneratedMessage {
  factory ReadSampleResponse({
    $core.List<$core.int>? image,
    $core.String? sampleJson,
  }) {
    final result = ReadSampleResponse._();
    if (image != null) result.image = image;
    if (sampleJson != null) result.sampleJson = sampleJson;
    return result;
  }

  ReadSampleResponse._();

  factory ReadSampleResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReadSampleResponse()..mergeFromBuffer(data, registry);
  factory ReadSampleResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReadSampleResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ReadSampleResponse',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: ReadSampleResponse.$_createMessage)
    ..a<$core.List<$core.int>>(
        1, _omitFieldNames ? '' : 'image', $pb.PbFieldType.OY)
    ..aOS(2, _omitFieldNames ? '' : 'sampleJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadSampleResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadSampleResponse copyWith(void Function(ReadSampleResponse) updates) =>
      super.copyWith((message) => updates(message as ReadSampleResponse))
          as ReadSampleResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ReadSampleResponse() / ReadSampleResponse.new instead')
  static ReadSampleResponse create() => ReadSampleResponse._();
  static $pb.GeneratedMessage $_createMessage() => ReadSampleResponse._();
  @$core.override
  ReadSampleResponse createEmptyInstance() => ReadSampleResponse._();
  @$core.pragma('dart2js:noInline')
  static ReadSampleResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ReadSampleResponse>(
          ReadSampleResponse.$_createMessage);
  static ReadSampleResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get image => $_getN(0);
  @$pb.TagNumber(1)
  set image($core.List<$core.int> value) => $_setBytes(0, value);
  @$pb.TagNumber(1)
  $core.bool hasImage() => $_has(0);
  @$pb.TagNumber(1)
  void clearImage() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get sampleJson => $_getSZ(1);
  @$pb.TagNumber(2)
  set sampleJson($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSampleJson() => $_has(1);
  @$pb.TagNumber(2)
  void clearSampleJson() => $_clearField(2);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
