import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

import '../../components/buttons.dart';
import '../../components/inspector.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'inspector_widgets.dart';
import 'model_properties.dart';
import 'model_view_controller.dart';
import 'tensors/tensor_values_view.dart';

/// Netron-style properties panel: the model when nothing is selected, else the
/// selected node with its attributes, inputs and outputs.
class NodeInspector extends StatelessWidget {
  const NodeInspector({super.key, required this.controller, this.onClose});

  final ModelViewController controller;
  final VoidCallback? onClose;

  /// States whether a shape was declared, inferred or is unknown.
  static String describe(TensorInfo info) => describeTensor(info);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final p = context.pal;
    final ir = controller.ir;
    final graph = controller.graph;
    final scene = controller.scene;
    if (ir == null || graph == null || scene == null) {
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

    final id = controller.selectedId;
    final selected = id == null ? -1 : scene.indexOf(id);
    if (selected < 0) {
      return InspectorPanel(
        targetBadge: 'Model',
        targetColor: p.accent,
        onClose: onClose,
        summary: InspectorTargetCard(
          icon: Icons.account_tree_rounded,
          title: ir.name,
          subtitle: '${ir.sourceFormat} · ${graph.nodes.length} nodes',
        ),
        sections: modelSections(context, controller),
        footer: T(
          'Select a node to inspect it. Arrow keys move along the graph.',
          size: 11.5,
          color: p.muted,
          maxLines: 2,
        ),
      );
    }

    final node = scene.nodes[selected];
    final clearBtn = IconBtn(
      tooltip: 'Back to model properties',
      icon: Icons.close_rounded,
      size: 22,
      iconSize: 13,
      onClick: () => controller.select(null),
    );
    return switch (node.kind) {
      SceneNodeKind.input ||
      SceneNodeKind.output => _graphIo(context, node, clearBtn),
      SceneNodeKind.operator => _operator(
        context,
        graph.nodes[node.index],
        clearBtn,
      ),
    };
  }

  String _label(String sceneId) {
    final scene = controller.scene!;
    final node = scene.nodes[scene.indexOf(sceneId)];
    return switch (node.kind) {
      SceneNodeKind.input => 'Graph input ${node.title}',
      SceneNodeKind.output => 'Graph output ${node.title}',
      SceneNodeKind.operator => node.title,
    };
  }

  Widget _link(String prefix, String sceneId) {
    final scene = controller.scene!;
    final node = scene.nodes[scene.indexOf(sceneId)];
    return NodeLink(
      label: '$prefix${_label(sceneId)}',
      caption: node.kind == SceneNodeKind.operator ? node.subtitle : null,
      onTap: () => controller.select(sceneId, reveal: true),
    );
  }

  List<Widget> _producerLinks(
    BuildContext context,
    String tensor,
    bool isParam,
  ) {
    final p = context.pal;
    if (isParam) {
      return [T('Stored in the model', size: 10.5, color: p.muted)];
    }
    final producer = controller.producerOf(tensor);
    if (producer == null) {
      return [T('Defined outside this graph', size: 10.5, color: p.muted)];
    }
    return [_link('from ', producer)];
  }

  List<Widget> _consumerLinks(BuildContext context, String tensor) {
    final p = context.pal;
    final consumers = controller.consumersOf(tensor);
    if (consumers.isEmpty) {
      return [T('Not read by any node', size: 10.5, color: p.muted)];
    }
    return [
      for (final id in consumers.take(5)) _link('to ', id),
      if (consumers.length > 5)
        T('+${consumers.length - 5} more', size: 10.5, color: p.muted),
    ];
  }

