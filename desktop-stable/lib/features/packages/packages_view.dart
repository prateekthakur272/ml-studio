import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/modifiers.dart';
import '../../components/card.dart';
import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../core/persistence/project_env.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart';
import 'package_models.dart';
import 'packages_controller.dart';

/// A project's Python packages: what is installed, and a way to look for,
/// add and remove them. The environment is the project's own.
class PackagesView extends StatefulWidget {
  const PackagesView({
    super.key,
    required this.packages,
    required this.project,
    this.onRestartKernels,
    this.otherPython,
    this.searchDelay = const Duration(milliseconds: 350),
  });

  final PackagesController packages;
  final Project project;

  /// Stops the project's running kernels so the next run sees the changes.
  final Future<void> Function()? onRestartKernels;

  /// A Python the user chose for notebooks, which then ignore this environment.
  final String? otherPython;

  /// How long typing pauses before a search starts.
  final Duration searchDelay;

  @override
  State<PackagesView> createState() => _PackagesViewState();
}

class _PackagesViewState extends State<PackagesView> {
  final _extras = <String>{};
  String _query = '';
  String _filter = '';
  Timer? _typing;
  bool _showLog = false;

  PackagesController get _c => widget.packages;
  Project get _project => widget.project;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _c.load(_project));
  }

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _typed(String text) {
    _query = text;
    _typing?.cancel();
    _typing = Timer(widget.searchDelay, () => _c.search(_project, text));
    setState(() {});
  }

  Future<void> _sources() async {
    final now = _c.sourcesOf(_project);
    var index = now.indexUrl;
    var extra = now.extraIndexUrls.join('\n');
    String? problem;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => ModalScaffold(
          title: 'Package sources',
          width: 560,
          onClose: () => Navigator.pop(context),
          actions: [
            Btn(label: 'Cancel', onClick: () => Navigator.pop(context)),
            Btn(
              key: const ValueKey('sources-save'),
              label: 'Save',
              primary: true,
              onClick: () {
                final extras = [
                  for (final line in extra.split('\n'))
                    if (line.trim().isNotEmpty) line.trim(),
                ];
                final bad = [index, ...extras]
                    .map(PackageSources.problemWith)
                    .whereType<String>()
                    .firstOrNull;
                if (bad != null) {
                  setLocal(() => problem = bad);
                  return;
                }
                _c.saveSources(
                  _project,
                  PackageSources(
                    indexUrl: index.trim(),
                    extraIndexUrls: extras,
                  ),
                );
                Navigator.pop(context);
              },
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              T(
                'Where this project gets its packages from. Empty means PyPI. '
                'These are lines of this project’s own uv.toml, in '
                '${ProjectEnv.folderOf(_project.rootPath)}, which you can also '
                'edit by hand.',
                size: 12,
                color: context.pal.muted,
                maxLines: 5,
              ),
              const SizedBox(height: 10),
              Labeled(
                'Main index',
                LineField(
                  key: const ValueKey('sources-index'),
                  value: index,
                  mono: true,
                  hint: 'https://pypi.org/simple',
                  onChanged: (v) => index = v,
                ),
              ),
              Labeled(
                'More indexes, one a line',
                LineField(
                  key: const ValueKey('sources-extra'),
                  value: extra,
                  mono: true,
                  minLines: 2,
                  maxLines: 4,
                  hint: 'https://download.pytorch.org/whl/cpu',
                  onChanged: (v) => extra = v,
                ),
                hint:
                    'A package is taken from whichever index has it. Add only '
                    'indexes you trust.',
              ),
              if (problem case final text?)
                NoteBox(text, kind: NoteKind.warning),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final p = context.pal;
      final state = _c.of(_project);
      return Container(
        color: p.bg,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 940),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _header(context, state),
                if (state.kernelsStale && widget.onRestartKernels != null)
                  _staleBanner(context, state),
                if (state.error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: NoteBox(error, kind: NoteKind.warning),
                  ),
                if (state.busy != null) _progress(context, state),
                if (!state.loaded && state.busy == null)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: T('Reading…', size: 12.5, color: p.muted),
                    ),
                  )
                else if (!state.ready && state.busy == null)
                  _create(context)
                else if (state.ready) ...[
                  const SizedBox(height: 14),
                  _add(context, state),
                  const SizedBox(height: 14),
                  _installed(context, state),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _header(BuildContext context, ProjectPackages state) {
    final p = context.pal;
    final working = state.busy != null;
    return PanelCard(
      padding: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.inventory_2_outlined, size: 20, color: p.accent),
              const SizedBox(width: 10),
              const Expanded(
                child: T('Environment', size: 16, weight: FontWeight.w700),
              ),
              StatusPill(
                label: working
                    ? 'Working'
                    : state.ready
                    ? 'Ready'
                    : state.loaded
                    ? 'No environment'
                    : 'Reading',
                color: working
                    ? p.accent
                    : state.ready
                    ? p.ok
                    : p.muted,
                dot: working,
              ),
            ],
          ),
          const SizedBox(height: 4),
          T(
            state.ready
                ? 'This project’s own environment${state.pythonVersion.isEmpty ? '' : ', Python ${state.pythonVersion}'}. '
                      'Its packages belong to ${_project.name} alone.'
                : 'Each project has its own Python and packages, so one '
                      'project’s libraries never change another’s.',
            size: 12.5,
            color: p.muted,
            maxLines: 3,
          ),
          if (state.ready) ...[
            const SizedBox(height: 4),
            MonoText(
              ProjectEnv.folderOf(_project.rootPath),
              size: 11,
              color: p.muted,
              selectable: true,
            ),
          ],
          if (widget.otherPython case final other?) ...[
            const SizedBox(height: 8),
            NoteBox(
              'Notebooks in this project use the Python you chose '
              '($other) instead of this environment. Clear that choice in a '
              'notebook’s Python dialog to use this one.',
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (state.ready) ...[
                Btn(
                  key: const ValueKey('packages-refresh'),
                  label: 'Refresh',
                  outlined: true,
                  icon: Icons.refresh_rounded,
                  onClick: working ? null : () => _c.load(_project),
                ),
                Btn(
                  key: const ValueKey('packages-sync'),
                  label: 'Reinstall from the lock file',
                  outlined: true,
                  onClick: working || !_c.backend.ready
                      ? null
                      : () => _c.sync(_project),
                ),
              ],
              Btn(
                key: const ValueKey('packages-sources'),
                label: 'Package sources…',
                outlined: true,
                icon: Icons.dns_outlined,
                onClick: _sources,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _staleBanner(BuildContext context, ProjectPackages state) {
    final p = context.pal;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: p.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: p.accent),
          const SizedBox(width: 8),
          const Expanded(
            child: T(
              'Notebooks that are running still have the old packages. '
              'Restart their kernels to use the changes.',
              size: 12.5,
              maxLines: 3,
            ),
          ),
          Btn(
            key: const ValueKey('packages-restart-kernels'),
            label: 'Restart kernels',
            outlined: true,
            onClick: () async {
              await widget.onRestartKernels!();
              _c.kernelsRestarted(_project);
            },
          ),
        ],
      ),
    );
  }

  Widget _progress(BuildContext context, ProjectPackages state) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: PanelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: T('${state.busy}…', size: 13, weight: FontWeight.w600),
                ),
                Btn(
                  key: const ValueKey('packages-cancel'),
                  label: 'Cancel',
                  outlined: true,
                  onClick: () => _c.cancel(_project),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              key: const ValueKey('packages-progress'),
              value: state.progress > 0 ? state.progress : null,
              minHeight: 4,
            ),
            if (state.log.isNotEmpty) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Btn(
                  label: _showLog ? 'Hide details' : 'Show details',
                  flat: true,
                  height: 26,
                  onClick: () => setState(() => _showLog = !_showLog),
                ),
              ),
              if (_showLog)
                AppCard(
                  constraints: const BoxConstraints(maxHeight: 160),
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(8),
                  field: true,
                  child: SingleChildScrollView(
                    reverse: true,
                    child: MonoText(
                      state.log.join('\n'),
                      size: 11,
                      color: p.muted,
                      maxLines: null,
                      softWrap: true,
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: MonoText(state.log.last, size: 11, color: p.muted),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _create(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: PanelCard(
        padding: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const T(
              'Create this project’s environment',
              size: 14,
              weight: FontWeight.w700,
            ),
            const SizedBox(height: 6),
            T(
              'A private Python for this project: everything here runs on it, '
              'including ML Studio’s own services (inspecting and running '
              'models, datasets, notebooks, training). It gets numpy, pandas, '
              'matplotlib, onnxruntime, ipykernel and the libraries ML Studio '
              'needs (a few hundred MB). You do not need Python installed: '
              'ML Studio downloads one of its own the first time. Nothing on '
              'your machine is changed. This needs an internet connection, and '
              'you can add or remove your own packages afterwards.',
              size: 12.5,
              color: p.muted,
              maxLines: 6,
            ),
            const SizedBox(height: 10),
            const T('Also install', size: 12, color: Colors.grey),
            const SizedBox(height: 4),
            Wrap(
              spacing: 14,
              children: [
                for (final (name, label) in optionalPackages)
                  SizedBox(
                    width: 190,
                    child: CheckRow(
                      key: ValueKey('extra-$name'),
                      label: label,
                      value: _extras.contains(name),
                      onChanged: (v) => setState(
                        () => v ? _extras.add(name) : _extras.remove(name),
                      ),
                    ),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Btn(
                key: const ValueKey('packages-create'),
                label: 'Create the environment',
                primary: true,
                onClick: _c.backend.ready
                    ? () => _c.create(_project, extras: _extras.toList())
                    : null,
              ),
            ),
            if (!_c.backend.ready)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: T(
                  'Start the Python worker first.',
                  size: 11.5,
                  color: p.muted,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _add(BuildContext context, ProjectPackages state) {
    final p = context.pal;
    final working = state.busy != null;
    final typed = _query.trim();
    final exact = isRequirement(typed) && typed.length >= 2;
    final shown = state.searchedFor == typed
        ? state.results
        : const <FoundPackage>[];
    return PanelCard(
      padding: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const T('Add a package', size: 14, weight: FontWeight.w700),
          const SizedBox(height: 8),
          LineField(
            key: const ValueKey('packages-search'),
            value: _query,
            hint: 'Search by name, or type a requirement such as pandas>=2',
            onChanged: _typed,
            onSubmitted: (v) {
              _typing?.cancel();
              _c.search(_project, v);
            },
          ),
          const SizedBox(height: 8),
          if (typed.length < 2)
            T(
              'Type at least two letters. PyPI can be searched by exact '
              'name, and popular packages are suggested as you type.',
              size: 11.5,
              color: p.muted,
              maxLines: 3,
            )
          else ...[
            if (exact &&
                (typed.contains(RegExp(r'[<>=!~\[]')) ||
                    !shown.any(
                      (r) => normalisedName(r.name) == normalisedName(typed),
                    )))
              _row(
                context,
                name: 'Add exactly “$typed”',
                subtitle: 'The name and version you typed.',
                action: working
                    ? null
                    : () async {
                        if (await _c.add(_project, [typed])) {
                          setState(() => _query = '');
                        }
                      },
                key: const ValueKey('add-typed'),
              ),
            for (final found in shown)
              _row(
                context,
                name: found.name,
                version: found.version,
                subtitle: found.summary.isEmpty ? '—' : found.summary,
                tag: found.fromPyPI ? 'PyPI' : 'suggestion',
                installed: state.isDirect(found.name),
                alsoNeeded:
                    state.isInstalled(found.name) &&
                    !state.isDirect(found.name),
                action:
                    working ||
                        state.isInstalled(found.name) &&
                            state.isDirect(found.name)
                    ? null
                    : () => _c.add(_project, [found.name]),
                key: ValueKey('add-${normalisedName(found.name)}'),
              ),
            if (state.searching)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: T('Searching…', size: 12, color: p.muted),
              )
            else if (shown.isEmpty && state.searchedFor == typed)
              T(
                state.searchNote.isEmpty ? 'Nothing found.' : state.searchNote,
                size: 12,
                color: p.muted,
                maxLines: 3,
              ),
            if (state.searchNote.isNotEmpty && shown.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: T(
                  state.searchNote,
                  size: 11.5,
                  color: p.warn,
                  maxLines: 2,
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required String name,
    required String subtitle,
    required Key key,
    String version = '',
    String? tag,
    bool installed = false,
    bool alsoNeeded = false,
    required VoidCallback? action,
  }) {
    final p = context.pal;
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: T(name, size: 13, weight: FontWeight.w600)),
                    if (version.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      MonoText(version, size: 11.5, color: p.muted),
                    ],
                    if (tag != null) ...[
                      const SizedBox(width: 8),
                      T(tag, size: 10.5, color: p.muted),
                    ],
                  ],
                ),
                T(subtitle, size: 12, color: p.muted, maxLines: 2),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (installed)
            T('Added', size: 12, color: p.ok)
          else if (alsoNeeded)
            Btn(label: 'Add', outlined: true, onClick: action)
          else
            Btn(label: 'Add', primary: true, onClick: action),
        ],
      ),
    );
  }

  Widget _installed(BuildContext context, ProjectPackages state) {
    final p = context.pal;
    final working = state.busy != null;
    final text = _filter.trim().toLowerCase();
    final shown = [
      for (final package in state.packages)
        if (text.isEmpty || package.name.toLowerCase().contains(text)) package,
    ];
    final direct = state.packages.where((e) => e.direct).length;
    return PanelCard(
      padding: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const T('Installed', size: 14, weight: FontWeight.w700),
              const SizedBox(width: 8),
              T(
                '${state.packages.length} packages · $direct added by you',
                size: 12,
                color: p.muted,
              ),
            ],
          ),
          const SizedBox(height: 8),
          LineField(
            key: const ValueKey('packages-filter'),
            value: _filter,
            hint: 'Filter installed packages',
            onChanged: (v) => setState(() => _filter = v),
          ),
          const SizedBox(height: 6),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: T(
                state.packages.isEmpty ? 'Nothing installed.' : 'No match.',
                size: 12,
                color: p.muted,
              ),
            ),
          for (final (i, package) in shown.indexed)
            HoverBuilder(
              key: ValueKey('installed-${normalisedName(package.name)}'),
              cursor: SystemMouseCursors.basic,
              builder: (context, hovered) => Container(
                constraints: const BoxConstraints(minHeight: 38),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: hovered ? p.hover : null,
                  borderRadius: BorderRadius.circular(kRadiusControl),
                  border: i == 0
                      ? null
                      : Border(top: BorderSide(color: p.border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: T(
                              package.name,
                              size: 13,
                              weight: package.direct
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: package.direct || package.locked
                                  ? p.text
                                  : p.muted,
                            ),
                          ),
                          const SizedBox(width: 8),
                          MonoText(package.version, size: 11.5, color: p.muted),
                        ],
                      ),
                    ),
                    if (package.locked)
                      Tooltip(
                        message:
                            'ML Studio’s own services run on this environment '
                            'and need it',
                        child: T(
                          'part of ML Studio’s runtime',
                          size: 11,
                          color: p.muted,
                        ),
                      )
                    else if (!package.direct)
                      T('needed by another package', size: 11, color: p.muted)
                    else if (requiredPackages.contains(
                      normalisedName(package.name),
                    ))
                      Tooltip(
                        message: 'Notebooks cannot run without it',
                        child: T(
                          'needed for notebooks',
                          size: 11,
                          color: p.muted,
                        ),
                      )
                    else
                      IconBtn(
                        key: ValueKey('remove-${normalisedName(package.name)}'),
                        icon: Icons.delete_outline_rounded,
                        tooltip: 'Remove ${package.name}',
                        size: 26,
                        iconSize: 15,
                        color: p.err,
                        onClick: working
                            ? null
                            : () => _c.remove(_project, [package.name]),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
