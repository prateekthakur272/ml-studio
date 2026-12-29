// This is a generated file - do not edit.
//
// Generated from mlstudio/runtime/v1/notebook.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

class KernelRequest extends $pb.GeneratedMessage {
  factory KernelRequest({
    $core.String? requestId,
    $core.String? path,
  }) {
    final result = KernelRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    return result;
  }

  KernelRequest._();

  factory KernelRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      KernelRequest()..mergeFromBuffer(data, registry);
  factory KernelRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      KernelRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'KernelRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: KernelRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  KernelRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  KernelRequest copyWith(void Function(KernelRequest) updates) =>
      super.copyWith((message) => updates(message as KernelRequest))
          as KernelRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use KernelRequest() / KernelRequest.new instead')
  static KernelRequest create() => KernelRequest._();
  static $pb.GeneratedMessage $_createMessage() => KernelRequest._();
  @$core.override
  KernelRequest createEmptyInstance() => KernelRequest._();
  @$core.pragma('dart2js:noInline')
  static KernelRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<KernelRequest>(
          KernelRequest.$_createMessage);
  static KernelRequest? _defaultInstance;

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

class StartKernelRequest extends $pb.GeneratedMessage {
  factory StartKernelRequest({
    $core.String? requestId,
    $core.String? path,
    $core.String? python,
    $core.String? workingDir,
    $core.String? envJson,
    $core.String? sandboxJson,
  }) {
    final result = StartKernelRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    if (python != null) result.python = python;
    if (workingDir != null) result.workingDir = workingDir;
    if (envJson != null) result.envJson = envJson;
    if (sandboxJson != null) result.sandboxJson = sandboxJson;
    return result;
  }

  StartKernelRequest._();

