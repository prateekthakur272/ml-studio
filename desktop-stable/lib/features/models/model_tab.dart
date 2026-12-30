import 'package:material_ui/material_ui.dart';

import 'model_view.dart';
import 'models_controller.dart';
import 'tensors/tensor_browser.dart';

/// The content of an open model tab: the graph viewer, or the Tensor Browser
/// when the file has tensors but no operators.
class ModelTab extends StatelessWidget {
  const ModelTab({
    super.key,
    required this.models,
    required this.artifactId,
    required this.onOpenPlayground,
    this.onOpenBenchmark,
    this.onOpenCompare,
    this.onEvaluate,
    this.onMakeRunnable,
  });

  final ModelsController models;
  final String artifactId;
  final VoidCallback onOpenPlayground;
  final VoidCallback? onOpenBenchmark;
  final VoidCallback? onOpenCompare;

  /// Starts an evaluation of this model; the button is hidden when null.
  final VoidCallback? onEvaluate;

  /// Makes a runnable model from these weights (a weights-only file); the button is hidden when null.
  final VoidCallback? onMakeRunnable;

  @override
  Widget build(BuildContext context) {
    final viewer = models.viewer(artifactId)!;
    return ListenableBuilder(
      listenable: viewer,
      builder: (context, _) {
        final entry = models.entry(artifactId);
        final blocked = entry == null
            ? null
            : models.playgroundBlocked(entry.$1);
        if (viewer.isWeightsOnly && !viewer.loading && viewer.error == null) {
          return TensorBrowser(
            controller: models.browser(artifactId)!,
            playgroundReason: blocked,
            onOpenPlayground: onOpenPlayground,
            onMakeRunnable: onMakeRunnable,
          );
        }
        return ModelView(
          controller: viewer,
          onOpenPlayground: onOpenPlayground,
          onOpenBenchmark: onOpenBenchmark,
          onOpenCompare: onOpenCompare,
          playgroundReason: blocked,
          onEvaluate: onEvaluate,
        );
      },
    );
  }
}
