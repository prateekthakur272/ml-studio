import 'package:material_ui/material_ui.dart' show IconData, Icons;

/// The panels that work on one model's input. Each is an editor of its own, opened on its own, over the same
/// input kept for the model (so a picture chosen for one is there in the others).
enum ModelTool {
  /// Tests the model on an input and looks at what it answers.
  playground('play:', 'Playground', Icons.play_circle_outline_rounded),

  /// Times the same input again and again, on one or more providers.
  benchmark('bench:', 'Benchmark', Icons.speed_rounded),

  /// Runs the input on two models or providers and diffs every output.
  compare('diff:', 'Compare', Icons.compare_arrows_rounded);

  const ModelTool(this.prefix, this.label, this.icon);

  /// The start of the tab id; the rest is the model's artifact id.
  final String prefix;
  final String label;
  final IconData icon;

  String tab(String artifactId) => '$prefix$artifactId';

  /// Which panel a tab id is, and the model it is about.
  static (ModelTool, String)? of(String? tab) {
    if (tab == null) return null;
    for (final tool in values) {
      if (tab.startsWith(tool.prefix) && tab.length > tool.prefix.length) {
        return (tool, tab.substring(tool.prefix.length));
      }
    }
    return null;
  }
}
