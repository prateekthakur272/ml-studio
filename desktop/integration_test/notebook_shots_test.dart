// Renders a notebook tab with every kind of cell and output, to look at.
//
//   flutter test integration_test/notebook_shots_test.dart -d macos \
//     --dart-define=SCREENSHOT_DIR=/some/folder [--dart-define=DARK=true]
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/features/notebooks/kernel_dialog.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_file.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_view.dart';
import 'package:ml_studio_desktop/features/notebooks/notebooks_controller.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart' show KernelState;
import 'package:path/path.dart' as p;

import '../test/notebook_fakes.dart';
import '../test/support.dart';

const _dir = String.fromEnvironment('SCREENSHOT_DIR');
const _dark = bool.fromEnvironment('DARK');

/// A small gradient picture, as a notebook would save a plot.
String _picture() {
  const w = 220, h = 90;
  final raw = BytesBuilder();
  for (var y = 0; y < h; y++) {
    raw.addByte(0);
    for (var x = 0; x < w; x++) {
      final line = (y - (h - 10 - 60 * (x / w) * (x / w))).abs() < 2.5;
      raw.add(
        line
            ? [31, 119, 180]
            : [245 - (y ~/ 6), 246 - (y ~/ 6), 250 - (x ~/ 12)],
      );
    }
  }
  final data = ZLibCodec().encode(raw.toBytes());
  final out = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> body) {
    final length = ByteData(4)..setUint32(0, body.length);
    out.add(length.buffer.asUint8List());
    final typed = [...type.codeUnits, ...body];
    out.add(typed);
    out.add((ByteData(4)..setUint32(0, _crc(typed))).buffer.asUint8List());
  }

  chunk(
    'IHDR',
    (ByteData(13)
          ..setUint32(0, w)
          ..setUint32(4, h)
          ..setUint8(8, 8)
          ..setUint8(9, 2))
        .buffer
        .asUint8List(),
  );
  chunk('IDAT', data);
  chunk('IEND', const []);
  return base64Encode(out.toBytes());
}

int _crc(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc ^= b;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the notebook tab', (tester) async {
    tester.view.physicalSize = const Size(1000, 1250);
    tester.view.devicePixelRatio = 1;
    final root = Directory.systemTemp.createTempSync('mls-nbshot');
    addTearDown(() => root.deleteSync(recursive: true));
    final project = Project(
      id: 'p',
      name: 'Vision',
      rootPath: root.path,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      schemaVersion: 1,
    );
    final python = p.join(root.path, 'python')
      ..let((f) => File(f).writeAsStringSync(''));
    final backend = FakeNotebookBackend()
      ..kernel = KernelState(
        state: 'idle',
        python: python,
        pythonVersion: '3.12.3',
      );
    final store = MemoryNotebookSettings()
      ..saved[root.path] = {'python': python};
    final notebooks = NotebooksController(
      backend,
      LogStore(),
      environmentFolder: p.join(root.path, 'env'),
      store: store,
    );
    addTearDown(notebooks.dispose);
    final path = p.join(root.path, 'notebooks', 'Evaluate-pets.ipynb');
    Directory(p.dirname(path)).createSync();
    File(path).writeAsStringSync(
      NotebookFile(
        cells: [
          NbCell(
            type: 'markdown',
            source:
                '# Pets classifier\n\nCheck the model **before** training more.\n\n'
                '- load the ONNX file from `MLSTUDIO_MODELS`\n'
                '- score the validation images\n',
          ),
          NbCell(
            type: 'code',
            executionCount: 1,
            source:
                'import os, onnxruntime as ort\n\n'
                '# the project folder is given to every notebook\n'
                'models = os.environ["MLSTUDIO_MODELS"]\n'
                'session = ort.InferenceSession(f"{models}/pets-resnet18.onnx")\n'
                'print("inputs:", [i.name for i in session.get_inputs()])',
            outputs: [
              {
                'output_type': 'stream',
                'name': 'stdout',
                'text': "inputs: ['images']\n",
              },
            ],
          ),
          NbCell(
            type: 'code',
            executionCount: 2,
            source: 'import matplotlib.pyplot as plt\nplt.plot(history)\nplt.show()',
            outputs: [
              {
                'output_type': 'display_data',
                'metadata': <String, Object?>{},
                'data': {'image/png': _picture(), 'text/plain': '<Figure>'},
              },
            ],
          ),
          NbCell(
            type: 'code',
            executionCount: 3,
            source: 'accuracy(session, "val")',
            outputs: [
              {
                'output_type': 'error',
                'ename': 'FileNotFoundError',
                'evalue': 'val',
                'traceback': [
                  '\u001b[31m---------------------------------------------------------------------------\u001b[39m',
                  '\u001b[31mFileNotFoundError\u001b[39m                         Traceback (most recent call last)',
                  '\u001b[36mCell\u001b[39m \u001b[32mIn[3]\u001b[39m, line 1',
                  '\u001b[31mFileNotFoundError\u001b[39m: No such file: val',
                ],
              },
            ],
          ),
          NbCell(type: 'code', source: 'session.get_outputs()[0].shape'),
        ],
      ).toJsonText(),
    );
    final controller = notebooks.open(project, path);
    await tester.runAsync(controller.load);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );

    final boundary = GlobalKey();
    final themes = ThemeController(_dark ? ThemeMode.dark : ThemeMode.light);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: AppServicesScope(
          services: FakeServices().services,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            themeMode: themes.mode,
            theme: MlStudioTheme.makeTheme(false),
            darkTheme: MlStudioTheme.makeTheme(true),
            builder: (context, child) => PalScope(
              pal: MlStudioTheme.palFor(
                Theme.of(context).brightness == Brightness.dark,
              ),
              child: child!,
            ),
            home: Scaffold(body: NotebookView(controller: controller)),
          ),
        ),
      ),
    );

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 600));
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    await tester.pump(const Duration(seconds: 1));
    await shot('1-notebook-untrusted');
    await controller.trust();
    controller.select(controller.file!.cells[1].id);
    await tester.pump();
    await shot('2-notebook-selected');

    store.saved[root.path] = {};
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: AppServicesScope(
          services: FakeServices().services,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            themeMode: themes.mode,
            theme: MlStudioTheme.makeTheme(false),
            darkTheme: MlStudioTheme.makeTheme(true),
            builder: (context, child) => PalScope(
              pal: MlStudioTheme.palFor(
                Theme.of(context).brightness == Brightness.dark,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: KernelDialog(
                notebooks: NotebooksController(
                  backend,
                  LogStore(),
                  environmentFolder: p.join(root.path, 'none'),
                  store: store,
                ),
                project: project,
              ),
            ),
          ),
        ),
      ),
    );
    await shot('3-python-dialog');
  });
}

extension on String {
  void let(void Function(String) use) => use(this);
}
