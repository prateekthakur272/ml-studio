// Renders the panes the IDE script does not reach (the tensor browser, a notebook, its kernel dialog), for review
// against the component catalogue.
//
//   flutter test integration_test/panes_shots_test.dart -d macos --dart-define=SCREENSHOT_DIR=<dir>
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/components/rename_dialog.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/features/playground/chat_controller.dart';
import 'package:ml_studio_desktop/features/playground/chat_view.dart';
import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_files.dart';
import 'package:ml_studio_desktop/features/playground/playground_view.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_browser.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_browser_controller.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_file.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_view.dart';
import 'package:ml_studio_desktop/features/notebooks/notebooks_controller.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import '../test/fake_playground_backend.dart';
import '../test/notebook_fakes.dart';
import '../test/support.dart';
import '../test/tensor_fakes.dart';

const _dir = String.fromEnvironment('SCREENSHOT_DIR');
const _dark = bool.fromEnvironment('DARK');

/// A language model that answers in two pieces.
class _Chat implements ChatBackend {
  @override
  Future<ModelSignature> describe(String path) async =>
      ModelSignature.fromJson({
        'model': {'name': 'tiny', 'path': path, 'size_bytes': 1},
        'suggested_mode': 'chat',
        'capabilities': {'chat': true},
        'llm': {
          'architecture': 'llama',
          'context_length': 2048,
          'has_chat_template': true,
        },
      });

  @override
  Stream<GenerationEvent> generate(String path, Map<String, Object?> request) =>
      Stream.fromIterable(const [
        GenerationEvent(text: 'A neural network learns by '),
        GenerationEvent(text: 'adjusting its weights to shrink its mistakes.'),
        GenerationEvent(
          stats: GenerationStats(
            tokens: 14,
            finishReason: 'stop',
            tokensPerSecond: 42,
          ),
        ),
      ]);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('tensor browser and notebook', (tester) async {
    expect(_dir, isNotEmpty, reason: 'pass --dart-define=SCREENSHOT_DIR=…');
    Directory(_dir).createSync(recursive: true);
    final boundary = GlobalKey();
    final shown = ValueNotifier<Widget?>(null);
    final services = FakeServices();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: PalScope(
          pal: MlStudioTheme.palFor(_dark),
          child: AppServicesScope(
            services: services.services,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: MlStudioTheme.makeTheme(_dark),
              home: Scaffold(
                body: ValueListenableBuilder<Widget?>(
                  valueListenable: shown,
                  builder: (context, w, _) => w ?? const SizedBox(),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> wait([int ms = 600]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
      }
    }

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 400));
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    // The tensor browser, on a weights file.
    final browser = TensorBrowserController(
      weightsIr(llm(layers: 3), format: 'pytorch'),
      FakeTensorSource(),
    );
    shown.value = TensorBrowser(
      controller: browser,
      playgroundReason: 'PyTorch checkpoint files cannot be run here yet',
    );
    await wait(1200);
    await shot('t1-tensor-browser');
    browser.dispose();

    // A notebook.
    final root = Directory.systemTemp.createTempSync('mls-panes');
    addTearDown(() => root.deleteSync(recursive: true));
    final python = p.join(root.path, 'python');
    File(python).writeAsStringSync('');
    final project = Project(
      id: 'p',
      name: 'Vision',
      rootPath: root.path,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      schemaVersion: 1,
    );
    final notebooks = NotebooksController(
      FakeNotebookBackend(),
      LogStore(),
      store: MemoryNotebookSettings()..saved[root.path] = {'python': python},
      autosaveDelay: const Duration(milliseconds: 30),
    );
    final path = p.join(root.path, 'study.ipynb');
    File(path).writeAsStringSync(
      NotebookFile(
        cells: [
          NbCell(
            type: 'markdown',
            source: '# Pets study\n\nLoad the dataset and look at the **class balance**.\n\n- cats\n- dogs',
          ),
          NbCell(
            type: 'code',
            source:
                'import pandas as pd\ndf = pd.read_csv("pets.csv")\ndf.head()',
            executionCount: 3,
            outputs: [
              {'output_type': 'stream', 'name': 'stdout', 'text': '5 rows\n'},
              {
                'output_type': 'execute_result',
                'execution_count': 3,
                'metadata': <String, Object?>{},
                'data': {'text/plain': 'DataFrame(5 rows x 4 columns)'},
              },
            ],
          ),
          NbCell(
            type: 'code',
            source: 'raise ValueError("bad")',
            outputs: [
              {
                'output_type': 'error',
                'ename': 'ValueError',
                'evalue': 'bad',
                'traceback': ['\u001b[31mValueError\u001b[0m: bad'],
              },
            ],
          ),
          NbCell(type: 'code', source: ''),
        ],
      ).toJsonText(),
    );
    final notebook = notebooks.open(project, path);
    await tester.runAsync(notebook.load);
    shown.value = NotebookView(controller: notebook);
    await wait(800);
    await shot('t2-notebook');
    await tester.tap(find.byKey(const ValueKey('nb-kernel')));
    await wait(800);
    await shot('t3-kernel-dialog');
    await tester.tap(find.text('Done'));
    await wait(500);
    notebooks.dispose();

    // The Playground on a camera.
    final backend = FakePlaygroundBackend(signature: sampleSignature());
    final playground = PlaygroundController(
      backend: backend,
      modelPath: '/models/resnet.onnx',
      modelName: 'resnet.onnx',
      readBytes: (path, max) async => kTinyPng,
      readLabels: (path) async => ['x', 'y'],
    );
    shown.value = PlaygroundView(
      controller: playground,
      pickers: PlaygroundPickers(
        pickImage: () async => null,
        pickLabels: () async => null,
        pickTokenizer: () async => null,
      ),
      onOpenSettings: () {},
    );
    await wait(800);
    await tester.tap(find.byKey(const ValueKey('kind-camera')));
    await wait(1000);
    await shot('t4-camera');
    playground.dispose();

    // The chat with a language model.
    final chat = ChatController(
      backend: _Chat(),
      modelPath: '/m/tiny.gguf',
      modelName: 'tiny.gguf',
    );
    shown.value = ChatView(controller: chat);
    await wait(600);
    await shot('t5-chat-empty');
    await chat.send('Explain how a neural network learns, in two sentences.');
    await wait(800);
    await shot('t6-chat');
    chat.dispose();

    // The rename dialog.
    shown.value = const Center(child: Text('behind the dialog'));
    await wait(300);
    unawaited(
      showRenameDialog(
        tester.element(find.byType(Scaffold)),
        title: 'Rename model',
        current: 'resnet50',
        suffix: '.onnx',
        note: 'Only the name changes; the file stays in the project.',
        onSubmit: (name) async => null,
      ),
    );
    await wait(600);
    await shot('t7-rename-dialog');
  });
}
