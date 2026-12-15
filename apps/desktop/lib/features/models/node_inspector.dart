import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

import '../../components/buttons.dart';
import '../../components/inspector.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'model_list.dart' show formatBytes;
import 'model_view_controller.dart';

/// IDE/DevTools property inspector for the active model or selected node.
class NodeInspector extends StatelessWidget {
  const NodeInspector({super.key, required this.controller, this.onClose});

  final ModelViewController controller;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final ir = controller.ir;
    final graph = controller.graph;
    final id = controller.selectedId;

    if (ir == null || graph == null) {
      return InspectorPanel(
        targetBadge: 'Model',
        onClose: onClose,
        sections: const [
          InspectorSectionData(
            id: 'loading',
            title: 'STATUS',
            entries: [InspectorEntry(label: 'State', value: 'Loading…')],
          ),
        ],
      );
    }

    Color supportColor(String level) => switch (level) {
      'full' => p.ok,
      'partial' => p.warn,
      _ => p.err,
    };

    List<InspectorEntry> tensorEntries(Iterable<String> names) => [
      for (final name in names)
        if (name.isNotEmpty)
          () {
            final info = graph.tensors[name];
            final isParam = graph.parameterNames.contains(name);
            return InspectorEntry(
              label: name,
              badge: isParam ? 'parameter' : null,
              value: info == null ? 'no metadata (unknown)' : describe(info),
              valueColor: info == null ? p.muted : null,
            );
          }(),
    ];

    if (id == null) {
      final opsets = ir.opsets.entries
          .map((e) => '${e.key} ${e.value}')
          .join(', ');
      final producer =
          '${ir.framework ?? 'unknown'} ${ir.frameworkVersion ?? ''}'.trim();
      return InspectorPanel(
        targetBadge: 'Model',
        targetColor: p.accent,
        onClose: onClose,
        summary: InspectorTargetCard(
          icon: Icons.account_tree_rounded,
          title: ir.name,
          subtitle: '${ir.sourceFormat} · ${graph.nodes.length} nodes',
        ),
        sections: [
          InspectorSectionData(
            id: 'model',
            title: 'MODEL',
            entries: [
              InspectorEntry(label: 'Model', value: ir.name, mono: false),
              InspectorEntry(
                label: 'Format',
                value: '${ir.sourceFormat} · opsets $opsets',
              ),
              InspectorEntry(label: 'Producer', value: producer),
              InspectorEntry(
                label: 'Support',
                value: ir.supportLevel,
                valueColor: supportColor(ir.supportLevel),
              ),
              InspectorEntry(
                label: 'Stored tensors',
                value: '${graph.initializers.length}',
              ),
            ],
          ),
          InspectorSectionData(
            id: 'graph',
            title: 'GRAPH SUMMARY',
            entries: [
              InspectorEntry(label: 'Graph', value: graph.name),
              InspectorEntry(label: 'Nodes', value: '${graph.nodes.length}'),
              InspectorEntry(label: 'Edges', value: '${graph.edges.length}'),
              InspectorEntry(
                label: 'Inputs / Outputs',
                value: '${graph.inputs.length} / ${graph.outputs.length}',
              ),
            ],
          ),
        ],
        footer: T('Select a node to inspect it.', size: 11.5, color: p.muted),
      );
    }

    final node = controller.scene!.nodes[controller.scene!.indexOf(id)];
    final clearBtn = IconBtn(
      tooltip: 'Back to model summary',
      icon: Icons.close_rounded,
      size: 22,
      iconSize: 13,
      onClick: () => controller.select(null),
    );

