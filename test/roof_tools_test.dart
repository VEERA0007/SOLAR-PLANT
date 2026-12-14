import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/accounts.dart';
import 'package:solar_plant/core/roof.dart';
import 'package:solar_plant/core/roof_solar.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/main.dart' show Shell;
import 'package:solar_plant/ui/animated_solar_icons.dart';
import 'package:solar_plant/ui/engineering_layout_page.dart';
import 'package:solar_plant/ui/panel_specs_page.dart';
import 'package:solar_plant/ui/roof_ai_media_page.dart';
import 'package:solar_plant/ui/permissions.dart';
import 'package:solar_plant/ui/service_level.dart';
import 'package:solar_plant/ui/sun_scene.dart';
import 'package:solar_plant/ui/theme.dart';

const _roof = [Pt(0, 0), Pt(20, 0), Pt(20, 12), Pt(0, 12)];

SouthLayout _lay({
  double setbackMm = 500,
  double? interRowGapMm,
  double fabricationClearanceMm = 0,
  double walkwayWidthMm = 0,
  int walkwayEveryNRows = 0,
  double obstacleClearanceMm = 0,
  List<List<Pt>> obstacles = const [],
}) =>
    layoutSouthFacing(
      _roof,
      longMm: 2278,
      shortMm: 1134,
      latDeg: 17.385,
      setbackMm: setbackMm,
      interRowGapMm: interRowGapMm,
      fabricationClearanceMm: fabricationClearanceMm,
      walkwayWidthMm: walkwayWidthMm,
      walkwayEveryNRows: walkwayEveryNRows,
      obstacleClearanceMm: obstacleClearanceMm,
      roofObstaclePolys: obstacles,
    );

/// the corner and centre points the layout itself checks for each table
List<Pt> _samples(PlacedPanel c) => [
      Pt(c.x0, c.yLow),
      Pt(c.x1, c.yLow),
      Pt(c.x1, c.yHigh),
      Pt(c.x0, c.yHigh),
      Pt((c.x0 + c.x1) / 2, (c.yLow + c.yHigh) / 2),
    ];

