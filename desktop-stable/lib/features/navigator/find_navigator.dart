import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../evaluations/evaluations_controller.dart';
import '../models/models_controller.dart';
import '../training/training_controller.dart';
import '../datasets/datasets_controller.dart';
import '../workflows/workflow_models.dart';
import '../workflows/workflows_controller.dart';

/// One place a search found something.
class FindHit {
  const FindHit({
    required this.group,
    required this.icon,
    required this.title,
    this.detail,
    required this.open,
  });

  final String group;
  final IconData icon;
  final String title;

  /// The line that matched, when the match is inside the item and not its name.
  final String? detail;
  final VoidCallback open;
}

/// What the search looks in: the project's models, datasets, notebooks, workflows and runs, by name, and inside a notebook's
/// cells and a workflow's steps.
class ProjectSearch {
  const ProjectSearch({
    required this.project,
    required this.models,
    this.datasets,
    this.training,
    this.evaluations,
    this.workflows,
    required this.onOpenModel,
    this.onOpenDataset,
    this.onOpenNotebook,
    this.onOpenWorkflow,
    this.onOpenTraining,
    this.onOpenEvaluation,
  });

  final Project project;
  final ModelsController models;
  final DatasetsController? datasets;
  final TrainingController? training;
  final EvaluationsController? evaluations;
  final WorkflowsController? workflows;
  final ValueChanged<Artifact> onOpenModel;
  final ValueChanged<Dataset>? onOpenDataset;
  final ValueChanged<String>? onOpenNotebook;
  final ValueChanged<String>? onOpenWorkflow;
  final ValueChanged<TrainingRun>? onOpenTraining;
  final ValueChanged<EvaluationRun>? onOpenEvaluation;

  static bool _has(String text, String query) =>
      text.toLowerCase().contains(query);

  /// The hits for [text], grouped in the order the groups are listed here. Empty for a blank query.
  List<FindHit> search(String text) {
    final q = text.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final id = project.id;
    final hits = <FindHit>[];

    for (final (artifact, _) in models.modelsOf(id) ?? const <ModelEntry>[]) {
      if (_has('${artifact.displayName} ${artifact.format}', q)) {
        hits.add(
          FindHit(
            group: artifact.artifactKind == 'weights_only'
                ? 'Weights'
                : 'Models',
            icon: artifact.artifactKind == 'weights_only'
                ? Icons.data_array_rounded
                : Icons.account_tree_rounded,
            title: artifact.displayName,
            detail: artifact.format,
            open: () => onOpenModel(artifact),
          ),
        );
      }
    }

    for (final d in datasets?.datasetsOf(id) ?? const <Dataset>[]) {
      if (_has('${d.name} ${d.path}', q)) {
        hits.add(
          FindHit(
            group: 'Datasets',
            icon: Icons.table_chart_outlined,
            title: d.name,
            detail: d.path,
            open: () => onOpenDataset?.call(d),
          ),
        );
      }
    }

    hits.addAll(_notebooks(q));

    for (final w in workflows?.workflowsOf(id) ?? const <WorkflowDef>[]) {
      final inside = _inWorkflow(w, q);
      if (_has(w.name, q) || inside != null) {
        hits.add(
          FindHit(
            group: 'Workflows',
            icon: Icons.account_tree_outlined,
            title: w.name,
            detail: _has(w.name, q) ? null : inside,
            open: () => onOpenWorkflow?.call(w.name),
          ),
        );
      }
    }

    for (final r in training?.runsOf(id) ?? const <TrainingRun>[]) {
      if (_has('${r.name} ${r.datasetName} ${r.architecture}', q)) {
        hits.add(
          FindHit(
            group: 'Runs',
            icon: Icons.model_training_rounded,
            title: r.name,
            detail: 'training on ${r.datasetName}',
            open: () => onOpenTraining?.call(r),
          ),
        );
      }
    }
    for (final r in evaluations?.runsOf(id) ?? const <EvaluationRun>[]) {
      if (_has('${r.modelName} ${r.datasetName}', q)) {
        hits.add(
          FindHit(
            group: 'Runs',
            icon: Icons.bar_chart_rounded,
            title: '${r.modelName} on ${r.datasetName}',
            detail: 'evaluation',
            open: () => onOpenEvaluation?.call(r),
          ),
        );
      }
    }
    return hits;
  }

