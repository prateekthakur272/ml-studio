import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import 'notebook_backend.dart';
import 'notebook_file.dart';
import 'notebooks_controller.dart';

/// One open notebook: its cells, what is running, and its kernel.
class NotebookController extends ChangeNotifier {
  NotebookController(
    this.manager,
    this.project,
    this.path, {
    this.autosaveDelay = const Duration(seconds: 2),
  });

  final NotebooksController manager;
  final Project project;
  final String path;
  final Duration autosaveDelay;

  NotebookBackend get _backend => manager.backend;

  NotebookFile? file;

  /// Why the file could not be opened.
  String? loadError;
  bool dirty = false;
  bool _disposed = false;

  /// The cell that is selected, by id.
  String? selectedId;

  KernelState kernel = const KernelState(state: 'none');

  /// A line to show above the cells: what went wrong with the last action.
  String? notice;

  /// The file changed on disk after it was opened here.
  bool conflict = false;
  DateTime? _modified;
  Timer? _autosave;
  Timer? _notifyTimer;

  /// Cells waiting to run, and the one running, by id.
  final queued = <String>[];
  String? runningId;
  bool _pumping = false;
  bool _stopQueue = false;
  final _displays = <String, (NbCell, Json)>{};
  bool _clearOnNext = false;

  bool get busy => runningId != null || queued.isNotEmpty;
  bool get trusted => manager.isTrusted(project, path);
  String get title => p.basename(path);

  NbCell? get selected {
    final id = selectedId;
    if (id == null) return null;
    return file?.cells.where((c) => c.id == id).firstOrNull;
  }

  int _indexOf(String id) => file?.cells.indexWhere((c) => c.id == id) ?? -1;

  // -- opening and saving ------------------------------------------------

  Future<void> load() async {
    try {
      final text = await File(path).readAsString();
      file = NotebookFile.parse(text);
      _modified = File(path).lastModifiedSync();
      loadError = null;
      conflict = false;
      selectedId ??= file!.cells.firstOrNull?.id;
      // A notebook saved without ids or at an older format is a change.
      dirty = false;
    } on FormatException catch (error) {
      loadError = error.message;
    } on FileSystemException {
      loadError = 'The notebook could not be read.';
    }
    _changed();
    unawaited(refreshKernel());
  }

  Future<void> save({bool overwrite = false}) async {
    final document = file;
    if (document == null || !dirty) return;
    final target = File(path);
    if (!overwrite && _modified != null && target.existsSync()) {
      if (target.lastModifiedSync().isAfter(_modified!)) {
        conflict = true;
        _changed();
        return;
      }
    }
    try {
      final temporary = File('$path.part')
        ..writeAsStringSync(document.toJsonText());
      temporary.renameSync(path);
      _modified = target.lastModifiedSync();
      dirty = false;
      conflict = false;
      notice = null;
    } on FileSystemException {
      notice = 'The notebook could not be saved. Is the folder read-only?';
    }
    _changed();
  }

  /// Takes the version on disk, dropping what was changed here.
  Future<void> reloadFromDisk() async {
    dirty = false;
    await load();
  }

  void _edited() {
    dirty = true;
    _autosave?.cancel();
    _autosave = Timer(autosaveDelay, () => unawaited(save()));
    _changed();
  }

  // -- cells --------------------------------------------------------------

  void select(String id) {
    selectedId = id;
    _changed();
  }

  void setSource(String id, String text) {
    final cell = file?.cells.where((c) => c.id == id).firstOrNull;
    if (cell == null || cell.source == text) return;
    cell.source = text;
    _edited();
  }

  /// Adds an empty cell after the selected one (or at the end) and selects it.
  NbCell addCell({String type = 'code', int? at, String source = ''}) {
    final document = file!;
    final index = at ?? (_indexOf(selectedId ?? '') + 1);
    final cell = NbCell(
      type: type,
      source: source,
      // A markdown cell has no outputs or count; the file leaves them out.
    );
    document.cells.insert(index.clamp(0, document.cells.length), cell);
    selectedId = cell.id;
    _edited();
    return cell;
  }