  Widget _graphIo(BuildContext context, SceneNode node, Widget clearBtn) {
    final p = context.pal;
    final graph = controller.graph!;
    final isInput = node.kind == SceneNodeKind.input;
    final tensor = isInput
        ? graph.inputs[node.index]
        : graph.outputs[node.index];
    final color = isInput ? p.ok : p.accent;
    return InspectorPanel(
      targetBadge: isInput ? 'Input' : 'Output',
      targetColor: color,
      onClose: onClose,
      summary: InspectorTargetCard(
        icon: isInput ? Icons.login_rounded : Icons.logout_rounded,
        accent: color,
        title: tensor.name,
        subtitle: '${tensor.dtype} · ${tensor.shapeLabel}',
        action: clearBtn,
      ),
      sections: [
        InspectorSectionData(
          id: 'io',
          title: isInput ? 'INPUT' : 'OUTPUT',
          entries: [
            InspectorEntry(
              label: isInput ? 'Graph input' : 'Graph output',
              value: tensor.name,
            ),
            InspectorEntry(label: 'Metadata', value: describeTensor(tensor)),
            if (tensor.sourceDtype case final src?)
              InspectorEntry(label: 'Source dtype', value: src),
          ],
        ),
        InspectorSectionData(
          id: 'connections',
          title: 'CONNECTED TO',
          trailingContent: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: isInput
                ? _consumerLinks(context, tensor.name)
                : _producerLinks(context, tensor.name, false),
          ),
        ),
      ],
    );
  }

  /// Offered for stored tensors with a fixed shape, when they can be read.
  VoidCallback? _viewValues(BuildContext context, IrGraph graph, String name) {
    final source = controller.tensorSource;
    final tensor = graph.tensors[name];
    if (source == null ||
        tensor == null ||
        !graph.parameterNames.contains(name) ||
        tensor.shape == null ||
        tensor.shape!.any((d) => d is! int)) {
      return null;
    }
    return () => showTensorValuesDialog(context, source, tensor);
  }

  Widget _operator(BuildContext context, IrNode op, Widget clearBtn) {
    final p = context.pal;
    final ir = controller.ir!;
    final graph = controller.graph!;
    final schema = op.schema;
    final opset = ir.opsetOf(op.domain);
    final tint = defaultCategoryColors[op.category]!;

    final attributes = <Widget>[
      for (final a in op.attributes)
        AttributeRow(
          attribute: a,
          description: schema?.attributeDocs[a.name],
          required: schema?.requiredAttributes.contains(a.name) ?? false,
          onOpenSubgraph: controller.showGraph,
        ),
    ];

    final inputs = <Widget>[
      for (final (i, name) in op.inputs.indexed)
        if (name.isNotEmpty)
          TensorCard(
            name: name,
            info: graph.tensors[name],
            formalName: schema?.inputName(i),
            isParameter: graph.parameterNames.contains(name),
            onViewValues: _viewValues(context, graph, name),
            onNameTap: controller.producerOf(name) == null
                ? null
                : () => controller.select(
                    controller.producerOf(name),
                    reveal: true,
                  ),
            links: _producerLinks(
              context,
              name,
              graph.parameterNames.contains(name),
            ),
          )
        else if (schema?.inputName(i) case final formal?)
          TensorCard(
            name: '(not provided)',
            info: null,
            formalName: formal,
            note: 'Optional input left empty.',
          ),
    ];
    final outputs = <Widget>[
      for (final (i, name) in op.outputs.indexed)
        if (name.isNotEmpty)
          TensorCard(
            name: name,
            info: graph.tensors[name],
            formalName: schema?.outputName(i),
            links: _consumerLinks(context, name),
          ),
    ];

    return InspectorPanel(
      targetBadge: 'Operator',
      targetColor: supportColor(p, op.supportLevel),
      onClose: onClose,
      summary: InspectorTargetCard(
        icon: Icons.memory_rounded,
        accent: tint,
        title: op.operator,
        subtitle: opset == null ? op.domain : '${op.domain} · opset $opset',
        action: clearBtn,
      ),
      sections: [
        InspectorSectionData(
          id: 'node',
          title: 'NODE PROPERTIES',
          entries: [
            InspectorEntry(label: 'Type', value: op.operator),
            InspectorEntry(label: 'Domain', value: op.domain),
            InspectorEntry(
              label: 'Opset',
              value: opset == null
                  ? 'not imported by the model'
                  : '$opset${schema == null ? '' : ' (operator since ${schema.sinceVersion})'}',
            ),
            InspectorEntry(
              label: 'Source name',
              value: op.sourceId ?? 'unnamed in the file',
            ),
            InspectorEntry(label: 'Node id', value: op.id),
            InspectorEntry(
              label: 'Family',
              value: op.category.label,
              mono: false,
            ),
            if (op.supportLevel != 'full')
              InspectorEntry(
                label: 'Support',
                value: op.supportLevel == 'unknown'
                    ? 'unknown operator'
                    : op.supportLevel,
                valueColor: supportColor(p, op.supportLevel),
              ),
            if (op.docString.isNotEmpty)
              InspectorEntry(
                label: 'Description',
                value: op.docString,
                mono: false,
              ),
          ],
        ),
        if (schema != null)
          InspectorSectionData(
            id: 'doc',
            title: 'DOCUMENTATION',
            trailingContent: OperatorDocView(info: schema, opset: opset),
          ),
        InspectorSectionData(
          id: 'attributes',
          title: 'ATTRIBUTES',
          badgeCount: attributes.length,
          trailingContent: attributes.isEmpty
              ? const EmptyNote('None declared.')
              : Column(children: attributes),
        ),
        InspectorSectionData(
          id: 'inputs',
          title: 'INPUTS',
          badgeCount: inputs.length,
          trailingContent: inputs.isEmpty
              ? const EmptyNote('This node has no inputs.')
              : Column(children: inputs),
        ),
        InspectorSectionData(
          id: 'outputs',
          title: 'OUTPUTS',
          badgeCount: outputs.length,
          trailingContent: outputs.isEmpty
              ? const EmptyNote('This node has no outputs.')
              : Column(children: outputs),
        ),
      ],
    );
  }
}
