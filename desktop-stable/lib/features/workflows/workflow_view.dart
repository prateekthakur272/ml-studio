import 'package:material_ui/material_ui.dart';

import '../../components/card.dart';
import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart';
import '../presets/preset_bar.dart';
import '../presets/presets_controller.dart';
import 'run_settings_fields.dart';
import 'workflow_models.dart';
import 'workflows_controller.dart';

/// One workflow as a panel: its steps with their settings as fields, how they wait for each other, and how it ran. The
/// definition is a file in the project, but nobody opens it: everything is set here and saved here.
class WorkflowView extends StatefulWidget {
  const WorkflowView({
    super.key,
    required this.controller,
    required this.projectId,
    required this.name,
    this.datasetNames = const [],
    this.modelChoices = const [],
    this.presets,
    this.onRenamed,
    this.onDeleted,
  });

  /// Saved settings a step can start from; no preset line on a step when null.
  final PresetsController? presets;
  final WorkflowsController controller;
  final String projectId;

  /// The saved workflow this panel is for.
  final String name;

  /// The mounted datasets, by name: what a step's `dataset` is.
  final List<String> datasetNames;

  /// Models of the project an evaluation can score: label and absolute path.
  final List<(String, String)> modelChoices;

  /// The workflow was saved under another name.
  final ValueChanged<String>? onRenamed;
  final VoidCallback? onDeleted;

  @override
  State<WorkflowView> createState() => _WorkflowViewState();
}

class _WorkflowViewState extends State<WorkflowView> {
  WorkflowDef? _draft;
  WorkflowDef? _baseline;
  final _fieldProblems = <String, String>{};
  String? _hostProblem;
  bool _saving = false;
  bool _earlier = false;

