import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/main.dart' show Shell;
import 'package:solar_plant/ui/app_nav.dart';
import 'package:solar_plant/ui/employee_home.dart';
import 'package:solar_plant/ui/inverter_tab.dart';
import 'package:solar_plant/ui/permissions.dart';
import 'package:solar_plant/ui/service_level.dart';
import 'package:solar_plant/ui/sun_scene.dart';
import 'package:solar_plant/ui/theme.dart';

/// The bottom bar: tab order, icons, the sliding highlight and the screen transition.

/// The tab icons come from the material_symbols_icons font; a plain test run doesn't load it, so
/// find it in the package cache and register it (otherwise every icon would draw as a square).
Future<void> _loadSymbolsFont() async {
  final cfg = File('.dart_tool/package_config.json');
  // ignore: avoid_print
  print('symbols font: config ${cfg.existsSync()} in ${Directory.current.path}');
  if (!cfg.existsSync()) return;
  final pkgs = (jsonDecode(cfg.readAsStringSync()) as Map<String, dynamic>)['packages'] as List<dynamic>;
  for (final p in pkgs) {
    if (p['name'] != 'material_symbols_icons') continue;
    var root = Uri.parse(p['rootUri'] as String);
    if (!root.hasScheme) root = cfg.parent.uri.resolveUri(root);
    final dir = Directory.fromUri(root.resolve('lib/fonts/'));
    // ignore: avoid_print
    print('symbols font: dir ${dir.path} exists ${dir.existsSync()} root $root');
    if (!dir.existsSync()) return;
    for (final f in dir.listSync().whereType<File>()) {
      // ignore: avoid_print
      print('symbols font: file ${f.path}');
      if (!f.path.contains('Rounded')) continue;
      final loader = FontLoader('packages/material_symbols_icons/MaterialSymbolsRounded');
      loader.addFont(Future.value(ByteData.view(Uint8List.fromList(f.readAsBytesSync()).buffer)));
      await loader.load();
      return;
    }
  }
}

Future<void> _loadFonts() async {
  await _loadSymbolsFont();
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

final _key = GlobalKey();

Future<void> _shot(WidgetTester t, String name) async {
  final dir = Directory('screenshots')..createSync(recursive: true);
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1.5);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

class _App extends StatelessWidget {
  final AppState s;
  const _App(this.s);
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: s,
        builder: (context, _) => RepaintBoundary(
          key: _key,
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(false), home: Shell(state: s)),
        ),
      );
}

Future<AppState> _signedIn(WidgetTester t, UserRole r) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await t.runAsync(() => s.load());
  s.role = r;
  s.loginMobile = r == UserRole.employee ? '9533334645' : '9052840543';
  t.view.physicalSize = const Size(412, 915);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(_App(s));
  await t.pump(const Duration(seconds: 1));
  return s;
}

Finder _barText(String label) => find.descendant(of: find.byType(AppNavBar), matching: find.text(label));
Finder _barIcon(IconData i) => find.descendant(of: find.byType(AppNavBar), matching: find.byIcon(i));
double _fill(WidgetTester t, IconData i) => t.widget<Icon>(_barIcon(i)).fill ?? 0;

/// Pill's left edge on screen.
double _pillX(WidgetTester t) =>
    t.getTopLeft(find.descendant(of: find.byType(AnimatedPositioned), matching: find.byType(DecoratedBox)).first).dx;