    switch (node.kind) {
      case SceneNodeKind.input:
        final tensor = graph.inputs[node.index];
        return InspectorPanel(
          targetBadge: 'Input',
          targetColor: p.ok,
          onClose: onClose,
          summary: InspectorTargetCard(
            icon: Icons.login_rounded,
            accent: p.ok,
            title: tensor.name,
            subtitle: '${tensor.dtype} · ${tensor.shapeLabel}',
            action: clearBtn,
          ),
          sections: [
            InspectorSectionData(
              id: 'input',
              title: 'INPUT',
              entries: [
                InspectorEntry(label: 'Graph input', value: tensor.name),
                InspectorEntry(label: 'Metadata', value: describe(tensor)),
                if (tensor.sourceDtype case final src?)
                  InspectorEntry(label: 'Source dtype', value: src),
              ],
            ),
          ],
        );

      case SceneNodeKind.output:
        final tensor = graph.outputs[node.index];
        return InspectorPanel(
          targetBadge: 'Output',
          targetColor: p.accent,
          onClose: onClose,
          summary: InspectorTargetCard(
            icon: Icons.logout_rounded,
            accent: p.accent,
            title: tensor.name,
            subtitle: '${tensor.dtype} · ${tensor.shapeLabel}',
            action: clearBtn,
          ),
          sections: [
            InspectorSectionData(
              id: 'output',
              title: 'OUTPUT',
              entries: [
                InspectorEntry(label: 'Graph output', value: tensor.name),
                InspectorEntry(label: 'Metadata', value: describe(tensor)),
                if (tensor.sourceDtype case final src?)
                  InspectorEntry(label: 'Source dtype', value: src),
              ],
            ),
          ],
        );

      case SceneNodeKind.operator:
        final op = graph.nodes[node.index];
        final attrEntries = <InspectorEntry>[];
        final subgraphButtons = <Widget>[];
        for (final attribute in op.attributes) {
          if (attribute.graphIds.isEmpty) {
            final more = attribute.totalItems;
            attrEntries.add(
              InspectorEntry(
                label: attribute.name,
                badge: attribute.type,
                value:
                    '${attribute.value}${more == null ? '' : ' … $more items in total'}',
              ),
            );
          } else {
            for (final graphId in attribute.graphIds) {
              subgraphButtons.add(
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Btn(
                    label: 'Open ${attribute.name} subgraph',
                    icon: Icons.account_tree_rounded,
                    height: 26,
                    fontSize: 11.5,
                    outlined: true,
                    onClick: () => controller.showGraph(graphId),
                  ),
                ),
              );
            }
          }
        }
        final inputEntries = tensorEntries(op.inputs);
        final outputEntries = tensorEntries(op.outputs);

        return InspectorPanel(
          targetBadge: 'Operator',
          targetColor: supportColor(op.supportLevel),
          onClose: onClose,
          summary: InspectorTargetCard(
            icon: Icons.memory_rounded,
            accent: supportColor(op.supportLevel),
            title: op.operator,
            subtitle: op.domain,
            action: clearBtn,
          ),
          sections: [
            InspectorSectionData(
              id: 'operator',
              title: 'OPERATOR',
              entries: [
                InspectorEntry(
                  label: 'Operator',
                  value: '${op.operator} (${op.domain})',
                ),
                InspectorEntry(
                  label: 'Source name',
                  value: op.sourceId ?? 'unnamed in the file',
                ),
                if (op.supportLevel != 'full')
                  InspectorEntry(
                    label: 'Support',
                    value: op.supportLevel,
                    valueColor: supportColor(op.supportLevel),
                  ),
              ],
            ),
            InspectorSectionData(
              id: 'attributes',
              title: 'ATTRIBUTES',
              entries: attrEntries,
              trailingContent: subgraphButtons.isNotEmpty
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: subgraphButtons,
                    )
                  : (attrEntries.isEmpty
                        ? T('None declared.', size: 11.5, color: p.muted)
                        : null),
            ),
            InspectorSectionData(
              id: 'inputs',
              title: 'INPUTS',
              entries: inputEntries,
            ),
            InspectorSectionData(
              id: 'outputs',
              title: 'OUTPUTS',
              entries: outputEntries,
            ),
          ],
        );
    }
  }

  /// States whether a shape was declared, inferred or is unknown.
  static String describe(TensorInfo info) => [
    info.dtype,
    info.shapeLabel,
    info.provenance,
    if (info.isDynamic) 'dynamic',
    if (info.byteSize case final size?) formatBytes(size),
    if (info.external) 'external data',
  ].join(' · ');
}
