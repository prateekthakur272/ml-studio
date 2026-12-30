import 'dart:async';
import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// The host's answer to a call that failed: the same `AppError` the Tauri app's
/// UI gets (`code`, a message written for people, optional details).
class HostError implements Exception {
  HostError(this.error);

  final Map<String, dynamic> error;

  String get code => '${error['code'] ?? 'INTERNAL'}';
  String get message => '${error['message'] ?? 'The request failed.'}';
  Object? get details => error['details'];

  @override
  String toString() => 'HostError($code): $message';
}

/// Something the host tells the UI happened (`projects://changed`, ...).
class HostEvent {
  const HostEvent(this.name, this.payload);

  final String name;
  final Object? payload;
}

typedef _Callback = Void Function(Pointer<Utf8>, Pointer<Void>);
typedef _StartC = Pointer<Void> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<NativeFunction<_Callback>>,
  Pointer<Void>,
);
typedef _StartDart = Pointer<Void> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<NativeFunction<_Callback>>,
  Pointer<Void>,
);
typedef _CallC = Void Function(
  Pointer<Void>,
  Uint64,
  Pointer<Utf8>,
  Pointer<Utf8>,
);
typedef _CallDart = void Function(
  Pointer<Void>,
  int,
  Pointer<Utf8>,
  Pointer<Utf8>,
);
typedef _ShutdownC = Void Function(Pointer<Void>);
typedef _ShutdownDart = void Function(Pointer<Void>);
typedef _FreeC = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);
typedef _CloseC = Void Function(Pointer<Void>, Uint64);
typedef _CloseDart = void Function(Pointer<Void>, int);
typedef _ErrorC = Pointer<Utf8> Function();
typedef _ErrorDart = Pointer<Utf8> Function();

/// A streaming call: what it sends, and how it ends.
class HostChannelCall {
  HostChannelCall._(this.items, this.result, this.close);

  /// What the host sends on this call's channel, in order.
  final Stream<Object?> items;

  /// The command's own result (or its [HostError]).
  final Future<Object?> result;

  /// Stops the host sending and ends [items].
  final void Function() close;
}

class _Pending {
  _Pending(this.items);

  final StreamController<Object?>? items;
  final done = Completer<Object?>();
}

/// The Rust host (`crates/studio-host`), in this process, through the C
/// interface of `crates/studio-bridge`. It is what the Tauri app's commands
/// are, without the window: the same names and the same JSON.
class HostClient {
  HostClient._(this._lib, this._handle, this._callable) {
    _call = _lib.lookupFunction<_CallC, _CallDart>('mls_call');
    _shutdown = _lib.lookupFunction<_ShutdownC, _ShutdownDart>('mls_shutdown');
    _closeChannel = _lib.lookupFunction<_CloseC, _CloseDart>(
      'mls_close_channel',
    );
  }

  final DynamicLibrary _lib;
  final Pointer<Void> _handle;
  final NativeCallable<_Callback> _callable;
  late final _CallDart _call;
  late final _ShutdownDart _shutdown;
  late final _CloseDart _closeChannel;
  late final _FreeDart _free = _lib.lookupFunction<_FreeC, _FreeDart>(
    'mls_free_message',
  );

  final _pending = <int, _Pending>{};
  final _events = StreamController<HostEvent>.broadcast();
  var _next = 1;
  var _closed = false;

  /// Opens the host's app folder [dataDir] and starts it. [resources] is the
  /// folder with the app's bundled `runtime/` and `python/`, if it has them.
  /// Throws if the library cannot be loaded or the folder cannot be opened.
  static HostClient start({
    required String library,
    required String dataDir,
    String? resources,
  }) {
    final lib = DynamicLibrary.open(library);
    final start = lib.lookupFunction<_StartC, _StartDart>('mls_start');
    late final HostClient client;
    // The callback may run on any thread; this one is delivered to this
    // isolate, which owns the message and frees it.
    final callable = NativeCallable<_Callback>.listener(
      (Pointer<Utf8> message, Pointer<Void> _) => client._onMessage(message),
    );
    final dir = dataDir.toNativeUtf8();
    final res = resources?.toNativeUtf8();
    try {
      final handle = start(
        dir,
        res ?? nullptr,
        callable.nativeFunction,
        nullptr,
      );
      if (handle == nullptr) {
        final reason = lib
            .lookupFunction<_ErrorC, _ErrorDart>('mls_last_error')()
            .toDartString();
        callable.close();
        throw StateError('The host could not start: $reason');
      }
      return client = HostClient._(lib, handle, callable);
    } finally {
      malloc.free(dir);
      if (res != null) malloc.free(res);
    }
  }

  /// What the host tells the UI.
  Stream<HostEvent> get events => _events.stream;

  void _onMessage(Pointer<Utf8> message) {
    final Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(message.toDartString()) as Map<String, dynamic>;
    } finally {
      _free(message);
    }
    switch (decoded['t']) {
      case 'event':
        _events.add(HostEvent(decoded['name'] as String, decoded['payload']));
      case 'channel':
        _channels[decoded['id'] as int]?.add(decoded['item']);
      case 'reply':
        final pending = _pending.remove(decoded['id'] as int);
        if (pending == null) return;
        final error = decoded['error'];
        if (error is Map<String, dynamic>) {
          pending.done.completeError(HostError(error));
        } else {
          pending.done.complete(decoded['ok']);
        }
    }
  }

  int _send(String command, Map<String, Object?> args, _Pending pending) {
    if (_closed) throw StateError('The host is closed.');
    final id = _next++;
    _pending[id] = pending;
    final name = command.toNativeUtf8();
    final json = jsonEncode(args).toNativeUtf8();
    try {
      _call(_handle, id, name, json);
    } finally {
      malloc.free(name);
      malloc.free(json);
    }
    return id;
  }

  /// Runs a command. Resolves with its JSON result, or fails with a
  /// [HostError]. Argument keys are camelCase, as in the TypeScript UI.
  Future<Object?> call(String command, [Map<String, Object?> args = const {}]) {
    final pending = _Pending(null);
    _send(command, args, pending);
    return pending.done.future;
  }

  /// Runs a streaming command (a terminal, a kernel's output, a language
  /// server). [HostChannelCall.items] are what it sends: some before its
  /// result (a kernel's output), some after (a terminal's). Call
  /// [HostChannelCall.close] when done, so the host stops sending.
  HostChannelCall openChannel(
    String command, [
    Map<String, Object?> args = const {},
  ]) {
    final items = StreamController<Object?>();
    final pending = _Pending(items);
    final id = _send(command, args, pending);
    _channels[id] = items;
    // A failed call has no result to wait for; the error is for whoever awaits it.
    pending.done.future.then((_) {}, onError: (Object _) {});
    return HostChannelCall._(items.stream, pending.done.future, () {
      _closeChannel(_handle, id);
      _channels.remove(id);
      items.close();
    });
  }

  final _channels = <int, StreamController<Object?>>{};

  /// Stops what the host started and releases it.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _shutdown(_handle);
    _callable.close();
    for (final channel in _channels.values) {
      channel.close();
    }
    _channels.clear();
    for (final pending in _pending.values) {
      if (!pending.done.isCompleted) {
        pending.done.completeError(StateError('The host is closed.'));
      }
    }
    _pending.clear();
    await _events.close();
  }
}
