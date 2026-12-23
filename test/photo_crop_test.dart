import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_plant/ui/photo_crop.dart';
import 'package:solar_plant/ui/theme.dart';

Future<Uint8List> _png(int w, int h) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = const Color(0xFF1E88E5));
  c.drawCircle(Offset(w / 2, h / 2), h / 4, Paint()..color = Colors.orange);
  final img = await rec.endRecording().toImage(w, h);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

int _u32(Uint8List b, int at) => (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3];

/// Real time for the picture decoder and the PNG encoder, then one frame.
Future<void> _wait(WidgetTester t, {int ms = 250}) async {
  await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await t.pump();
}

Future<({Future<Uint8List?> Function() result, bool Function() done})> _open(WidgetTester t, Uint8List bytes) async {
  Uint8List? out;
  var finished = false;
  t.view.physicalSize = const Size(412, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(false),
    home: Builder(
      builder: (c) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async {
              out = await showPhotoCrop(c, bytes);
              finished = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.text('open'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await _wait(t);
  await t.pump(const Duration(milliseconds: 100));
  return (result: () async => out, done: () => finished);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('crop screen: Use photo returns a square 512 x 512 PNG', (t) async {
    final bytes = (await t.runAsync(() => _png(800, 500)))!;
    final o = await _open(t, bytes);
    expect(find.text('Crop photo'), findsOneWidget);
    expect(find.text('Use photo'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.byKey(const ValueKey('crop-zoom')), findsOneWidget);
    // zoom in with the slider, the way a person would
    await t.drag(find.byKey(const ValueKey('crop-zoom')), const Offset(120, 0));
    await t.pump();
    await t.tap(find.text('Use photo'));
    for (var i = 0; i < 30 && !o.done(); i++) {
      await _wait(t, ms: 100);
    }
    expect(o.done(), true, reason: 'the crop screen closed');
    final png = (await o.result())!;
    expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    expect(_u32(png, 16), kProfilePhotoPx, reason: 'width');
    expect(_u32(png, 20), kProfilePhotoPx, reason: 'height');
    expect(t.takeException(), isNull);
  });

  testWidgets('crop screen: Cancel returns nothing', (t) async {
    final bytes = (await t.runAsync(() => _png(300, 600)))!;
    final o = await _open(t, bytes);
    await t.tap(find.text('Cancel'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(o.done(), true);
    expect(await o.result(), isNull);
  });

  testWidgets('crop screen: a file that is not a picture says so', (t) async {
    final o = await _open(t, Uint8List.fromList([1, 2, 3, 4, 5]));
    await _wait(t);
    expect(find.textContaining('could not be opened'), findsOneWidget);
    expect(o.done(), false);
  });
}
