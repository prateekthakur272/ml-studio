import 'package:material_ui/material_ui.dart';

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'agents_controller.dart';

const _toolWords = {
  'files_write': 'write a file in the project',
  'files_create': 'create a file or folder',
  'files_rename': 'move or rename a file',
  'files_delete': 'delete a file or folder',
  'run_start': 'start a training or evaluation',
  'run_cancel': 'stop a run',
  'run_resume': 'continue a stopped training',
  'workflow_start': 'start a workflow',
  'playground_run': 'run a model on a picture',
  'notebook_start': 'start a notebook’s kernel',
  'notebook_execute': 'run code in a notebook',
  'dataset_mount': 'add a dataset to the project',
  'registry_register': 'add a model to the registry',
  'registry_set_stage': 'change a model’s stage',
};

/// The question an agent's call raises: what it wants, in what project, and the choices. Answers through [onAnswer].
class AgentApprovalDialog extends StatelessWidget {
  const AgentApprovalDialog({
    super.key,
    required this.request,
    required this.onAnswer,
  });

  final AgentRequest request;
  final void Function(AgentDecision decision) onAnswer;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final project = request.project;
    return ModalScaffold(
      title: 'An agent asks to act',
      width: 560,
      onClose: () => onAnswer(AgentDecision.deny),
      actions: [
        Btn(
          key: const ValueKey('agent-deny'),
          label: 'Deny',
          danger: true,
          onClick: () => onAnswer(AgentDecision.deny),
        ),
        if (project != null) ...[
          Btn(
            key: const ValueKey('agent-always'),
            label: 'Always for this project',
            outlined: true,
            onClick: () => onAnswer(AgentDecision.always),
          ),
          Btn(
            key: const ValueKey('agent-session'),
            label: 'Until I quit',
            outlined: true,
            onClick: () => onAnswer(AgentDecision.session),
          ),
        ],
        Btn(
          key: const ValueKey('agent-once'),
          label: 'Allow once',
          primary: true,
          onClick: () => onAnswer(AgentDecision.once),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          T(
            '${request.client} wants to ${_toolWords[request.tool] ?? request.tool}.',
            size: 13.5,
            weight: FontWeight.w600,
            maxLines: 3,
          ),
          if (project != null) ...[
            const SizedBox(height: 6),
            T('Project: $project', size: 12, color: p.muted, maxLines: 2),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.highest,
              borderRadius: BorderRadius.circular(kRadiusControl),
            ),
            child: SelectableText(
              request.summary,
              style: TextStyle(
                fontFamily: kMonoFontFamily,
                fontSize: 11.5,
                color: p.text,
              ),
            ),
          ),
          const SizedBox(height: 10),
          T(
            'Check what it asks for: an agent can be misled by text in the '
            'files it reads. Nothing happens until you answer; no answer in '
            'two minutes counts as no.',
            size: 11.5,
            color: p.muted,
            maxLines: 4,
          ),
        ],
      ),
    );
  }
}