  factory StartKernelRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StartKernelRequest()..mergeFromBuffer(data, registry);
  factory StartKernelRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StartKernelRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'StartKernelRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: StartKernelRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..aOS(3, _omitFieldNames ? '' : 'python')
    ..aOS(4, _omitFieldNames ? '' : 'workingDir')
    ..aOS(5, _omitFieldNames ? '' : 'envJson')
    ..aOS(6, _omitFieldNames ? '' : 'sandboxJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StartKernelRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StartKernelRequest copyWith(void Function(StartKernelRequest) updates) =>
      super.copyWith((message) => updates(message as StartKernelRequest))
          as StartKernelRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use StartKernelRequest() / StartKernelRequest.new instead')
  static StartKernelRequest create() => StartKernelRequest._();
  static $pb.GeneratedMessage $_createMessage() => StartKernelRequest._();
  @$core.override
  StartKernelRequest createEmptyInstance() => StartKernelRequest._();
  @$core.pragma('dart2js:noInline')
  static StartKernelRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<StartKernelRequest>(
          StartKernelRequest.$_createMessage);
  static StartKernelRequest? _defaultInstance;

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

  /// The Python that runs the kernel; it needs the ipykernel package.
  @$pb.TagNumber(3)
  $core.String get python => $_getSZ(2);
  @$pb.TagNumber(3)
  set python($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasPython() => $_has(2);
  @$pb.TagNumber(3)
  void clearPython() => $_clearField(3);

  /// The kernel's working folder; the notebook's own when empty.
  @$pb.TagNumber(4)
  $core.String get workingDir => $_getSZ(3);
  @$pb.TagNumber(4)
  set workingDir($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasWorkingDir() => $_has(3);
  @$pb.TagNumber(4)
  void clearWorkingDir() => $_clearField(4);

  /// Extra environment variables, a JSON object of text to text. Only names
  /// starting with MLSTUDIO_ are accepted.
  @$pb.TagNumber(5)
  $core.String get envJson => $_getSZ(4);
  @$pb.TagNumber(5)
  set envJson($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasEnvJson() => $_has(4);
  @$pb.TagNumber(5)
  void clearEnvJson() => $_clearField(5);

  /// How the kernel is confined, a JSON object. Empty means the defaults:
  ///   {"network": false,            // true lets the kernel reach the network
  ///    "readable": ["/folder"],     // folders it may read besides its own and
  ///                                 //   the Python's (datasets, models...)
  ///    "writable": ["/project"]}    // folders it may write; default the
  ///                                 //   notebook's own folder
  /// The kernel can never read the user's home folder beyond these, nor write
  /// outside `writable`. Systems that cannot confine run it unconfined, and
  /// KernelInfo.sandbox says so.
  @$pb.TagNumber(6)
  $core.String get sandboxJson => $_getSZ(5);
  @$pb.TagNumber(6)
  set sandboxJson($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasSandboxJson() => $_has(5);
  @$pb.TagNumber(6)
  void clearSandboxJson() => $_clearField(6);
}

class KernelInfo extends $pb.GeneratedMessage {
  factory KernelInfo({
    $core.String? state,
    $core.String? python,
    $core.String? pythonVersion,
    $core.String? problem,
    $core.String? sandbox,
  }) {
    final result = KernelInfo._();
    if (state != null) result.state = state;
    if (python != null) result.python = python;
    if (pythonVersion != null) result.pythonVersion = pythonVersion;
    if (problem != null) result.problem = problem;
    if (sandbox != null) result.sandbox = sandbox;
    return result;
  }

  KernelInfo._();

  factory KernelInfo.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      KernelInfo()..mergeFromBuffer(data, registry);
  factory KernelInfo.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      KernelInfo()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'KernelInfo',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: KernelInfo.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'state')
    ..aOS(2, _omitFieldNames ? '' : 'python')
    ..aOS(3, _omitFieldNames ? '' : 'pythonVersion')
    ..aOS(4, _omitFieldNames ? '' : 'problem')
    ..aOS(5, _omitFieldNames ? '' : 'sandbox')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  KernelInfo clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  KernelInfo copyWith(void Function(KernelInfo) updates) =>
      super.copyWith((message) => updates(message as KernelInfo)) as KernelInfo;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use KernelInfo() / KernelInfo.new instead')
  static KernelInfo create() => KernelInfo._();
  static $pb.GeneratedMessage $_createMessage() => KernelInfo._();
  @$core.override
  KernelInfo createEmptyInstance() => KernelInfo._();
  @$core.pragma('dart2js:noInline')
  static KernelInfo getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<KernelInfo>(KernelInfo.$_createMessage);
  static KernelInfo? _defaultInstance;

  /// none, starting, idle, busy or dead.
  @$pb.TagNumber(1)
  $core.String get state => $_getSZ(0);
  @$pb.TagNumber(1)
  set state($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasState() => $_has(0);
  @$pb.TagNumber(1)
  void clearState() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get python => $_getSZ(1);
  @$pb.TagNumber(2)
  set python($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPython() => $_has(1);
  @$pb.TagNumber(2)
  void clearPython() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get pythonVersion => $_getSZ(2);
  @$pb.TagNumber(3)
  set pythonVersion($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasPythonVersion() => $_has(2);
  @$pb.TagNumber(3)
  void clearPythonVersion() => $_clearField(3);

  /// Why the kernel is dead or could not start, when it is.
  @$pb.TagNumber(4)
  $core.String get problem => $_getSZ(3);
  @$pb.TagNumber(4)
  set problem($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasProblem() => $_has(3);
  @$pb.TagNumber(4)
  void clearProblem() => $_clearField(4);

  /// "confined", "confined, network allowed", or "none: " and the reason.
  @$pb.TagNumber(5)
  $core.String get sandbox => $_getSZ(4);
  @$pb.TagNumber(5)
  set sandbox($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasSandbox() => $_has(4);
  @$pb.TagNumber(5)
  void clearSandbox() => $_clearField(5);
}

class ExecuteRequest extends $pb.GeneratedMessage {
  factory ExecuteRequest({
    $core.String? requestId,
    $core.String? path,
    $core.String? code,
  }) {
    final result = ExecuteRequest._();
    if (requestId != null) result.requestId = requestId;
    if (path != null) result.path = path;
    if (code != null) result.code = code;
    return result;
  }

  ExecuteRequest._();

  factory ExecuteRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExecuteRequest()..mergeFromBuffer(data, registry);
  factory ExecuteRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExecuteRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ExecuteRequest',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: ExecuteRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'requestId')
    ..aOS(2, _omitFieldNames ? '' : 'path')
    ..aOS(3, _omitFieldNames ? '' : 'code')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExecuteRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExecuteRequest copyWith(void Function(ExecuteRequest) updates) =>
      super.copyWith((message) => updates(message as ExecuteRequest))
          as ExecuteRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ExecuteRequest() / ExecuteRequest.new instead')
  static ExecuteRequest create() => ExecuteRequest._();
  static $pb.GeneratedMessage $_createMessage() => ExecuteRequest._();
  @$core.override
  ExecuteRequest createEmptyInstance() => ExecuteRequest._();
  @$core.pragma('dart2js:noInline')
  static ExecuteRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ExecuteRequest>(
          ExecuteRequest.$_createMessage);
  static ExecuteRequest? _defaultInstance;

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
  $core.String get code => $_getSZ(2);
  @$pb.TagNumber(3)
  set code($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasCode() => $_has(2);
  @$pb.TagNumber(3)
  void clearCode() => $_clearField(3);
}

class ExecuteEvent extends $pb.GeneratedMessage {
  factory ExecuteEvent({
    $core.String? eventJson,
  }) {
    final result = ExecuteEvent._();
    if (eventJson != null) result.eventJson = eventJson;
    return result;
  }

  ExecuteEvent._();

  factory ExecuteEvent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExecuteEvent()..mergeFromBuffer(data, registry);
  factory ExecuteEvent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ExecuteEvent()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ExecuteEvent',
      package:
          const $pb.PackageName(_omitMessageNames ? '' : 'mlstudio.runtime.v1'),
      createEmptyInstance: ExecuteEvent.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'eventJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExecuteEvent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ExecuteEvent copyWith(void Function(ExecuteEvent) updates) =>
      super.copyWith((message) => updates(message as ExecuteEvent))
          as ExecuteEvent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ExecuteEvent() / ExecuteEvent.new instead')
  static ExecuteEvent create() => ExecuteEvent._();
  static $pb.GeneratedMessage $_createMessage() => ExecuteEvent._();
  @$core.override
  ExecuteEvent createEmptyInstance() => ExecuteEvent._();
  @$core.pragma('dart2js:noInline')
  static ExecuteEvent getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ExecuteEvent>(
          ExecuteEvent.$_createMessage);
  static ExecuteEvent? _defaultInstance;

  /// One JSON object. "type" is one of:
  ///   input    {execution_count}
  ///   stream   {name: stdout|stderr, text}
  ///   display  {data: {mime: value}, display_id?, update?}
  ///   result   {data: {mime: value}, execution_count}
  ///   error    {ename, evalue, traceback: [text]}
  ///   clear    {wait}
  ///   truncated {}                  further output was dropped (too much)
  ///   done     {status: ok|error|aborted|dead, execution_count}
  @$pb.TagNumber(1)
  $core.String get eventJson => $_getSZ(0);
  @$pb.TagNumber(1)
  set eventJson($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasEventJson() => $_has(0);
  @$pb.TagNumber(1)
  void clearEventJson() => $_clearField(1);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
