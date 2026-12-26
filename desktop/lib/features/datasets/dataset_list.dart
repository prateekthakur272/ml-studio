import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/buttons.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart';
import 'datasets_controller.dart';

String taskLabel(String task) => switch (task) {
  'detection' => 'Object detection',
  'classification' => 'Classification',
  'regression' => 'Regression',
  _ => task,
};

/// The project's datasets, on the overview.
class DatasetList extends StatelessWidget {
  const DatasetList({
    super.key,
    required this.project,
    required this.datasets,
    required this.onOpen,
    required this.onRemoved,
  });

  final Project project;
  final DatasetsController datasets;
  final void Function(Dataset) onOpen;
  final void Function(String id) onRemoved;

  Future<void> _add(Future<String?> Function() pick) async {
    final path = await pick();
    if (path != null) await datasets.add(project, path);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: datasets,
    builder: (context, _) {
      final p = context.pal;
      final items = datasets.datasetsOf(project.id) ?? const <Dataset>[];
      final canAdd = datasets.backend.ready && !datasets.adding;
      return PanelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const T('Datasets', size: 14, weight: FontWeight.w700),
                    const SizedBox(width: 8),
                    T('${items.length}', size: 12, color: p.muted),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Btn(
                      label: datasets.adding ? 'Reading…' : 'Add folder',
                      outlined: true,
                      onClick: canAdd ? () => _add(datasets.pickFolder) : null,
                    ),
                    Btn(
                      label: 'Add COCO or CSV file',
                      outlined: true,
                      onClick: canAdd ? () => _add(datasets.pickFile) : null,
                    ),
                  ],
                ),
              ],
            ),
            if (datasets.error case final error?) ...[
              const SizedBox(height: 8),
              NoteBox(error.message, kind: NoteKind.warning),
            ],
            const SizedBox(height: 8),
            if (items.isEmpty)
              T(
                'No datasets yet. Add a COCO, YOLO, Pascal VOC, class-folder '
                'or CSV dataset. Its files are only read.',
                size: 12,
                color: p.muted,
                maxLines: 3,
              ),
            for (final dataset in items)
              InkWell(
                key: ValueKey('dataset-${dataset.id}'),
                onTap: () => onOpen(dataset),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(Icons.dataset_outlined, size: 18, color: p.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            T(dataset.name, size: 13, weight: FontWeight.w600),
                            T(
                              '${dataset.format.toUpperCase()} · '
                              '${taskLabel(dataset.task)} · '
                              '${dataset.sampleCount} samples · '
                              '${dataset.classCount} classes',
                              size: 11.5,
                              color: p.muted,
                              maxLines: 2,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove from the project (files are kept)',
                        iconSize: 16,
                        icon: Icon(Icons.close_rounded, color: p.muted),
                        onPressed: () async {
                          await datasets.remove(project.id, dataset.id);
                          onRemoved(dataset.id);
                        },
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
