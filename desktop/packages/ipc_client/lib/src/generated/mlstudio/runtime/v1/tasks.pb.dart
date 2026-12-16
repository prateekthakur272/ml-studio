// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/tasks.proto.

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
