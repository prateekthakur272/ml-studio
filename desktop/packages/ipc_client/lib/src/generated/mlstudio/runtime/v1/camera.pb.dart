// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/camera.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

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

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
