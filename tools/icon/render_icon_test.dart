// Draws the login-page emblem (AnimatedSolarIcon, brandEmblem) as pictures for the app icon.
// Run by .github/workflows/icon.yml:  flutter test tools/icon/render_icon_test.dart
// It is not part of the normal `flutter test` run (that only looks inside test/).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_plant/ui/animated_solar_icons.dart';

final _key = GlobalKey();

Future<void> _save(WidgetTester t, String name) async {
  final dir = Directory('icon_out')..createSync(recursive: true);
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1.0);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  AnimatedSolarIcon.animate = false; // the picture of the first moment of the animation

  Future<void> draw(WidgetTester t, Widget child, String name) async {
    t.view.physicalSize = const Size(1024, 1024);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(key: _key, child: SizedBox(width: 1024, height: 1024, child: child)),
    ));
    await t.pump(const Duration(milliseconds: 600)); // lets the badge finish growing to its login-page size
    await _save(t, name);
  }

  // 1. the badge as it looks on the login page, on a transparent square (web, Windows, macOS, old Android)
  testWidgets('badge', (t) async {
    await draw(t, const Center(child: AnimatedSolarIcon(kind: SolarIconKind.brandEmblem, dark: false, active: true, size: 800)), 'app_icon');
  });

  // 2. the same picture filling the whole square (iPhone and adaptive Android icons are cut to a shape by the phone)
  testWidgets('full square', (t) async {
    await draw(
      t,
      ClipRect(
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1D8CF8), Color(0xFF5CC4FF), Color(0xFFFDE68A)],
              stops: [0.0, 0.58, 1.0],
            ),
          ),
          child: const OverflowBox(
            maxWidth: 1200,
            maxHeight: 1200,
            child: AnimatedSolarIcon(kind: SolarIconKind.brandEmblem, dark: false, active: true, size: 1150),
          ),
        ),
      ),
      'app_icon_full',
    );
  });

  // 3. Android adaptive icon: the phone cuts a circle or rounded square out of the middle, so the badge is
  //    drawn smaller on the same sky colours and nothing important sits near the edge
  testWidgets('adaptive', (t) async {
    await draw(
      t,
      Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1D8CF8), Color(0xFF5CC4FF), Color(0xFFFDE68A)],
            stops: [0.0, 0.58, 1.0],
          ),
        ),
        child: const Center(child: AnimatedSolarIcon(kind: SolarIconKind.brandEmblem, dark: false, active: true, size: 800)),
      ),
      'app_icon_adaptive',
    );
  });
}
