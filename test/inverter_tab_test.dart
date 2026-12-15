import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/accounts.dart';
import 'package:solar_plant/core/backend_service.dart';
import 'package:solar_plant/core/fleet.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/ui/inverter_tab.dart';
import 'package:solar_plant/ui/theme.dart';

/// The Inverters tab: All Grid, Compare (table and chart) and Single views, search, status chips,
/// brand filter and sort, on five Solis and Polycab plants.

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

FleetPlant _plant(String id, String name, String brand, double kwp, String status, double liveKw, double todayKwh, {String logger = 'online', double life = 12000}) => FleetPlant(
      id: id,
      label: name,
      cfg: InverterConfig(brand: brand, stationId: id, username: 'ops@genesis.in'),
      snap: InverterSnapshot(
        brand: brand,
        authMode: 'website',
        plantName: name,
        plantStatus: status,
        loggerStatus: logger,
        currentKw: liveKw,
        todayKwh: todayKwh,
        totalKwh: life,
        ratedKw: kwp,
        gridVoltageV: 231,
        inverterTempC: 41,
        syncedAt: DateTime.now().millisecondsSinceEpoch,
        serial: 'SN$id',
        model: 'Model $id',
      ),
    );

Future<AppState> _state(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await t.runAsync(() => s.load());
  s.role = UserRole.employee;
  s.loginMobile = '9533334645';
  s.fleet
    ..add(_plant('1', 'Vasanth villa', 'soliscloud', 5, 'online', 2.1, 17.3))
    ..add(_plant('2', 'Genesis standby', 'soliscloud', 10, 'standby', 0, 4.0))
    ..add(_plant('3', 'Polycab one', 'polycab', 3, 'online', 1.2, 9.0, life: 3400))
    ..add(_plant('4', 'Polycab two', 'polycab', 8, 'offline', 0, 0, logger: 'offline'))
    ..add(_plant('5', 'Fault site', 'soliscloud', 6, 'fault', 0, 0));
  s.activePlantId = '1';
  t.view.physicalSize = const Size(412, 3000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  C.apply(false);
  return s;
}

Future<void> _show(WidgetTester t, AppState s) async {
  await t.pumpWidget(MaterialApp(theme: buildTheme(false), home: Scaffold(body: InverterTab(state: s))));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

/// Plant names in the order they appear down the page (grid cards).
List<String> _order(WidgetTester t) {
  const names = ['Vasanth villa', 'Genesis standby', 'Polycab one', 'Polycab two', 'Fault site'];
  final shown = <(String, double)>[];
  for (final n in names) {
    // the grid card title; the compare chart and the switcher are off in these checks
    final f = find.text(n);
    if (f.evaluate().isNotEmpty) shown.add((n, t.getTopLeft(f.first).dy));
  }
  shown.sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final e in shown) e.$1];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  testWidgets('five plants: header counts, view switcher, grid cards', (t) async {
    final s = await _state(t);
    await _show(t, s);
    expect(t.takeException(), isNull);
    expect(find.text('Inverters'), findsOneWidget);
    expect(find.text('5 plants · 2 online · 1 standby · 2 attention'), findsOneWidget);
    expect(find.text('All Grid'), findsOneWidget);
    expect(find.text('Compare'), findsNWidgets(6)); // the view switcher and one tick box on each of the 5 cards
    expect(find.text('Single'), findsOneWidget);
    expect(find.text('All (5)'), findsOneWidget);
    expect(find.text('Online (2)'), findsOneWidget);
    expect(find.text('Standby (1)'), findsOneWidget);
    expect(find.text('Offline/Fault (2)'), findsOneWidget);
    expect(find.text('Compare Chart'), findsOneWidget);
    // all five plants are cards, each with the inspect link
    for (final n in ['Vasanth villa', 'Genesis standby', 'Polycab one', 'Polycab two', 'Fault site']) {
      expect(find.text(n), findsOneWidget, reason: n);
    }
    expect(find.text('Inspect'), findsNWidgets(5));
    // default sort: live kW, highest first
    expect(_order(t).first, 'Vasanth villa');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('status chips filter the plants', (t) async {
    final s = await _state(t);
    await _show(t, s);
    await t.tap(find.text('Online (2)'));
    await t.pump();
    expect(find.text('Vasanth villa'), findsOneWidget);
    expect(find.text('Polycab one'), findsOneWidget);
    expect(find.text('Genesis standby'), findsNothing);
    expect(find.text('Fault site'), findsNothing);

    await t.tap(find.text('Offline/Fault (2)'));
    await t.pump();
    expect(find.text('Polycab two'), findsOneWidget);
    expect(find.text('Fault site'), findsOneWidget);
    expect(find.text('Vasanth villa'), findsNothing);

    await t.tap(find.text('Standby (1)'));
    await t.pump();
    expect(find.text('Genesis standby'), findsOneWidget);
    expect(find.text('Polycab one'), findsNothing);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('search by name, brand and serial, with a reset when nothing matches', (t) async {
    final s = await _state(t);
    await _show(t, s);
    final box = find.byType(TextField).first;
    await t.enterText(box, 'villa');
    await t.pump();
    expect(find.text('Vasanth villa'), findsOneWidget);
    expect(find.text('Polycab one'), findsNothing);

    await t.enterText(box, 'polycab');
    await t.pump();
    expect(find.text('Polycab one'), findsOneWidget);
    expect(find.text('Polycab two'), findsOneWidget);
    expect(find.text('Vasanth villa'), findsNothing);

    await t.enterText(box, 'SN5');
    await t.pump();
    expect(find.text('Fault site'), findsOneWidget);
    expect(find.text('Polycab one'), findsNothing);

    await t.enterText(box, 'nothing like this');
    await t.pump();
    expect(find.text('No plants match your filter'), findsOneWidget);
    await t.tap(find.text('Reset filters'));
    await t.pump();
    expect(find.text('Vasanth villa'), findsOneWidget);
    expect(find.text('Fault site'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('brand filter offers only SolisCloud and Polycab', (t) async {
    final s = await _state(t);
    await _show(t, s);
    await t.tap(find.text('All brands (2)'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('SolisCloud'), findsWidgets);
    expect(find.text('Polycab'), findsWidgets);
    expect(find.text('Growatt ShineServer'), findsNothing);
    expect(find.text('Sungrow iSolarCloud'), findsNothing);
    await t.tap(find.text('Polycab').last);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Polycab one'), findsOneWidget);
    expect(find.text('Vasanth villa'), findsNothing);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('sort: live kW, today kWh, capacity, name', (t) async {
    final s = await _state(t);
    await _show(t, s);
    expect(find.text('Sort: Live kW'), findsOneWidget);
    expect(_order(t).take(2), ['Vasanth villa', 'Polycab one']);

    Future<void> pick(String from, String to) async {
      await t.tap(find.text(from));
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text(to).last);
      await t.pump(const Duration(milliseconds: 400));
    }

    await pick('Sort: Live kW', 'Sort: Capacity kWp');
    expect(_order(t), ['Genesis standby', 'Polycab two', 'Fault site', 'Vasanth villa', 'Polycab one']);
    await pick('Sort: Capacity kWp', 'Sort: Name A-Z');
    expect(_order(t), ['Fault site', 'Genesis standby', 'Polycab one', 'Polycab two', 'Vasanth villa']);
    await pick('Sort: Name A-Z', 'Sort: Today kWh');
    expect(_order(t).take(3), ['Vasanth villa', 'Polycab one', 'Genesis standby']);
    await pick('Sort: Today kWh', 'Sort: Alerts first');
    expect(_order(t).first, 'Fault site');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('Compare view: table with every plant and a fleet total row', (t) async {
    final s = await _state(t);
    await _show(t, s);
    await t.tap(find.text('Compare').first);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('Fleet Total (5)'), findsOneWidget);
    expect(find.text('32 kWp'), findsOneWidget); // 5 + 10 + 3 + 8 + 6
    expect(find.text('3.30 kW'), findsWidgets); // 2.1 + 1.2 (the total row and the summary tile)
    for (final h in ['Plant', 'Status', 'Rated', 'Live AC', 'Load %', 'Today', 'Yield', 'Lifetime', 'Grid / Temp', 'Synced']) {
      expect(find.text(h), findsOneWidget, reason: h);
    }
    expect(find.text('231V / 41°C'), findsWidgets);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('Compare Chart: ticking plants charts just those', (t) async {
    final s = await _state(t);
    await _show(t, s);
    await t.tap(find.text('Compare Chart'));
    await t.pump();
    expect(find.text('Fleet Performance Comparison (Top 5)'), findsOneWidget);
    expect(find.text('Today Gen (kWh)'), findsOneWidget);
    expect(find.text('Live AC (kW)'), findsOneWidget);
    // tick two plants
    await t.tap(find.text('Compare').at(1)); // the first card's own tick box (the first 'Compare' is the view switcher)
    await t.pump();
    await t.tap(find.text('Compare').at(2));
    await t.pump();
    expect(find.text('Side-by-Side Comparison (2 Selected)'), findsOneWidget);
    expect(find.text('Chart (2)'), findsOneWidget);
    await t.tap(find.text('Clear'));
    await t.pump();
    expect(find.text('Fleet Performance Comparison (Top 5)'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('Inspect opens the Single view for that plant, with a switcher between plants', (t) async {
    final s = await _state(t);
    await _show(t, s);
    // the Polycab one card
    final card = find.ancestor(of: find.text('Polycab one'), matching: find.byType(InkWell)).first;
    await t.tap(find.descendant(of: card, matching: find.text('Inspect')));
    await t.pump(const Duration(milliseconds: 300));
    expect(s.activePlantId, '3');
    expect(find.text('All 5 plants grid'), findsOneWidget);
    expect(find.text('Compare table'), findsOneWidget);
    expect(find.text('O&M alerts for this plant'), findsOneWidget);
    expect(find.text('Connection'), findsOneWidget);
    // back to the grid
    await t.tap(find.text('All 5 plants grid'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Inspect'), findsNWidgets(5));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('no plants: the connect card, no toolbar', (t) async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await t.runAsync(() => s.load());
    s.role = UserRole.employee;
    s.loginMobile = '9533334645';
    t.view.physicalSize = const Size(412, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    C.apply(false);
    await _show(t, s);
    expect(find.text('No inverter connected'), findsOneWidget);
    expect(find.text('All Grid'), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });
}