  void deleteCell(String id) {
    final document = file!;
    final index = _indexOf(id);
    if (index < 0) return;
    queued.remove(id);
    document.cells.removeAt(index);
    if (document.cells.isEmpty) document.cells.add(NbCell(type: 'code'));
    if (selectedId == id) {
      selectedId = document.cells[index.clamp(0, document.cells.length - 1)].id;
    }
    _edited();
  }

  void moveCell(String id, int delta) {
    final document = file!;
    final from = _indexOf(id);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= document.cells.length) return;
    document.cells.insert(to, document.cells.removeAt(from));
    _edited();
  }

  void setType(String id, String type) {
    final cell = file?.cells.where((c) => c.id == id).firstOrNull;
    if (cell == null || cell.type == type) return;
    cell.type = type;
    if (type != 'code') {
      cell.outputs.clear();
      cell.executionCount = null;
    }
    _edited();
  }

  void clearOutputs({String? id}) {
    for (final cell in file?.cells ?? const <NbCell>[]) {
      if (id == null || cell.id == id) {
        cell.outputs.clear();
        cell.executionCount = null;
      }
    }
    _edited();
  }

  // -- running --------------------------------------------------------------

  /// Looks for the one thing that stops a run, and says what it is.
  String? get cannotRun {
    if (file == null) return 'The notebook is not open.';
    if (!_backend.ready) return 'Start the Python worker to run cells.';
    if (!trusted) return 'This notebook has not been trusted yet.';
    if (manager.pythonFor(project) == null) {
      return 'Choose a Python for notebooks first.';
    }
    return null;
  }

  Future<void> runCell(String id) => runCells([id]);

  /// Runs the code cells in order, stopping at the first error.
  Future<void> runCells(List<String> ids) async {
    final reason = cannotRun;
    if (reason != null) {
      notice = reason;
      _changed();
      return;
    }
    notice = null;
    for (final id in ids) {
      final cell = file!.cells.where((c) => c.id == id).firstOrNull;
      if (cell == null || !cell.isCode || queued.contains(id)) continue;
      queued.add(id);
    }
    _changed();
    await _pump();
  }

  Future<void> runAll() => runCells([
    for (final c in file?.cells ?? const <NbCell>[])
      if (c.isCode) c.id,
  ]);

  Future<void> runFrom(String id) {
    final cells = file?.cells ?? const <NbCell>[];
    final start = _indexOf(id);
    return runCells([
      for (var i = start < 0 ? 0 : start; i < cells.length; i++)
        if (cells[i].isCode) cells[i].id,
    ]);
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    _stopQueue = false;
    try {
      if (!await _ensureKernel()) {
        queued.clear();
        return;
      }
      while (queued.isNotEmpty && !_stopQueue) {
        final id = queued.removeAt(0);
        final cell = file?.cells.where((c) => c.id == id).firstOrNull;
        if (cell == null) continue;
        runningId = id;
        _changed();
        final failed = await _run(cell);
        if (failed) {
          queued.clear();
          break;
        }
      }
    } finally {
      queued.clear();
      runningId = null;
      _pumping = false;
      _changed();
      unawaited(refreshKernel());
    }
  }

  Future<bool> _ensureKernel() async {
    try {
      final now = await _backend.state(path);
      kernel = now;
      if (now.running) return true;
      kernel = const KernelState(state: 'starting');
      _changed();
      kernel = await _backend.start(
        path,
        python: manager.pythonFor(project)!,
        workingDir: p.dirname(path),
        environment: manager.environmentOf(project),
        sandbox: manager.sandboxRequest(project),
      );
      return true;
    } on AppError catch (error) {
      notice = error.message;
      kernel = const KernelState(state: 'none');
      _changed();
      return false;
    }
  }

  /// Runs one cell. True when it failed, so the rest of the queue is dropped.
  Future<bool> _run(NbCell cell) async {
    cell.outputs.clear();
    _displays.clear();
    _clearOnNext = false;
    cell.executionCount = null;
    var failed = false;
    try {
      await for (final event in _backend.execute(path, cell.source)) {
        switch (event.type) {
          case 'input':
            cell.executionCount = event.executionCount;
          case 'stream':
            _beforeOutput(cell);
            appendStream(cell.outputs, event.streamName, event.text);
          case 'display':
            _display(cell, event);
          case 'result':
            _beforeOutput(cell);
            cell.outputs.add({
              'output_type': 'execute_result',
              'execution_count': event.executionCount,
              'metadata': <String, Object?>{},
              'data': event.data,
            });
          case 'error':
            _beforeOutput(cell);
            failed = true;
            cell.outputs.add({
              'output_type': 'error',
              'ename': event.errorName,
              'evalue': event.errorValue,
              'traceback': event.traceback,
            });
          case 'clear':
            if (event.clearWaits) {
              _clearOnNext = true;
            } else {
              cell.outputs.clear();
              _displays.clear();
            }
          case 'truncated':
            appendStream(
              cell.outputs,
              'stderr',
              '\n[Further output was dropped: this cell printed too much.]\n',
            );
          case 'done':
            if (event.status == 'dead') {
              notice =
                  'The kernel stopped. Run the cell again to start a new one.';
              failed = true;
            } else if (event.status != 'ok') {
              failed = true;
            }
        }
        _notifySoon();
      }
    } on AppError catch (error) {
      notice = error.message;
      failed = true;
    }
    _edited();
    return failed;
  }

  void _beforeOutput(NbCell cell) {
    if (_clearOnNext) {
      cell.outputs.clear();
      _displays.clear();
      _clearOnNext = false;
    }
  }

  void _display(NbCell cell, CellEvent event) {
    _beforeOutput(cell);
    final id = event.displayId;
    if (event.isUpdate && id != null && _displays[id] != null) {
      final (_, output) = _displays[id]!;
      output['data'] = event.data;
      return;
    }
    final output = <String, Object?>{
      'output_type': 'display_data',
      'metadata': <String, Object?>{},
      'data': event.data,
    };
    cell.outputs.add(output);
    if (id != null) _displays[id] = (cell, output);
  }

  Future<void> interrupt() async {
    queued.clear();
    _stopQueue = true;
    try {
      kernel = await _backend.interrupt(path);
    } on AppError catch (error) {
      notice = error.message;
    }
    _changed();
  }

  Future<void> restart({bool thenRunAll = false}) async {
    queued.clear();
    _stopQueue = true;
    try {
      if (manager.pythonFor(project) == null) {
        notice = 'Choose a Python for notebooks first.';
        _changed();
        return;
      }
      kernel = const KernelState(state: 'starting');
      _changed();
      final now = await _backend.state(path);
      kernel = now.python.isEmpty
          ? await _backend.start(
              path,
              python: manager.pythonFor(project)!,
              workingDir: p.dirname(path),
              environment: manager.environmentOf(project),
              sandbox: manager.sandboxRequest(project),
            )
          : await _backend.restart(
              path,
              sandbox: manager.sandboxRequest(project),
            );
    } on AppError catch (error) {
      notice = error.message;
      kernel = const KernelState(state: 'none');
    }
    _changed();
    if (thenRunAll && kernel.running) {
      while (_pumping) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await runAll();
    }
  }

  Future<void> shutdownKernel() async {
    queued.clear();
    _stopQueue = true;
    try {
      kernel = await _backend.stop(path);
    } on AppError catch (error) {
      notice = error.message;
    }
    _changed();
  }

  Future<void> refreshKernel() async {
    if (_disposed || !_backend.ready) return;
    try {
      final now = await _backend.state(path);
      if (_disposed) return;
      kernel = now;
      _changed();
    } on AppError {
      // The worker is not there; the kernel state stays as it was.
    }
  }

  Future<void> trust() async {
    await manager.trust(project, path);
    notice = null;
    _changed();
  }

  // -- notifications --------------------------------------------------------

  void _changed() {
    if (_disposed) return;
    _notifyTimer?.cancel();
    _notifyTimer = null;
    notifyListeners();
  }

  /// Output can arrive hundreds of times a second; the screen need not.
  void _notifySoon() {
    if (_disposed || _notifyTimer != null) return;
    _notifyTimer = Timer(const Duration(milliseconds: 50), () {
      _notifyTimer = null;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _autosave?.cancel();
    _notifyTimer?.cancel();
    // Edits are never lost by closing the tab, unless the file was changed
    // elsewhere meanwhile: that is not overwritten without being asked.
    if (dirty && !conflict && file != null) {
      try {
        File(path).writeAsStringSync(file!.toJsonText());
      } on FileSystemException {
        // Nothing more can be done.
      }
    }
    super.dispose();
  }
}