Future<void> _open<T>(WidgetTester t, Widget page, void Function(T? r) got) async {
  C.apply(false);
  t.view.physicalSize = const Size(412, 2600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(false),
    home: Builder(
      builder: (ctx) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async => got(await Navigator.of(ctx).push<T>(MaterialPageRoute(builder: (_) => page))),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.text('open'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

String _text(WidgetTester t, String label) => t.widget<TextField>(find.widgetWithText(TextField, label)).controller!.text;

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  if (!dir.existsSync()) return;
  final byFamily = <String, List<File>>{};
  for (final f in dir.listSync().whereType<File>()) {
    final n = f.uri.pathSegments.last;
    if (!n.endsWith('.ttf') && !n.endsWith('.otf')) continue;
    byFamily.putIfAbsent(n.split('-').first, () => []).add(f);
  }
  for (final e in byFamily.entries) {
    final loader = FontLoader(e.key);
    for (final f in e.value) {
      loader.addFont(Future.value(ByteData.view(Uint8List.fromList(f.readAsBytesSync()).buffer)));
    }
    await loader.load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    LevelTab.disableSensor = true;
    skipPermissionPrompt = true;
    SunScene.animate = false;
    PackageInfo.setMockInitialValues(
        appName: 'Solar Planner', packageName: 'com.gensolar.solar_plant', version: '0.0.7', buildNumber: '1', buildSignature: '');
    await _loadFonts();
    await SunScenePainter.preload();
  });
  setUp(() => AnimatedSolarIcon.animate = false);

  group('roof layout clearances', () {
    test('without the new settings the layout is the same as before', () {
      final base = _lay();
      expect(base.panelCount, greaterThan(20));
      expect(_lay(fabricationClearanceMm: 0, walkwayEveryNRows: 0, obstacleClearanceMm: 0).panelCount, base.panelCount);
    });

    test('fabrication clearance adds to the roof setback', () {
      final l = _lay(fabricationClearanceMm: 600);
      expect(l.panelCount, lessThan(_lay().panelCount));
      for (final c in l.cells) {
        for (final q in _samples(c)) {
          expect(pointInPolygon(q, _roof), true);
          expect(distToPolygonEdge(q, _roof), greaterThanOrEqualTo(1.1 - 1e-6));
        }
      }
    });

    test('a manual row gap sets the row pitch and a service walkway costs rows', () {
      final manual = _lay(interRowGapMm: 1000);
      expect(manual.rowPitchM, closeTo(manual.structure.planDepthM + 1.0, 1e-9));
      final walk = _lay(interRowGapMm: 400, walkwayEveryNRows: 1, walkwayWidthMm: 2500);
      expect(walk.panelCount, lessThan(_lay(interRowGapMm: 400).panelCount));
    });

    test('panels keep the obstacle clearance away from an obstacle on the roof', () {
      final tank = circlePolygon(const Pt(10, 6), 2);
      final l = _lay(obstacleClearanceMm: 600, obstacles: [tank]);
      expect(l.panelCount, lessThan(_lay().panelCount));
      for (final c in l.cells) {
        for (final q in _samples(c)) {
          expect(pointInPolygon(q, tank), false);
          expect(distToPolygonEdge(q, tank), greaterThanOrEqualTo(.6 - 1e-6));
        }
      }
    });
  });

  group('engineering layout settings page', () {
    testWidgets('a preset fills the six values and Apply hands them back', (t) async {
      EngineeringLayoutConfig? got;
      await _open<EngineeringLayoutConfig>(t, const EngineeringLayoutSettingsPage(initial: EngineeringLayoutConfig()), (r) => got = r);
      expect(find.text('Engineering Layout Settings'), findsOneWidget);
      await t.tap(find.text('Commercial Flat'));
      await t.pump();
      await t.tap(find.text('Apply Engineering Layout'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(got, isNotNull);
      expect(got!.panelGapMm, 20);
      expect(got!.setbackMm, 800);
      expect(got!.interRowGapMm, 900);
      expect(got!.fabricationClearanceMm, 250);
      expect(got!.walkwayWidthMm, 800);
      expect(got!.walkwayEveryNRows, 3);
      expect(got!.obstacleClearanceMm, 600);
    });

    testWidgets('a residential preset keeps the row pitch automatic; a bad value stops Apply', (t) async {
      EngineeringLayoutConfig? got;
      var popped = false;
      await _open<EngineeringLayoutConfig>(t, const EngineeringLayoutSettingsPage(initial: EngineeringLayoutConfig()), (r) {
        got = r;
        popped = true;
      });
      await t.tap(find.text('Residential RCC'));
      await t.pump();
      await t.enterText(find.widgetWithText(TextField, '1. Module-to-Module Clamp Gap'), '');
      await t.pump();
      await t.tap(find.text('Apply Engineering Layout'));
      await t.pump();
      expect(popped, false);
      expect(find.text('Required'), findsWidgets);
      await t.enterText(find.widgetWithText(TextField, '1. Module-to-Module Clamp Gap'), '30');
      await t.pump();
      await t.tap(find.text('Apply Engineering Layout'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(got!.panelGapMm, 30);
      expect(got!.interRowGapMm, isNull);
      expect(got!.walkwayEveryNRows, 2);
    });
  });

  group('panel specs and capacity matrix', () {
    testWidgets('kW, panel count and roof area follow each other and the result is returned', (t) async {
      PanelMatrixResult? got;
      await _open<PanelMatrixResult>(t, const PanelSpecsPage(initialWp: 550), (r) => got = r);
      expect(find.text('Panel Specs & Capacity Matrix'), findsOneWidget);
      await t.tap(find.text('5 kW'));
      await t.pump();
      expect(_text(t, 'Number of Solar Panels'), '10'); // 5000 W / 550 W, rounded up
      expect(_text(t, 'Required Roof Area (m²)'), isNotEmpty);
      await t.enterText(find.widgetWithText(TextField, 'Number of Solar Panels'), '20');
      await t.pump();
      expect(_text(t, 'System Capacity (kWp)'), '11.00');
      await t.enterText(find.widgetWithText(TextField, 'System Capacity (kWp)'), '0');
      await t.pump();
      expect(find.textContaining('Must be greater than 0'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'System Capacity (kWp)'), '3');
      await t.pump();
      expect(_text(t, 'Number of Solar Panels'), '6');
      await t.tap(find.text('Use Selected Panel & Capacity'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(got, isNotNull);
      expect(got!.panelWp, 550);
      expect(got!.panelCount, 6);
      expect(got!.kw, 3);
      expect(got!.areaM2, greaterThan(0));
    });

    testWidgets('an area handed in from the roof starts the matrix', (t) async {
      await _open<PanelMatrixResult>(t, const PanelSpecsPage(initialWp: 580, initialAreaM2: 40), (_) {});
      expect(_text(t, 'Required Roof Area (m²)'), '40.0');
      expect(int.parse(_text(t, 'Number of Solar Panels')), greaterThan(0));
      expect(double.parse(_text(t, 'System Capacity (kWp)')), greaterThan(0));
    });
  });

  group('roof photo and site survey', () {
    testWidgets('the survey comes from the roof details and goes back to the roof map', (t) async {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await t.runAsync(() => s.load());
      RoofAiSurveyResult? got;
      await _open<RoofAiSurveyResult>(t, RoofAiMediaPage(state: s, roofAreaM2: 60), (r) => got = r);
      expect(find.text('Roof Photo & Site Survey'), findsOneWidget);
      await t.tap(find.text('Run Roof Shading & Structure Analysis'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Survey Recommendation'), findsOneWidget);
      expect(find.text('Water tank (North)'), findsOneWidget);
      await t.ensureVisible(find.text('Apply Obstacles & Leg Heights to Roof Map'));
      await t.tap(find.text('Apply Obstacles & Leg Heights to Roof Map'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(got, isNotNull);
      expect(got!.doubleStructureRecommended, true);
      expect(got!.recommendedSouthLegFt, 6.0);
      expect(got!.recommendedNorthLegFt, 8.0);
      expect(got!.obstacles.map((e) => e.label), ['Water tank']);
    });

    testWidgets('a parapet height out of range is refused', (t) async {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await t.runAsync(() => s.load());
      await _open<RoofAiSurveyResult>(t, RoofAiMediaPage(state: s), (_) {});
      await t.enterText(find.widgetWithText(TextField, 'Parapet Wall Height (m, optional)'), '9');
      await t.pump();
      await t.tap(find.text('Run Roof Shading & Structure Analysis'));
      await t.pump();
      expect(find.text('Survey Recommendation'), findsNothing);
    });
  });

  group('map toolbar icons', () {
    testWidgets('every roof-map icon draws in day and night, active and idle', (t) async {
      for (final dark in [false, true]) {
        for (final active in [false, true]) {
          await t.pumpWidget(MaterialApp(
            home: Scaffold(
              body: Wrap(children: [
                for (final k in const [
                  SolarIconKind.mapGps,
                  SolarIconKind.mapUndo,
                  SolarIconKind.mapClear,
                  SolarIconKind.mapPick,
                  SolarIconKind.mapTrace,
                  SolarIconKind.mapObstacle,
                  SolarIconKind.mapExport,
                ])
                  AnimatedSolarIcon(kind: k, dark: dark, active: active, size: 28),
              ]),
            ),
          ));
          await t.pump(const Duration(milliseconds: 300));
          expect(t.takeException(), isNull);
        }
      }
    });
  });

  group('estimator', () {
    testWidgets('the Matrix button next to the roof map opens the panel matrix', (t) async {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await t.runAsync(() => s.load());
      s.role = UserRole.employee;
      s.loginMobile = '9533334645';
      t.view.physicalSize = const Size(412, 3400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ListenableBuilder(
        listenable: s,
        builder: (context, _) => MaterialApp(theme: buildTheme(false), home: Shell(state: s)),
      ));
      await t.pump(const Duration(seconds: 1));
      s.setTab(1);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('panel-matrix-button')), findsOneWidget);
      await t.tap(find.byKey(const Key('panel-matrix-button')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Panel Specs & Capacity Matrix'), findsOneWidget);
    });
  });
}