void _phone(WidgetTester t, Size size) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// Opacity of each tab's slot in the stack (hidden tabs are 0).
List<double> _slotOpacities(WidgetTester t) {
  final stack = t.widget<Stack>(find.descendant(of: find.byType(TabStack), matching: find.byType(Stack)).first);
  return [for (final c in stack.children) (((c as Offstage).child! as IgnorePointer).child! as Opacity).opacity];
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

  testWidgets('employee bar order is Home, Inverter, Estimator, Appliance, Service', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    final xs = [for (final l in ['Home', 'Inverter', 'Estimator', 'Appliance Analysis', 'Service']) t.getCenter(_barText(l)).dx];
    for (var i = 1; i < xs.length; i++) {
      expect(xs[i], greaterThan(xs[i - 1]), reason: 'tab $i sits right of tab ${i - 1}');
    }
    expect(s.visibleTabs, [0, 3, 1, 2, 4]);
    await _shot(t, 'nav-employee-home');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('picked tab fills its icon in, the others stay outline', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    expect(_fill(t, Symbols.home_rounded), 1);
    expect(_fill(t, Symbols.solar_power_rounded), 0);
    await t.tap(_barText('Inverter'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 140));
    // half way: the old icon is part way to outline and the new one part way to filled
    expect(_fill(t, Symbols.home_rounded), allOf(greaterThan(0), lessThan(1)));
    expect(_fill(t, Symbols.solar_power_rounded), allOf(greaterThan(0), lessThan(1)));
    await t.pump(const Duration(milliseconds: 400));
    expect(s.tab, 3);
    expect(_fill(t, Symbols.solar_power_rounded), 1);
    expect(_fill(t, Symbols.home_rounded), 0);
    await _shot(t, 'nav-inverter-selected');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('switching tabs fades the screens across and slides the highlight with them', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    final x0 = _pillX(t);
    expect(find.byType(EmployeeHomePage), findsOneWidget);
    expect(find.byType(InverterTab), findsNothing);

    await t.tap(_barText('Inverter'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100)); // the animation starts on this frame
    await t.pump(const Duration(milliseconds: 140));
    // half way: both screens are on show, neither at full strength, and the highlight is between the two tabs
    expect(find.byType(EmployeeHomePage), findsOneWidget);
    expect(find.byType(InverterTab), findsOneWidget);
    final opacities = _slotOpacities(t).where((o) => o > 0 && o < 1).toList();
    expect(opacities.length, 2);
    expect(opacities.reduce((a, b) => a + b), closeTo(1.0, 1e-9));
    final xm = _pillX(t);
    expect(xm, greaterThan(x0));
    await _shot(t, 'nav-mid-transition');

    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(InverterTab), findsOneWidget);
    expect(find.byType(EmployeeHomePage), findsNothing);
    final x1 = _pillX(t);
    expect(x1, greaterThan(xm));
    // lands exactly under the second slot
    final slot = 412 / 5;
    expect(x1, closeTo(slot + (slot - kNavPillW) / 2, 0.5));
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('a screen keeps its state while you look at another tab', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    final before = t.state(find.byType(EmployeeHomePage));
    await t.tap(_barText('Service'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(EmployeeHomePage), findsNothing);
    expect(find.byType(EmployeeHomePage, skipOffstage: false), findsOneWidget);
    await t.tap(_barText('Home'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(t.state(find.byType(EmployeeHomePage)), same(before));
    // the highlight went back under the first slot
    expect(_pillX(t), closeTo((412 / 5 - kNavPillW) / 2, 0.5));
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('customer bar has Home, Appliance and Service only', (t) async {
    final s = await _signedIn(t, UserRole.customer);
    expect(s.visibleTabs, [0, 2, 4]);
    expect(_barText('Inverter'), findsNothing);
    expect(_barText('Estimator'), findsNothing);
    expect(_barText('Appliance Analysis'), findsOneWidget);
    await _shot(t, 'nav-customer-home');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('icon sheet: the old set next to the new set', (t) async {
    const labels = ['Home', 'Inverter', 'Estimator', 'Appliance', 'Service'];
    const before = [Icons.home_outlined, Icons.solar_power_outlined, Icons.request_quote_outlined, Icons.devices_other_outlined, Icons.handyman_outlined];
    const now = [Symbols.home_rounded, Symbols.solar_power_rounded, Symbols.calculate_rounded, Symbols.electric_meter_rounded, Symbols.home_repair_service_rounded];
    Widget row(String title, String note, List<Widget> icons) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            Text(note, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 10),
            Row(children: [
              for (var i = 0; i < icons.length; i++)
                Expanded(child: Column(children: [icons[i], const SizedBox(height: 4), Text(labels[i], style: const TextStyle(fontSize: 11))])),
            ]),
          ]),
        );
    _phone(t, const Size(412, 440));
    await t.pumpWidget(RepaintBoundary(
      key: _key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(false),
        home: Scaffold(
          body: SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              row('Before', 'Material Icons (2014 set), filled shapes', [for (final i in before) Icon(i, size: 30)]),
              row('Now, idle', 'Material Symbols Rounded, outline', [for (final i in now) Icon(i, size: 30, fill: 0, weight: 400, opticalSize: 24)]),
              row('Now, picked', 'same icon, filled and slightly heavier', [for (final i in now) Icon(i, size: 30, fill: 1, weight: 500, opticalSize: 24, color: const Color(0xFF1565C0))]),
            ]),
          ),
        ),
      ),
    ));
    await t.pump();
    expect(t.takeException(), isNull);
    await _shot(t, 'icons-before-after');
    await t.pumpWidget(const SizedBox());
  });
}
