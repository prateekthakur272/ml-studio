import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'kernel_dialog.dart';
import 'markdown_view.dart';
import 'notebook_controller.dart';
import 'notebook_file.dart';
import 'notebook_outputs.dart';
import 'python_highlight.dart';

/// A notebook's tab: toolbar, cells and their outputs.
class NotebookView extends StatelessWidget {
  const NotebookView({
    super.key,
    required this.controller,
    this.onManagePackages,
  });

  final NotebookController controller;

  /// Opens the project's package manager; no button for it when null.
  final VoidCallback? onManagePackages;

  Future<void> _askToTrust(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => ModalScaffold(
        title: 'Run this notebook?',
        width: 480,
        onClose: () => Navigator.pop(context, false),
        actions: [
          Btn(label: 'Not now', onClick: () => Navigator.pop(context, false)),
          Btn(
            key: const ValueKey('trust-yes'),
            label: 'Trust and run',
            primary: true,
            onClick: () => Navigator.pop(context, true),
          ),
        ],
        child: const T(
          'Running a cell runs Python code on this computer. It runs in this '
          'project’s sandbox: it can change only the project’s folder, '
          'cannot read the rest of your home folder, and has no network '
          'unless the project allows it. A sandbox limits the damage but is '
          'not a promise, so still run only notebooks you wrote or whose '
          'code you have read. This choice is remembered for this notebook.',
          size: 12.5,
          maxLines: 8,
        ),
      ),
    );
    if (yes == true) await controller.trust();
  }

  /// Runs [go], after asking to trust the notebook if it is not yet.
  Future<void> _guarded(
    BuildContext context,
    Future<void> Function() go,
  ) async {
    if (!controller.trusted) {
      await _askToTrust(context);
      if (!controller.trusted) return;
    }
    await go();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final p = context.pal;
      final file = controller.file;
      if (file == null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: T(
              controller.loadError ?? 'Opening…',
              size: 13,
              color: controller.loadError == null ? p.muted : p.text,
              maxLines: 5,
              align: TextAlign.center,
            ),
          ),
        );
      }
      return Container(
        color: p.bg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Toolbar(
              controller: controller,
              guarded: (go) => _guarded(context, go),
              onManagePackages: onManagePackages,
            ),
            if (controller.conflict)
              _Banner(
                'This notebook was changed outside ML Studio. Your edits are '
                'not saved yet.',
                actions: [
                  Btn(
                    key: const ValueKey('conflict-keep'),
                    label: 'Keep mine',
                    outlined: true,
                    onClick: () => controller.save(overwrite: true),
                  ),
                  Btn(
                    key: const ValueKey('conflict-reload'),
                    label: 'Load theirs',
                    outlined: true,
                    onClick: controller.reloadFromDisk,
                  ),
                ],
              ),
            if (!controller.trusted &&
                file.cells.any((c) => c.isCode && c.source.trim().isNotEmpty))
              _Banner(
                'This notebook has code. It runs only after you trust it.',
                info: true,
                actions: [
                  Btn(
                    key: const ValueKey('trust-banner'),
                    label: 'Trust…',
                    outlined: true,
                    onClick: () => _askToTrust(context),
                  ),
                ],
              ),
            if (controller.notice case final notice?)
              _Banner(
                notice,
                actions: [
                  Btn(
                    label: 'Python…',
                    outlined: true,
                    onClick: () => showDialog<void>(
                      context: context,
                      builder: (_) => KernelDialog(
                        notebooks: controller.manager,
                        project: controller.project,
                        notebook: controller,
                        onManagePackages: onManagePackages,
                      ),
                    ),
                  ),
                ],
              ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 10, 16, 60),
                itemCount: file.cells.length,
                itemBuilder: (context, index) => _Cell(
                  key: ValueKey(file.cells[index].id),
                  controller: controller,
                  cell: file.cells[index],
                  guarded: (go) => _guarded(context, go),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Banner extends StatelessWidget {
  const _Banner(this.text, {required this.actions, this.info = false});

  final String text;
  final List<Widget> actions;
  final bool info;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final colour = info ? p.accent : p.warn;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: colour.withValues(alpha: 0.12),
      child: Row(
        children: [
          Icon(
            info ? Icons.info_outline_rounded : Icons.warning_amber_rounded,
            size: 16,
            color: colour,
          ),
          const SizedBox(width: 8),
          Expanded(child: T(text, size: 12.5, maxLines: 3)),
          const SizedBox(width: 8),
          ...[
            for (final a in actions)
              Padding(padding: const EdgeInsets.only(left: 6), child: a),
          ],
        ],
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.controller,
    required this.guarded,
    this.onManagePackages,
  });

  final NotebookController controller;
  final Future<void> Function(Future<void> Function()) guarded;
  final VoidCallback? onManagePackages;

  (String, Color) _kernelLook(Pal p) {
    final k = controller.kernel;
    final version = k.pythonVersion.isEmpty
        ? ''
        : 'Python ${k.pythonVersion} · ';
    // A kernel that is running and not confined is worth a word.
    final loose = k.running && !k.confined && k.sandbox.isNotEmpty;
    final tail = loose ? ' · not sandboxed' : '';
    return switch (k.state) {
      'idle' => ('${version}idle$tail', loose ? p.warn : p.ok),
      'busy' => ('${version}busy$tail', loose ? p.warn : p.accent),
      'starting' => ('Starting the kernel…', p.warn),
      'dead' => ('Kernel stopped', p.err),
      _ => ('No kernel yet', p.muted),
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final (kernelText, kernelColour) = _kernelLook(p);
    final selected = controller.selected;
    final busy = controller.busy;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: p.sidebar,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconBtn(
            key: const ValueKey('nb-run'),
            icon: Icons.play_arrow_rounded,
            tooltip: 'Run the selected cell (Shift+Enter)',
            onClick: selected == null || !selected.isCode
                ? null
                : () => guarded(() => controller.runCell(selected.id)),
          ),
          IconBtn(
            key: const ValueKey('nb-stop'),
            icon: Icons.stop_rounded,
            tooltip: 'Interrupt the kernel',
            onClick: busy ? controller.interrupt : null,
          ),
          IconBtn(
            key: const ValueKey('nb-run-all'),
            icon: Icons.fast_forward_rounded,
            tooltip: 'Run all cells',
            onClick: () => guarded(controller.runAll),
          ),
          IconBtn(
            key: const ValueKey('nb-restart'),
            icon: Icons.restart_alt_rounded,
            tooltip: 'Restart the kernel (forgets every variable)',
            onClick: () => guarded(() => controller.restart()),
          ),
          IconBtn(
            key: const ValueKey('nb-restart-run'),
            icon: Icons.replay_circle_filled_outlined,
            tooltip: 'Restart the kernel and run all cells',
            onClick: () => guarded(() => controller.restart(thenRunAll: true)),
          ),
          const SizedBox(width: 6),
          IconBtn(
            key: const ValueKey('nb-add-code'),
            icon: Icons.add_rounded,
            tooltip: 'Add a code cell below',
            onClick: () => controller.addCell(),
          ),
          IconBtn(
            key: const ValueKey('nb-add-markdown'),
            icon: Icons.notes_rounded,
            tooltip: 'Add a text (Markdown) cell below',
            onClick: () => controller.addCell(type: 'markdown'),
          ),
          IconBtn(
            key: const ValueKey('nb-clear'),
            icon: Icons.cleaning_services_outlined,
            tooltip: 'Clear all outputs',
            onClick: controller.clearOutputs,
          ),
          const SizedBox(width: 10),
          T(
            controller.conflict
                ? 'Not saved'
                : controller.dirty
                ? 'Saving…'
                : 'Saved',
            size: 11.5,
            color: p.muted,
          ),
          const SizedBox(width: 12),
          InkWell(
            key: const ValueKey('nb-kernel'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => KernelDialog(
                notebooks: controller.manager,
                project: controller.project,
                notebook: controller,
                onManagePackages: onManagePackages,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: StatusPill(
                label: kernelText,
                color: kernelColour,
                dot: controller.kernel.state == 'busy',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Cell extends StatefulWidget {
  const _Cell({
    super.key,
    required this.controller,
    required this.cell,
    required this.guarded,
  });

  final NotebookController controller;
  final NbCell cell;
  final Future<void> Function(Future<void> Function()) guarded;

  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  late final PythonController _code = PythonController(
    text: widget.cell.source,
  );
  late final TextEditingController _text = TextEditingController(
    text: widget.cell.source,
  );
  late final FocusNode _focus = FocusNode()..addListener(_focusChanged);
  bool _editing = false;

  NotebookController get _c => widget.controller;
  NbCell get _cell => widget.cell;
  bool get _selected => _c.selectedId == _cell.id;
  TextEditingController get _field => _cell.isCode ? _code : _text;

  void _focusChanged() {
    if (_focus.hasFocus) _c.select(_cell.id);
  }

  @override
  void didUpdateWidget(_Cell old) {
    super.didUpdateWidget(old);
    // Text changed elsewhere (a different cell type, a reload).
    for (final controller in [_code, _text]) {
      if (controller.text != _cell.source) {
        controller.value = TextEditingValue(
          text: _cell.source,
          selection: TextSelection.collapsed(offset: _cell.source.length),
        );
      }
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Shift+Enter: run, then move to the next cell (a new one after the last).
  Future<void> _runAndAdvance() async {
    final cells = _c.file!.cells;
    final index = cells.indexWhere((c) => c.id == _cell.id);
    setState(() => _editing = false);
    if (index == cells.length - 1) {
      _c.addCell();
    } else {
      _c.select(cells[index + 1].id);
    }
    if (_cell.isCode) await widget.guarded(() => _c.runCell(_cell.id));
  }

  void _insertTab() {
    final value = _field.value;
    final at = value.selection.start < 0
        ? value.text.length
        : value.selection.start;
    final end = value.selection.end < 0 ? at : value.selection.end;
    _field.value = TextEditingValue(
      text: value.text.replaceRange(at, end, '    '),
      selection: TextSelection.collapsed(offset: at + 4),
    );
    _c.setSource(_cell.id, _field.text);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final running = _c.runningId == _cell.id;
    final waiting = _c.queued.contains(_cell.id);
    final selected = _selected;
    final marker = !_cell.isCode
        ? ''
        : running || waiting
        ? '[*]:'
        : _cell.executionCount == null
        ? '[ ]:'
        : '[${_cell.executionCount}]:';
    final rendered = !_cell.isCode && _cell.type == 'markdown' && !_editing;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Padding(
              padding: const EdgeInsets.only(top: 8, right: 6),
              child: MonoText(
                marker,
                size: 11.5,
                color: running ? p.accent : p.muted,
                weight: running ? FontWeight.w700 : null,
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => _c.select(_cell.id),
              child: Container(
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: selected ? p.accent : Colors.transparent,
                      width: 3,
                    ),
                  ),
                ),
                padding: const EdgeInsets.only(left: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (selected) _cellBar(context),
                    if (rendered)
                      GestureDetector(
                        onDoubleTap: () {
                          setState(() => _editing = true);
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => _focus.requestFocus(),
                          );
                        },
                        child: Container(
                          key: ValueKey('md-${_cell.id}'),
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: _cell.source.trim().isEmpty
                              ? T(
                                  'Empty text cell. Double-click to edit.',
                                  size: 12.5,
                                  color: p.muted,
                                )
                              : MarkdownView(_cell.source),
                        ),
                      )
                    else
                      _editor(p),
                    if (_cell.isCode) CellOutputs(_cell.outputs),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _editor(Pal p) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.enter, shift: true):
          _runAndAdvance,
      const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
        if (_cell.isCode) widget.guarded(() => _c.runCell(_cell.id));
      },
      const SingleActivator(LogicalKeyboardKey.enter, meta: true): () {
        if (_cell.isCode) widget.guarded(() => _c.runCell(_cell.id));
      },
      const SingleActivator(LogicalKeyboardKey.tab): _insertTab,
      const SingleActivator(LogicalKeyboardKey.escape): () => _focus.unfocus(),
    },
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _cell.isCode ? p.field : p.panel,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: _selected ? p.accent.withValues(alpha: 0.6) : p.border,
        ),
      ),
      child: TextField(
        key: ValueKey('editor-${_cell.id}'),
        controller: _field,
        focusNode: _focus,
        minLines: 1,
        maxLines: null,
        onChanged: (v) => _c.setSource(_cell.id, v),
        cursorColor: p.accent,
        cursorHeight: 15,
        style: TextStyle(
          fontFamily: _cell.isCode || _cell.type == 'raw'
              ? kMonoFontFamily
              : null,
          fontSize: 12.5,
          height: 1.45,
          color: p.text,
        ),
        decoration: InputDecoration(
          isCollapsed: true,
          border: InputBorder.none,
          hintText: _cell.isCode ? 'Python code' : 'Text (Markdown)',
          hintStyle: TextStyle(color: p.muted, fontSize: 12.5),
        ),
      ),
    ),
  );

  /// The small bar above the selected cell.
  Widget _cellBar(BuildContext context) {
    final p = context.pal;
    final cells = _c.file!.cells;
    final index = cells.indexWhere((c) => c.id == _cell.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          IconBtn(
            key: const ValueKey('cell-run'),
            icon: Icons.play_arrow_rounded,
            size: 24,
            iconSize: 15,
            tooltip: 'Run this cell',
            onClick: _cell.isCode
                ? () => widget.guarded(() => _c.runCell(_cell.id))
                : null,
          ),
          IconBtn(
            key: const ValueKey('cell-run-below'),
            icon: Icons.skip_next_rounded,
            size: 24,
            iconSize: 15,
            tooltip: 'Run this cell and those below',
            onClick: () => widget.guarded(() => _c.runFrom(_cell.id)),
          ),
          const SizedBox(width: 4),
          _TypeMenu(
            type: _cell.type,
            onChanged: (v) {
              _c.setType(_cell.id, v);
              setState(() => _editing = false);
            },
          ),
          const Spacer(),
          IconBtn(
            key: const ValueKey('cell-up'),
            icon: Icons.arrow_upward_rounded,
            size: 24,
            iconSize: 14,
            tooltip: 'Move up',
            onClick: index > 0 ? () => _c.moveCell(_cell.id, -1) : null,
          ),
          IconBtn(
            key: const ValueKey('cell-down'),
            icon: Icons.arrow_downward_rounded,
            size: 24,
            iconSize: 14,
            tooltip: 'Move down',
            onClick: index < cells.length - 1
                ? () => _c.moveCell(_cell.id, 1)
                : null,
          ),
          IconBtn(
            key: const ValueKey('cell-clear'),
            icon: Icons.cleaning_services_outlined,
            size: 24,
            iconSize: 14,
            tooltip: 'Clear this cell’s output',
            onClick: _cell.outputs.isEmpty
                ? null
                : () => _c.clearOutputs(id: _cell.id),
          ),
          IconBtn(
            key: const ValueKey('cell-delete'),
            icon: Icons.delete_outline_rounded,
            size: 24,
            iconSize: 15,
            tooltip: 'Delete this cell',
            color: p.err,
            onClick: () => _c.deleteCell(_cell.id),
          ),
        ],
      ),
    );
  }
}

class _TypeMenu extends StatelessWidget {
  const _TypeMenu({required this.type, required this.onChanged});

  final String type;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return PopupMenuButton<String>(
      key: const ValueKey('cell-type'),
      tooltip: 'Cell type',
      onSelected: onChanged,
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'code', child: Text('Code')),
        PopupMenuItem(value: 'markdown', child: Text('Text (Markdown)')),
        PopupMenuItem(value: 'raw', child: Text('Raw')),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            T(switch (type) {
              'markdown' => 'Text',
              'raw' => 'Raw',
              _ => 'Code',
            }, size: 11.5),
            Icon(Icons.arrow_drop_down_rounded, size: 16, color: p.muted),
          ],
        ),
      ),
    );
  }
}
