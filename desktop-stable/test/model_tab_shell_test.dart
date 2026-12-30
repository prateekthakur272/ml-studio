import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/projects/project_pane.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/commands/app_command.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/features/models/model_view.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_browser.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'model_fixture.dart';
import 'support.dart';
import 'tensor_fakes.dart';

void main() {
  late FakeServices fake;
  late FakeModelBackend backend;

  Future<void> open(
    WidgetTester tester,
    String name,
    String format,
    String kind,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = quietLog();
    final worker = WorkerManager(null);
    final repository = MemoryProjects();
    await repository.create(name: 'Demo', rootPath: '/work/demo');
    final projects = ProjectsController(repository, log);
    await projects.load();
    await projects.open('p0');
    final now = DateTime.utc(2026);
    final artifacts = MemoryArtifacts()
      ..items.add((
        Artifact(
          id: 'a1',
          projectId: 'p0',
          displayName: name,
          uri: 'file:///work/demo/$name',
          format: format,
          artifactKind: kind,
          sizeBytes: 2048,
          createdAt: now,
          availabilityStatus: 'available',
        ),
        ModelRecord(
          id: 'm1',
          projectId: 'p0',
          artifactId: 'a1',
          name: 'm',
          supportLevel: 'full',
          createdAt: now,
          nodeCount: 0,
        ),
      ));
    fake = FakeServices();
    await tester.pumpWidget(
      MlStudioApp(
        projects: projects,
        tasks: TasksController(MemoryTasks(), worker, log),
        log: log,
        pickDirectory: () async => '/work',
        models: ModelsController(artifacts, worker, log, backend: backend),
        pickModelFile: () async => null,
        windowController: const DesktopWindowController(nativeChrome: false),
        services: fake.services,
      ),
    );
    await tester.pumpAndSettle();
    // The side pane's row, which stays where it is however tall the Overview is.
    await tester.tap(
      // A model is named in the pane without its file extension.
      find.descendant(
        of: find.byType(ProjectPane),
        matching: find.text(name.substring(0, name.lastIndexOf('.'))),
      ),
    );
    // The graph is parsed on another isolate, which needs real time.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('a weights-only model opens the Tensor Browser', (tester) async {
    backend = FakeModelBackend(
      graph: weightsBytes(llm(layers: 2), format: 'gguf'),
    );
    await open(tester, 'llm.gguf', 'gguf', 'weights_only');
    expect(find.byType(TensorBrowser), findsOneWidget);
    expect(find.byType(ModelView), findsNothing);
    expect(find.byKey(const ValueKey('weights-banner')), findsOneWidget);
    // The inspector summarises instead of waiting for a node.
    expect(find.text('MODEL PROPERTIES'), findsOneWidget);
    expect(fake.services.commands.isEnabled(Cmd.playgroundOpen), isFalse);

    // Filters survive switching tabs.
    await tester.enterText(
      find.byKey(const ValueKey('tensor-search')),
      'q_proj',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tab-overview')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tab-model:a1')));
    await tester.pumpAndSettle();
    expect(find.text('2 of 21 tensors'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('tab-model:a1')),
        matching: find.byTooltip('Close tab'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TensorBrowser), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a graph model opens the graph viewer', (tester) async {
    backend = FakeModelBackend(graph: sampleBytes());
    await open(tester, 'net.onnx', 'onnx', 'complete');
    expect(find.byType(ModelView), findsOneWidget);
    expect(find.byType(TensorBrowser), findsNothing);
    expect(fake.services.commands.isEnabled(Cmd.playgroundOpen), isTrue);
  });

  testWidgets('a worker without inference disables the playground', (
    tester,
  ) async {
    backend = FakeModelBackend(graph: sampleBytes())..supportedOperations = [];
    await open(tester, 'net.onnx', 'onnx', 'complete');
    expect(fake.services.commands.isEnabled(Cmd.playgroundOpen), isFalse);
    expect(fake.services.commands.isEnabled(Cmd.benchmarkOpen), isFalse);
    expect(fake.services.commands.isEnabled(Cmd.compareOpen), isFalse);
    // The Playground, Benchmark and Compare buttons each say why.
    expect(
      find.byTooltip(
        'The running worker cannot run models. Check the runtime in Settings.',
      ),
      findsNWidgets(3),
    );
  });
}