  /// A step of the workflow that says [q] (its id, or a setting that is text), or null.
  static String? _inWorkflow(WorkflowDef w, String q) {
    for (final s in w.steps) {
      if (_has(s.id, q)) return 'step ${s.id}';
      for (final e in s.config.entries) {
        final v = e.value;
        if (v is String && _has(v, q)) return 'step ${s.id}: ${e.key} = $v';
      }
    }
    return null;
  }

  List<FindHit> _notebooks(String q) {
    final folder = Directory(p.join(project.rootPath, 'notebooks'));
    if (!folder.existsSync()) return const [];
    final hits = <FindHit>[];
    final files = [
      for (final f in folder.listSync(followLinks: false))
        if (f is File && f.path.toLowerCase().endsWith('.ipynb')) f,
    ]..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final name = p.basenameWithoutExtension(file.path);
      final line = _firstLineWith(file, q);
      if (_has(name, q) || line != null) {
        hits.add(
          FindHit(
            group: 'Notebooks',
            icon: Icons.article_outlined,
            title: name,
            detail: _has(name, q) ? null : line,
            open: () => onOpenNotebook?.call(file.path),
          ),
        );
      }
    }
    return hits;
  }

  /// The first line of a notebook's cells that says [q].
  static String? _firstLineWith(File file, String q) {
    try {
      final doc = jsonDecode(file.readAsStringSync());
      for (final cell
          in (doc is Map ? doc['cells'] : null) as List? ?? const []) {
        final source = cell is Map ? cell['source'] : null;
        final text = source is List ? source.join() : '$source';
        for (final line in const LineSplitter().convert(text)) {
          if (_has(line, q)) return line.trim();
        }
      }
    } on Object {
      // A notebook that cannot be read has nothing to find.
    }
    return null;
  }
}

/// The Find navigator: a search box and what the search found, grouped by what it is.
class FindNavigator extends StatefulWidget {
  const FindNavigator({super.key, required this.search, this.initial = ''});

  final ProjectSearch search;
  final String initial;

  @override
  State<FindNavigator> createState() => _FindNavigatorState();
}

class _FindNavigatorState extends State<FindNavigator> {
  late final _controller = TextEditingController(text: widget.initial);
  String _query = '';

  @override
  void initState() {
    super.initState();
    _query = widget.initial;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final hits = widget.search.search(_query);
    final groups = <String, List<FindHit>>{};
    for (final h in hits) {
      groups.putIfAbsent(h.group, () => []).add(h);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: pal.field,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: pal.border),
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 13, color: pal.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    key: const ValueKey('find-field'),
                    controller: _controller,
                    autofocus: true,
                    style: TextStyle(fontSize: 12, color: pal.text),
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText:
                          'Find in models, datasets, notebooks, workflows…',
                      hintStyle: TextStyle(fontSize: 12, color: pal.muted),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: _query.trim().isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: T(
                    'Type to search names, and inside notebooks and workflows.',
                    size: 12,
                    color: pal.muted,
                    maxLines: 3,
                  ),
                )
              : hits.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: T(
                    'Nothing found for “${_query.trim()}”.',
                    size: 12,
                    color: pal.muted,
                  ),
                )
              : ListView(
                  children: [
                    for (final e in groups.entries) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
                        child: T(
                          '${e.key.toUpperCase()}  ${e.value.length}',
                          size: 10.5,
                          weight: FontWeight.w600,
                          color: pal.muted,
                        ),
                      ),
                      for (final h in e.value)
                        HoverBuilder(
                          cursor: SystemMouseCursors.click,
                          onTap: h.open,
                          builder: (context, hovered) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            color: hovered
                                ? pal.hover.withValues(alpha: 0.7)
                                : null,
                            child: Row(
                              children: [
                                Icon(h.icon, size: 13.5, color: pal.muted),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      T(
                                        h.title,
                                        size: 12.5,
                                        weight: FontWeight.w600,
                                        maxLines: 1,
                                      ),
                                      if (h.detail != null)
                                        T(
                                          h.detail!,
                                          size: 11,
                                          color: pal.muted,
                                          maxLines: 1,
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}
