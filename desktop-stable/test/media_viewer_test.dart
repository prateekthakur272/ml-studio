import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/components/buttons.dart';
import 'package:ml_studio_desktop/features/media/image_analysis.dart';
import 'package:ml_studio_desktop/features/media/media_models.dart';
import 'package:ml_studio_desktop/features/media/media_viewer.dart';
import 'package:ml_studio_desktop/features/media/media_viewer_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_widgets.dart'
    show CheckRow;
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

/// A real PNG of [w] by [h]: the left half [left], the right half [right].
Future<Uint8List> png(int w, int h, Color left, Color right) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w / 2, h.toDouble()),
    Paint()..color = left,
  );
  canvas.drawRect(
    Rect.fromLTWH(w / 2, 0, w / 2, h.toDouble()),
    Paint()..color = right,
  );
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

DetectionBox box(int index, String label) => DetectionBox(
  index: index,
  label: label,
  score: 1,
  left: 0.1,
  top: 0.1,
  right: 0.6,
  bottom: 0.6,
);

void main() {
  late List<Uint8List> pictures;

  Future<MediaPicture> makePicture(
    WidgetTester tester, {
    int which = 0,
    bool boxes = false,
    bool annotated = true,
  }) async {
    pictures = (await tester.runAsync(
      () async => [
        await png(8, 4, const Color(0xFFFF0000), const Color(0xFF0000FF)),
        await png(8, 4, const Color(0xFF00FF00), const Color(0xFFFFFF00)),
        await png(8, 4, const Color(0xFF000000), const Color(0xFFFFFFFF)),
      ],
    ))!;
    return MediaPicture(
      key: 'test-$which',
      title: 'picture-$which.png',
      subtitle: 'train',
      annotated: annotated,
      load: () async => MediaImage(
        bytes: pictures[which],
        label: 'class $which',
        boxes: boxes ? [box(which, 'thing $which')] : const [],
        info: {'Folder': 'pets'},
      ),
    );
  }

  /// Lets the decoding and the counting, which run on real time, finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
  }

  Future<MediaViewerController> open(
    WidgetTester tester, {
    bool boxes = false,
    bool annotated = true,
    List<OpenPicture> Function()? others,
    MediaPicture? picture,
  }) async {
    tester.view.physicalSize = const Size(1300, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = MediaViewerController(
      picture ?? await makePicture(tester, boxes: boxes, annotated: annotated),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        MediaViewer(controller: controller, others: others),
      ),
    );
    await settle(tester);
    return controller;
  }

  testWidgets(
    'shows the first picture, what it is and how its pixels are spread',
    (tester) async {
      final c = await open(tester);
      expect(c.picture, isNotNull);
      expect(c.problem, isNull);
      expect(find.text('picture-0.png'), findsWidgets);
      expect(find.text('1 of 1'), findsNothing);
      expect(find.text('8 × 4 px'), findsOneWidget);
      expect(find.text('class 0'), findsOneWidget);
      expect(
        find.text('pets'),
        findsOneWidget,
        reason: 'what the opener told about it',
      );
      // Half red, half blue: the counts are exact.
      final a = c.analysis!;
      expect(a.pixels, 32);
      expect(a.red[255], 16);
      expect(a.blue[255], 16);
      expect(find.byKey(const ValueKey('media-histogram')), findsOneWidget);
    },
  );

  testWidgets('it is one picture: no strip, no stepping', (tester) async {
    final c = await open(tester);
    expect(find.byKey(const ValueKey('media-filmstrip')), findsNothing);
    expect(find.byKey(const ValueKey('media-next')), findsNothing);
    expect(find.byKey(const ValueKey('media-previous')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(tester);
    expect(c.source.title, 'picture-0.png');
    expect(find.text('picture-0.png'), findsWidgets);
  });

  testWidgets(
    'the zoom is shown, fits the window, and goes to one pixel to one pixel',
    (tester) async {
      final c = await open(tester);
      final fitted = c.scale;
      expect(
        fitted,
        greaterThan(1),
        reason: 'a small picture is enlarged to fit',
      );
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const ValueKey('media-zoom')),
                matching: find.byType(Text),
              ),
            )
            .data,
        '${(fitted * 100).round()}%',
      );
      await tester.tap(find.byKey(const ValueKey('media-actual')));
      await tester.pump();
      expect(c.scale, closeTo(1, 1e-9));
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const ValueKey('media-zoom')),
                matching: find.byType(Text),
              ),
            )
            .data,
        '100%',
      );
      c.zoomBy(2);
      expect(c.scale, closeTo(2, 1e-9));
      await tester.tap(find.byKey(const ValueKey('media-fit')));
      await tester.pump();
      expect(c.scale, closeTo(fitted, 1e-6));
    },
  );

  testWidgets('zooming keeps the point you zoom about where it is', (
    tester,
  ) async {
    final c = await open(tester);
    c.actualSize();
    const focus = Offset(300, 200);
    final before = c.transform.toScene(focus);
    c.zoomBy(4, focus);
    expect(c.scale, closeTo(4, 1e-9));
    final after = c.transform.toScene(focus);
    expect(after.dx, closeTo(before.dx, 1e-6));
    expect(after.dy, closeTo(before.dy, 1e-6));
  });

  testWidgets('the zoom is kept within its limits', (tester) async {
    final c = await open(tester);
    c.zoomBy(1e9);
    expect(c.scale, MediaViewerController.maxScale);
    c.zoomBy(1e-9);
    expect(c.scale, MediaViewerController.minScale);
  });

  testWidgets('turning and mirroring are kept', (tester) async {
    final c = await open(tester);
    expect(c.displaySize, const Size(8, 4));
    await tester.tap(find.byKey(const ValueKey('media-rotate')));
    await tester.pump();
    expect(c.quarterTurns, 1);
    expect(c.displaySize, const Size(4, 8), reason: 'the sides swap');
    await tester.tap(find.byKey(const ValueKey('media-mirror')));
    await tester.pump();
    expect(c.flip, isTrue);
  });

  testWidgets('there is no pixel readout', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('pixel-hint')), findsNothing);
    expect(find.text('PIXEL'), findsNothing);
  });

  testWidgets(
    'a channel shows as grey, and adjusting then resetting puts it back',
    (tester) async {
      final c = await open(tester);
      expect(c.adjusted, isFalse);
      expect(find.byType(ColorFiltered), findsNothing);
      await tester.tap(find.byKey(const ValueKey('media-channel-red')));
      await tester.pump();
      expect(c.channel, ViewChannel.red);
      expect(find.byType(ColorFiltered), findsOneWidget);
      c.setBrightness(0.2);
      c.setContrast(1.5);
      c.setInvert(true);
      await tester.pump();
      expect(c.adjusted, isTrue);
      await tester.ensureVisible(find.byKey(const ValueKey('media-reset')));
      await tester.tap(find.byKey(const ValueKey('media-reset')));
      await tester.pump();
      expect(
        (c.channel, c.brightness, c.contrast, c.invert),
        (ViewChannel.rgb, 0, 1, false),
      );
      expect(find.byType(ColorFiltered), findsNothing);
    },
  );

  testWidgets('boxes are drawn when there are some, and can be hidden', (
    tester,
  ) async {
    final c = await open(tester, boxes: true);
    expect(find.text('1 box'), findsOneWidget);
    expect(find.text('thing 0'), findsOneWidget);
    expect(c.showBoxes, isTrue);
    await tester.tap(find.byKey(const ValueKey('media-annotated')));
    await tester.pump();
    expect(c.showBoxes, isFalse);
    await tester.tap(find.text('Hide names'));
    await tester.pump();
    expect(c.showLabels, isFalse);
  });

  testWidgets('with no boxes the Annotated checkbox does nothing', (
    tester,
  ) async {
    final c = await open(tester);
    expect(find.text('1 box'), findsNothing);
    final box = find.byKey(const ValueKey('media-annotated'));
    expect(box, findsOneWidget);
    final before = c.showBoxes;
    await tester.tap(box);
    await tester.pump();
    expect(
      c.showBoxes,
      before,
      reason: 'a picture with nothing on it has nothing to hide',
    );
  });

  testWidgets(
    'a picture can open with its annotations drawn or plain, and be switched',
    (tester) async {
      final c = await open(tester, boxes: true, annotated: false);
      expect(c.showBoxes, isFalse);
      CheckRow row() => tester.widget<CheckRow>(
        find.byKey(const ValueKey('media-annotated')),
      );
      expect(row().value, isFalse);
      await tester.tap(find.byKey(const ValueKey('media-annotated')));
      await tester.pump();
      expect(c.showBoxes, isTrue);
      expect(row().value, isTrue);
    },
  );

  testWidgets('inverting is a checkbox, not a switch', (tester) async {
    final c = await open(tester);
    expect(find.byType(Switch), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('media-invert')));
    await tester.tap(find.byKey(const ValueKey('media-invert')));
    await tester.pump();
    expect(c.invert, isTrue);
  });

  testWidgets('compare needs another open picture, and says so', (
    tester,
  ) async {
    await open(tester);
    final button = tester.widget<IconBtn>(
      find.byKey(const ValueKey('media-compare')),
    );
    expect(button.onClick, isNull);
    expect(
      button.tooltip,
      'Open another picture in its own tab to compare with it',
    );
  });

  testWidgets(
    'compare puts the picture of another viewer beside this one, split where you say',
    (tester) async {
      final second = await makePicture(tester, which: 1);
      final other = (await tester.runAsync(second.load))!;
      final c = await open(
        tester,
        others: () => [(title: second.title, media: other)],
      );
      await tester.tap(find.byKey(const ValueKey('media-compare')));
      await tester.pumpAndSettle();
      expect(find.text('Compare with'), findsOneWidget);
      await tester.tap(find.text('picture-1.png'));
      await settle(tester);
      expect(c.compare, isTrue);
      expect(c.other, isNotNull);
      expect(find.byKey(const ValueKey('media-split')), findsOneWidget);
      expect(find.text('B  picture-1.png'), findsOneWidget);
      expect(find.textContaining('A  picture-0.png'), findsOneWidget);
      c.setSplit(0.25);
      expect(c.split, 0.25);
      c.setSplit(7);
      expect(c.split, 1.0, reason: 'kept on the picture');
      await tester.tap(find.byKey(const ValueKey('media-compare')));
      await tester.pump();
      expect(c.compare, isFalse);
      expect(c.other, isNull);
    },
  );

  testWidgets('a picture that cannot be read says so and the viewer goes on', (
    tester,
  ) async {
    final c = await open(
      tester,
      picture: MediaPicture(
        key: 'bad',
        title: 'broken.png',
        load: () async => MediaImage(bytes: Uint8List.fromList([1, 2, 3])),
      ),
    );
    expect(find.text('This picture could not be read.'), findsOneWidget);
    expect(c.picture, isNull);
    expect(tester.takeException(), isNull);
    c.zoomBy(2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the details can be hidden to give the picture the room', (
    tester,
  ) async {
    final c = await open(tester);
    expect(find.byKey(const ValueKey('media-side')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.pump();
    expect(c.showInfo, isFalse);
    expect(find.byKey(const ValueKey('media-side')), findsNothing);
  });
}
