import 'package:material_ui/material_ui.dart';

import '../../components/text.dart';
import '../../theme/theme.dart';

/// What is open, as far as help is concerned.
enum HelpKind {
  overview,
  projectEditor,
  environment,
  model,
  weights,
  playground,
  mediaViewer,
  benchmark,
  modelComparison,
  dataset,
  notebook,
  workflow,
  preset,
  training,
  evaluation,
  comparison,
  settings,
}

class HelpTopic {
  const HelpTopic(this.title, this.summary, this.tips);

  final String title;
  final String summary;
  final List<String> tips;
}

/// What each kind of editor is for and what can be done in it, in a few plain lines.
HelpTopic helpFor(HelpKind kind) => switch (kind) {
  HelpKind.overview => const HelpTopic(
    'Overview',
    'The project at a glance: what it holds, and the next steps for a new one.',
    [
      'Import a model or add a dataset to get started.',
      'Project settings opens the project’s editor: Python, data, sandbox and artifacts.',
      'The tree on the left is the project’s folders; each tile opens its own editor.',
    ],
  ),
  HelpKind.projectEditor => const HelpTopic(
    'Project editor',
    'Everything the project remembers about itself, as forms. The project file is changed here and never needs opening.',
    [
      'General: description, import defaults and what the viewers do.',
      'Python: the version the environment is made with.',
      'Data: datasets and folders the project reads from where they are.',
      'Sandbox: what the project’s own code may read, write and reach.',
      'Artifacts: the models and weights the project keeps.',
    ],
  ),
  HelpKind.environment => const HelpTopic(
    'Environment',
    'The project’s own Python and its packages. It is made when something first needs it.',
    [
      'Add a package by name; it is installed into this project only.',
      'Packages a run needs (torch for training) are installed for you.',
      'Restart notebook kernels after changing packages so they see the new ones.',
    ],
  ),
  HelpKind.model => const HelpTopic(
    'Model',
    'A model’s graph, its nodes, tensors and warnings, read from the file.',
    [
      'Click a node to see its inputs, outputs and attributes in Details.',
      'Open in Playground to run the model on an image, a camera or text.',
      'Evaluate on a dataset to score it.',
    ],
  ),
  HelpKind.weights => const HelpTopic(
    'Weights',
    'A file of tensors with no graph. It cannot run until it is made into a model.',
    [
      'Make it runnable to build a model from the weights.',
      'The tensor browser shows each tensor’s shape, type and statistics.',
    ],
  ),
  HelpKind.playground => const HelpTopic(
    'Playground',
    'Tests a model on input of your choice and shows what it answers, in the project’s sandbox.',
    [
      'Choose an image, a camera or text, depending on the model.',
      'Results are not saved; evaluating on a dataset is.',
      'Benchmark and Compare are their own panels, on the same input.',
    ],
  ),
  HelpKind.mediaViewer => const HelpTopic(
    'Picture viewer',
    'Looks closely at a picture: zoom, one channel at a time, and a picture from another tab beside it.',
    [
      'Scroll to zoom, drag to move; 0 fits the window and 1 is one pixel to one pixel.',
      'Each picture opens in its own tab. Open two, then Compare to put one beside the other under a slider.',
      'Brightness, contrast and channels only change how it is shown here, never the file.',
    ],
  ),
  HelpKind.benchmark => const HelpTopic(
    'Benchmark',
    'Times the model on one input again and again: warm-up runs, then timed runs.',
    [
      'The first run is the cold start and is not counted.',
      'Tick more than one execution provider to compare them.',
      'Copy the numbers as CSV.',
    ],
  ),
  HelpKind.modelComparison => const HelpTopic(
    'Compare',
    'Runs one input on two models, or one model on two providers, and diffs every output.',
    [
      'An element matches when |A − B| ≤ absolute + relative · |B|.',
      'Use it to check a quantised or converted model against the original.',
    ],
  ),
  HelpKind.dataset => const HelpTopic(
    'Dataset',
    'Data the project reads from where it is: classes, samples and statistics.',
    [
      'The dataset is never copied into the project.',
      'Set a train/validation split here; training and evaluation use it.',
    ],
  ),
  HelpKind.notebook => const HelpTopic(
    'Notebook',
    'Cells of code that run in the project’s Python, in its sandbox.',
    [
      'A notebook must be trusted before its code runs.',
      'Datasets and folders mounted in the project are available by name.',
      'The Environment tab adds packages the notebook needs.',
    ],
  ),
  HelpKind.workflow => const HelpTopic(
    'Workflow',
    'Trainings and evaluations chained together, run as one.',
    [
      'A step can wait for others; an evaluation can score the model a training step makes.',
      'Save before running: a run uses what is saved.',
      'Each run is listed with how every step went.',
    ],
  ),
  HelpKind.preset => const HelpTopic(
    'Preset',
    'Saved settings for a kind of run, kept in the project so a run or a workflow step starts from them.',
    [
      'It holds only settings: what it reads still has to be a dataset or model of the project.',
      'Renaming saves it under the new name.',
    ],
  ),
  HelpKind.training => const HelpTopic(
    'Training run',
    'A model being trained, or one that was: its epochs, curves and result.',
    [
      'The finished model is added to the project’s models.',
      'A run that was cancelled keeps its checkpoint and can be resumed.',
    ],
  ),
  HelpKind.evaluation => const HelpTopic(
    'Evaluation',
    'How a model scored on a dataset, with the cases it got wrong.',
    [
      'Tick runs in the Runs list to compare them.',
      'The numbers are saved with the run and do not change.',
    ],
  ),
  HelpKind.comparison => const HelpTopic(
    'Comparison',
    'Evaluation runs side by side.',
    [
      'Runs on different datasets are shown, but only like with like compares fairly.',
    ],
  ),
  HelpKind.settings => const HelpTopic(
    'Settings',
    'The app’s own settings and the state of the Python runtime.',
    ['Project settings are in the project editor, not here.'],
  ),
};

/// The Help inspector: a topic, in the right pane.
class HelpInspector extends StatelessWidget {
  const HelpInspector({super.key, required this.topic});

  final HelpTopic topic;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListView(
      key: const ValueKey('help-inspector'),
      padding: const EdgeInsets.all(14),
      children: [
        T(topic.title, size: 14, weight: FontWeight.w700),
        const SizedBox(height: 6),
        T(topic.summary, size: 12, color: p.muted, maxLines: 6),
        const SizedBox(height: 12),
        for (final tip in topic.tips)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(child: T(tip, size: 12, maxLines: 6)),
              ],
            ),
          ),
      ],
    );
  }
}