  WorkflowsController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_saved);
    _saved();
  }

  @override
  void dispose() {
    _c.removeListener(_saved);
    super.dispose();
  }

  /// What is saved changed (this panel saved it, or a file was edited by hand): start the draft again from it, unless
  /// there are edits that would be lost.
  void _saved() {
    final saved = _c.workflow(widget.projectId, widget.name);
    if (saved == null) {
      if (mounted) setState(() {});
      return;
    }
    final base = _baseline;
    final untouched = _draft == null || (base != null && _draft!.sameAs(base));
    if (base == null || !saved.sameAs(base)) {
      _baseline = saved.copy();
      if (untouched) _draft = saved.copy();
      _fieldProblems.clear();
      if (mounted) setState(() {});
    }
  }

  bool get _dirty =>
      _draft != null && _baseline != null && !_draft!.sameAs(_baseline!);

  List<String> get _problems => [
    ..._draft?.problems() ?? const <String>[],
    ..._fieldProblems.values,
  ];

  /// Steps with nothing to work on, said before the host has to.
  List<String> get _unfinished => [
    for (final s in _draft?.steps ?? const <WorkflowStep>[])
      if ('${s.config['dataset'] ?? ''}'.isEmpty)
        'Step "${s.id}": choose a dataset.'
      else if (s.kind == 'evaluate' && s.config['model'] == null)
        'Step "${s.id}": choose the model to score.',
  ];

  void _edit(VoidCallback change) => setState(() {
    change();
    _hostProblem = null;
  });

  Future<void> _save() async {
    final draft = _draft!;
    setState(() {
      _saving = true;
      _hostProblem = null;
    });
    final replacing = _baseline!.name;
    final message = await _c.save(
      widget.projectId,
      draft,
      replacing: replacing,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _hostProblem = message;
    });
    if (message == null && draft.name != replacing) {
      widget.onRenamed?.call(draft.name);
    }
  }

  Future<void> _run() async {
    final message = await _c.start(widget.projectId, widget.name);
    if (mounted) setState(() => _hostProblem = message);
  }

  Future<void> _delete() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => ModalScaffold(
        title: 'Delete workflow',
        width: 420,
        onClose: () => Navigator.pop(context, false),
        actions: [
          Btn(label: 'Cancel', onClick: () => Navigator.pop(context, false)),
          Btn(
            key: const ValueKey('workflow-delete-confirm'),
            label: 'Delete',
            danger: true,
            onClick: () => Navigator.pop(context, true),
          ),
        ],
        child: T(
          'Delete "${widget.name}"? Its earlier runs stay in the list of runs, '
          'but the workflow itself cannot be brought back.',
          size: 12.5,
          maxLines: 4,
        ),
      ),
    );
    if (sure != true) return;
    final message = await _c.remove(widget.projectId, widget.name);
    if (!mounted) return;
    if (message == null) {
      widget.onDeleted?.call();
    } else {
      setState(() => _hostProblem = message);
    }
  }

  void _addStep(String kind) => _edit(() {
    final draft = _draft!;
    draft.steps.add(
      WorkflowStep(
        id: draft.freshId(kind),
        kind: kind,
        config: defaultsFor(kind),
      ),
    );
  });

  void _removeStep(int index) => _edit(() {
    final draft = _draft!;
    final gone = draft.steps.removeAt(index);
    for (final s in draft.steps) {
      s.needs = [
        for (final n in s.needs)
          if (n != gone.id) n,
      ];
    }
    _fieldProblems.removeWhere((k, _) => k.startsWith('${gone.id}/'));
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final p = context.pal;
      final draft = _draft;
      if (draft == null) {
        return Center(
          child: T(
            _c.isLoaded(widget.projectId)
                ? 'This workflow is not in the project any more.'
                : 'Reading the project’s workflows…',
            size: 13,
            color: p.muted,
          ),
        );
      }
      final problems = [..._problems, ..._unfinished];
      final structure = _problems;
      final runs = _c.runsOf(widget.projectId, widget.name);
      final running = runs.isNotEmpty && runs.first.running;
      return Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.account_tree_outlined,
                      size: 18,
                      color: p.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: T(
                        widget.name,
                        size: 16,
                        weight: FontWeight.w700,
                        maxLines: 1,
                      ),
                    ),
                    Flexible(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.end,
                        children: [
                          Btn(
                            key: const ValueKey('workflow-save'),
                            label: _saving ? 'Saving…' : 'Save',
                            icon: Icons.save_outlined,
                            primary: true,
                            onClick: structure.isEmpty && _dirty && !_saving
                                ? _save
                                : null,
                          ),
                          if (running)
                            Btn(
                              key: const ValueKey('workflow-cancel'),
                              label: 'Cancel run',
                              icon: Icons.stop_rounded,
                              onClick: () =>
                                  _c.cancel(widget.projectId, runs.first.id),
                            )
                          else
                            Btn(
                              key: const ValueKey('workflow-run'),
                              label: 'Run workflow',
                              icon: Icons.play_arrow_rounded,
                              onClick: !_dirty && problems.isEmpty
                                  ? _run
                                  : null,
                            ),
                          Btn(
                            key: const ValueKey('workflow-delete'),
                            label: 'Delete',
                            icon: Icons.delete_outline_rounded,
                            outlined: true,
                            onClick: running ? null : _delete,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Labeled(
                  'Name',
                  LineField(
                    key: const ValueKey('workflow-name'),
                    value: draft.name,
                    onChanged: (v) => _edit(() => draft.name = v),
                  ),
                ),
                for (var i = 0; i < draft.steps.length; i++)
                  _StepCard(
                    key: ValueKey('step-$i'),
                    step: draft.steps[i],
                    workflow: draft,
                    datasetNames: widget.datasetNames,
                    modelChoices: widget.modelChoices,
                    presets: widget.presets,
                    projectId: widget.projectId,
                    problems: _fieldProblems,
                    onEdit: _edit,
                    onRemove: () => _removeStep(i),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Btn(
                      key: const ValueKey('add-train-step'),
                      label: 'Add a training step',
                      icon: Icons.model_training_rounded,
                      outlined: true,
                      onClick: () => _addStep('train'),
                    ),
                    Btn(
                      key: const ValueKey('add-evaluate-step'),
                      label: 'Add an evaluation step',
                      icon: Icons.bar_chart_rounded,
                      outlined: true,
                      onClick: () => _addStep('evaluate'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final message in problems)
                  NoteBox(message, kind: NoteKind.warning),
                if (_hostProblem != null)
                  NoteBox(_hostProblem!, kind: NoteKind.error),
                if (_dirty && structure.isEmpty)
                  const NoteBox(
                    'Save before running: a run uses what is saved.',
                  ),
                if (runs.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _RunPanel(run: runs.first),
                  if (runs.length > 1) ...[
                    const SizedBox(height: 6),
                    GestureDetector(
                      key: const ValueKey('workflow-earlier'),
                      onTap: () => setState(() => _earlier = !_earlier),
                      child: T(
                        _earlier
                            ? 'Hide earlier runs'
                            : 'Earlier runs (${runs.length - 1})',
                        size: 11.5,
                        color: p.accent,
                      ),
                    ),
                    if (_earlier)
                      for (final r in runs.skip(1)) _RunPanel(run: r),
                  ],
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    super.key,
    required this.step,
    required this.workflow,
    required this.datasetNames,
    required this.modelChoices,
    required this.problems,
    required this.onEdit,
    required this.onRemove,
    this.presets,
    this.projectId = '',
  });

  final PresetsController? presets;
  final String projectId;

  final WorkflowStep step;
  final WorkflowDef workflow;
  final List<String> datasetNames;
  final List<(String, String)> modelChoices;
  final Map<String, String> problems;
  final void Function(VoidCallback change) onEdit;
  final VoidCallback onRemove;

  /// The step's settings become the preset's, over what the step had; a setting it does not say stays. A step that
  /// waits for another's model keeps doing so unless the preset names a model of its own.
  void _applyPreset(Preset preset) => onEdit(() {
    final keep = step.config['model'];
    final copy = preset.copy().config;
    step.config = {...step.config, ...copy};
    if (!copy.containsKey('model') && keep != null) step.config['model'] = keep;
    problems.removeWhere((k, _) => k.startsWith('${step.id}/'));
  });

  /// A preset holds plain settings, so a step that scores another step's model cannot be one.
  String? _refuseSaving() => step.config['model'] is Map
      ? 'This step scores the model another step makes, which a preset cannot hold. '
            'Choose a model file for it first.'
      : null;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final after = workflow.possibleNeeds(step.id);
    final model = step.config['model'];
    final modelFrom = model is Map ? '${model['from']}' : null;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              StatusPill(
                label: step.kind == 'train' ? 'Training' : 'Evaluation',
                color: p.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LineField(
                  key: ValueKey('${step.id}/id'),
                  value: step.id,
                  onChanged: (v) => onEdit(() {
                    if (v.isNotEmpty) workflow.renameStep(step.id, v);
                  }),
                ),
              ),
              const SizedBox(width: 8),
              Btn(
                key: ValueKey('${step.id}/remove'),
                label: 'Remove',
                icon: Icons.close_rounded,
                outlined: true,
                onClick: onRemove,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (after.isNotEmpty) ...[
            T('Runs after', size: 11.5, color: p.muted),
            Wrap(
              spacing: 14,
              children: [
                for (final id in after)
                  SizedBox(
                    width: 160,
                    child: CheckRow(
                      label: id,
                      value: step.needs.contains(id),
                      // A step that uses another's output has to wait for it.
                      onChanged: id == modelFrom
                          ? null
                          : (on) => onEdit(
                              () => step.needs = on
                                  ? [...step.needs, id]
                                  : [
                                      for (final n in step.needs)
                                        if (n != id) n,
                                    ],
                            ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
          ],
          if (presets case final presets?)
            PresetBar(
              idKey: '-${step.id}',
              controller: presets,
              projectId: projectId,
              kind: step.kind,
              onApply: _applyPreset,
              currentConfig: () => {...step.config},
              refusal: _refuseSaving,
            ),
          RunSettingsFields(
            idKey: step.id,
            kind: step.kind,
            config: step.config,
            datasetNames: datasetNames,
            modelChoices: modelChoices,
            problems: problems,
            scope: 'Step "${step.id}"',
            onEdit: onEdit,
            modelSources: [
              for (final id in after)
                if (workflow.steps.firstWhere((s) => s.id == id).kind ==
                    'train')
                  id,
            ],
            onUseOutputOf: (id) {
              if (!step.needs.contains(id)) step.needs = [...step.needs, id];
            },
          ),
        ],
      ),
    );
  }
}

class _RunPanel extends StatelessWidget {
  const _RunPanel({required this.run});

  final WorkflowRunInfo run;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Color color(String status) => switch (status) {
      'completed' => p.ok,
      'running' => p.accent,
      'failed' => p.err,
      _ => p.muted,
    };
    return Container(
      key: ValueKey('workflow-run-${run.id}'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusPill(
                label: describeStatus(run.status),
                color: color(run.status),
                dot: true,
              ),
              const SizedBox(width: 10),
              T(
                '${run.createdAt.toLocal()}'.split('.').first,
                size: 11.5,
                color: p.muted,
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final s in run.steps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 90,
                    child: T(
                      describeStatus(s.status),
                      size: 12,
                      color: color(s.status),
                    ),
                  ),
                  Expanded(
                    child: T(
                      [
                        s.id,
                        if (s.output != null) '→ ${s.output}',
                        if (s.error != null) s.error!,
                      ].join('  '),
                      size: 12,
                      maxLines: 3,
                      color: s.error != null ? p.err : p.text,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
