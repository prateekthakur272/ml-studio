import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/inspector.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'inspector_widgets.dart';
import 'model_formats.dart';
import 'tensors/format_details.dart';
import 'model_list.dart' show formatBytes;
import 'model_view_controller.dart';

/// Sections describing the whole model, shown when no node is selected.
List<InspectorSectionData> modelSections(
  BuildContext context,
  ModelViewController controller,
) {
  final p = context.pal;
  final ir = controller.ir!;
  final graph = controller.graph!;
  final producer = [
    ir.framework ?? 'unknown',
    ir.frameworkVersion ?? '',
  ].join(' ').trim();
  var modelParams = 0;
  var modelBytes = 0;
  for (final g in ir.graphs) {
    modelParams += g.parameterTotals.$1;
    modelBytes += g.parameterTotals.$2;
  }
  final (graphParams, graphBytes) = graph.parameterTotals;

  Widget tensors(List<TensorInfo> items, String prefix) => items.isEmpty
      ? const EmptyNote('None.')
      : Column(
          children: [
            for (final (i, tensor) in items.indexed)
              TensorCard(
                name: tensor.name,
                info: tensor,
                onNameTap: () => controller.select('$prefix:$i', reveal: true),
              ),
          ],
        );

  return [
    InspectorSectionData(
      id: 'model',
      title: 'MODEL PROPERTIES',
      entries: [
        InspectorEntry(label: 'Name', value: ir.name, mono: false),
        InspectorEntry(label: 'Format', value: formatName(ir.sourceFormat)),
        InspectorEntry(label: 'Producer', value: producer),
        if (ir.irVersion != null)
          InspectorEntry(label: 'IR version', value: '${ir.irVersion}'),
        if (ir.modelVersion != null)
          InspectorEntry(label: 'Model version', value: '${ir.modelVersion}'),
        InspectorEntry(
          label: 'Support',
          value: ir.supportLevel,
          valueColor: supportColor(p, ir.supportLevel),
        ),
        InspectorEntry(
          label: 'Parameters',
          value:
              '${formatCount(modelParams)} · ${formatBytes(modelBytes)}'
              '${ir.graphs.length > 1 ? ' (all ${ir.graphs.length} graphs)' : ''}',
        ),
        if (ir.docString.isNotEmpty)
          InspectorEntry(
            label: 'Description',
            value: ir.docString,
            mono: false,
          ),
      ],
    ),
    for (final section in formatSections(ir.formatDetails))
      InspectorSectionData(
        id: 'format-${section.title}',
        title: section.title == 'GENERAL' ? 'FORMAT DETAILS' : section.title,
        entries: [
          for (final (label, value) in section.entries.take(100))
            InspectorEntry(label: label, value: value),
        ],
      ),
    if (ir.opsets.isNotEmpty || ir.sourceFormat == 'onnx')
      InspectorSectionData(
        id: 'opsets',
        title: 'OPSET IMPORTS',
        entries: [
          for (final e in ir.opsets.entries)
            InspectorEntry(label: e.key, value: 'version ${e.value}'),
        ],
        trailingContent: ir.opsets.isEmpty
            ? const EmptyNote('The model imports no operator sets.')
            : null,
      ),
    if (ir.metadataProps.isNotEmpty)
      InspectorSectionData(
        id: 'metadata',
        title: 'METADATA',
        entries: [
          for (final e in ir.metadataProps.entries)
            InspectorEntry(label: e.key, value: e.value, mono: false),
        ],
      ),
    InspectorSectionData(
      id: 'graph',
      title: 'GRAPH',
      entries: [
        InspectorEntry(
          label: 'Name',
          value: graph.name.isEmpty ? '(unnamed)' : graph.name,
        ),
        InspectorEntry(label: 'Nodes', value: formatCount(graph.nodes.length)),
        InspectorEntry(label: 'Edges', value: formatCount(graph.edges.length)),
        InspectorEntry(
          label: 'Stored tensors',
          value: formatCount(graph.initializers.length),
        ),
        InspectorEntry(
          label: 'Parameters',
          value: '${formatCount(graphParams)} · ${formatBytes(graphBytes)}',
        ),
        if (graph.docString.isNotEmpty)
          InspectorEntry(
            label: 'Description',
            value: graph.docString,
            mono: false,
          ),
      ],
    ),
    InspectorSectionData(
      id: 'graph-inputs',
      title: 'GRAPH INPUTS',
      badgeCount: graph.inputs.length,
      trailingContent: tensors(graph.inputs, 'input'),
    ),
    InspectorSectionData(
      id: 'graph-outputs',
      title: 'GRAPH OUTPUTS',
      badgeCount: graph.outputs.length,
      trailingContent: tensors(graph.outputs, 'output'),
    ),
    InspectorSectionData(
      id: 'operators',
      title: 'OPERATORS',
      badgeCount: graph.operatorCounts.length,
      trailingContent: graph.nodes.isEmpty
          ? const EmptyNote('This graph has no operators.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                T(
                  'Tap an operator to show only its nodes.',
                  size: 10.5,
                  color: p.muted,
                ),
                const SizedBox(height: 4),
                OperatorHistogram(
                  counts: graph.operatorCounts,
                  selected: controller.operatorFilter,
                  onTap: controller.toggleOperator,
                ),
              ],
            ),
    ),
  ];
}
