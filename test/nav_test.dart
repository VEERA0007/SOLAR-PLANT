import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/main.dart' show Shell;
import 'package:solar_plant/ui/app_nav.dart';
import 'package:solar_plant/ui/brand.dart';
import 'package:solar_plant/ui/employee_home.dart';
import 'package:solar_plant/ui/inverter_tab.dart';
import 'package:solar_plant/ui/permissions.dart';
import 'package:solar_plant/ui/service_level.dart';
import 'package:solar_plant/ui/sun_scene.dart';
import 'package:solar_plant/ui/theme.dart';

/// The bottom bar: tab order, icons, the sliding highlight and the screen transition.

/// The tab icons come from the tabler_icons_plus font; a plain test run doesn't load it, so find it in
/// the package cache and register it (otherwise every icon would draw as a square).
Future<void> _loadIconFont() async {
  final cfg = File('.dart_tool/package_config.json');
  if (!cfg.existsSync()) return;
  final pkgs = (jsonDecode(cfg.readAsStringSync()) as Map<String, dynamic>)['packages'] as List<dynamic>;
  for (final p in pkgs) {
    if (p['name'] != TablerIcons.home.fontPackage) continue;
    var root = Uri.parse(p['rootUri'] as String);
    if (!root.hasScheme) root = cfg.parent.uri.resolveUri(root);
    if (!root.path.endsWith('/')) root = root.replace(path: '${root.path}/'); // package roots come without the closing slash
    final fonts = Directory.fromUri(root.resolve('lib/')).listSync(recursive: true).whereType<File>().where((f) => f.path.toLowerCase().endsWith('.ttf')).toList();
    debugPrint('icon font files: ${[for (final f in fonts) f.path.split('/').last]}');
    if (fonts.isEmpty) return;
    // the package ships an outline font and a filled one; the icons used here are the outline set
    final pick = fonts.firstWhere((f) => !f.path.toLowerCase().contains('filled'), orElse: () => fonts.first);
    final loader = FontLoader('packages/${TablerIcons.home.fontPackage}/${TablerIcons.home.fontFamily}');
    loader.addFont(Future.value(ByteData.view(Uint8List.fromList(pick.readAsBytesSync()).buffer)));
    await loader.load();
    return;
  }
}

Future<void> _loadFonts() async {
  await _loadIconFont();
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

Finder _barText(String label) => find.descendant(of: find.byType(AppNavBar), matching: find.text(navLabelRows(label)));
Finder _barIcon(IconData i) => find.descendant(of: find.byType(AppNavBar), matching: find.byIcon(i));
Color? _iconColor(WidgetTester t, IconData i) => t.widget<Icon>(_barIcon(i)).color;
Color? _labelColor(WidgetTester t, String label) =>
    t.widget<AnimatedDefaultTextStyle>(find.ancestor(of: _barText(label), matching: find.byType(AnimatedDefaultTextStyle)).first).style.color;

/// The capsule itself (inside its coloured edge).
Rect _capsule(WidgetTester t) => t.getRect(find.descendant(of: find.byType(AppNavBar), matching: find.byType(LayoutBuilder)).first);

/// Pill's left edge on screen.
double _pillX(WidgetTester t) =>
    t.getTopLeft(find.descendant(of: find.byType(AnimatedPositioned), matching: find.byType(DecoratedBox)).first).dx;

/// Left edge the pill should have under tab [i] of a five-tab bar on a 412 px wide phone.
double _pillFor(int i) {
  const inner = 412 - 2 * AppNavBar.sideGap - 2 * AppNavBar.edge;
  final slot = AppNavBar.slotWidth(inner, 5);
  final lefts = [0.0, slot, slot * 2, slot * 2 + AppNavBar.centreSlotW, slot * 3 + AppNavBar.centreSlotW];
  return AppNavBar.sideGap + AppNavBar.edge + lefts[i] + (slot - AppNavBar.pillWidth(slot)) / 2;
}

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

  testWidgets('employee bar: Home, Inverter, round Estimator in the middle, Appliance, Service', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    final xs = [for (final l in ['Home', 'Inverter', 'Appliance Analysis', 'Service']) t.getCenter(_barText(l)).dx];
    for (var i = 1; i < xs.length; i++) {
      expect(xs[i], greaterThan(xs[i - 1]), reason: 'tab $i sits right of tab ${i - 1}');
    }
    expect(s.visibleTabs, [0, 3, 1, 2, 4]);
    // the middle tab is exactly in the middle, between Inverter and Appliance, with no name under it
    final mid = find.byTooltip('Estimator');
    expect(mid, findsOneWidget);
    expect(_barText('Estimator'), findsNothing, reason: 'the round button carries no name');
    expect(t.getCenter(mid).dx, closeTo(206, 1));
    expect(t.getCenter(mid).dx, allOf(greaterThan(xs[1]), lessThan(xs[2])));
    // not picked: a plain line icon the same size as the others, with no coloured background
    final disc = t.widget<AnimatedContainer>(find.descendant(of: mid, matching: find.byType(AnimatedContainer)));
    expect((disc.decoration! as BoxDecoration).color, Colors.transparent);
    expect(t.widget<Icon>(_barIcon(TablerIcons.calculator)).size, t.widget<Icon>(_barIcon(TablerIcons.home)).size);
    expect(t.getSize(_barIcon(TablerIcons.calculator)), t.getSize(_barIcon(TablerIcons.home)));
    await _shot(t, 'nav-employee-home');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('every tab is on the same two lines: all the icons on one, labels on the next', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    final disc = t.getCenter(_barIcon(TablerIcons.calculator)).dy;
    for (final icon in [TablerIcons.home, TablerIcons.bolt, TablerIcons.fridge, TablerIcons.tool]) {
      expect(t.getCenter(_barIcon(icon)).dy, closeTo(disc, 0.6), reason: 'the icon is level with the middle tab icon');
    }
    final tops = [for (final l in ['Home', 'Inverter', 'Appliance Analysis', 'Service']) t.getTopLeft(_barText(l)).dy];
    for (final y in tops) {
      expect(y, closeTo(tops.first, 0.6), reason: 'one row or two, every label starts on the same line');
    }
    expect(tops.first, greaterThan(disc), reason: 'labels are below the icon line');
    await _shot(t, 'nav-aligned');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('the bar steps aside when the keyboard opens and when a page is scrolled down, and comes back', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    t.view.physicalSize = const Size(412, 560); // short enough that the home page has to scroll
    await t.pump();
    final bar = find.byType(AppNavBar);
    expect(t.getSize(bar).height, greaterThan(AppNavBar.height));
    // scroll the home page down: the bar goes
    await t.drag(find.byType(ListView).first, const Offset(0, -300));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(t.getSize(find.byType(AutoHideBar)).height, 0);
    // scroll back up: it returns
    await t.drag(find.byType(ListView).first, const Offset(0, 300));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(t.getSize(find.byType(AutoHideBar)).height, greaterThan(AppNavBar.height));
    // the keyboard hides it too
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(t.view.resetViewInsets);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(t.getSize(find.byType(AutoHideBar)).height, 0);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('the bar floats a fixed gap above the bottom and keeps a gap at both sides', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    final r = _capsule(t);
    expect(r.bottom, closeTo(915 - AppNavBar.bottomGap - AppNavBar.edge, 0.5));
    expect(r.left, closeTo(AppNavBar.sideGap + AppNavBar.edge, 0.5));
    expect(r.right, closeTo(412 - AppNavBar.sideGap - AppNavBar.edge, 0.5));
    expect(r.height, AppNavBar.height);
    // the screen above stops where the bar starts: nothing is hidden behind it
    expect(t.getBottomLeft(find.byType(TabStack)).dy, lessThanOrEqualTo(r.top));
    // yellow to green edge
    final edge = t.widgetList<DecoratedBox>(find.descendant(of: find.byType(AppNavBar), matching: find.byType(DecoratedBox))).map((d) => d.decoration).whereType<BoxDecoration>().firstWhere((d) => d.gradient != null);
    expect((edge.gradient! as LinearGradient).colors, [kBrandYellow, kBrandGreen]);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('picked tab turns orange (icon and label), the others stay grey', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    expect(_iconColor(t, TablerIcons.home), kBrandOrange);
    expect(_labelColor(t, 'Home'), kBrandOrange);
    expect(_iconColor(t, TablerIcons.bolt), isNot(kBrandOrange));
    await t.tap(_barText('Inverter'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 140));
    // half way: the old tab is part way back to grey and the new one part way to orange
    expect(_iconColor(t, TablerIcons.home), isNot(kBrandOrange));
    expect(_iconColor(t, TablerIcons.bolt), isNot(kBrandOrange));
    await t.pump(const Duration(milliseconds: 400));
    expect(s.tab, 3);
    expect(_iconColor(t, TablerIcons.bolt), kBrandOrange);
    expect(_labelColor(t, 'Inverter'), kBrandOrange);
    expect(_iconColor(t, TablerIcons.home), isNot(kBrandOrange));
    expect(_labelColor(t, 'Home'), isNot(kBrandOrange));
    await _shot(t, 'nav-inverter-selected');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('switching tabs fades the screens across and slides the highlight with them', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    final x0 = _pillX(t);
    expect(x0, closeTo(_pillFor(0), 0.5));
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
    expect(x1, closeTo(_pillFor(1), 0.5)); // lands exactly under the second tab
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('picking the middle tab puts its icon, in yellow, on an orange circle and hides the highlight', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    await t.tap(find.byTooltip('Estimator'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 500));
    expect(s.tab, 1);
    final disc = t.widget<AnimatedContainer>(find.descendant(of: find.byTooltip('Estimator'), matching: find.byType(AnimatedContainer)));
    final dec = disc.decoration! as BoxDecoration;
    expect(dec.shape, BoxShape.circle);
    expect(dec.color, kBrandOrange);
    expect(_iconColor(t, TablerIcons.calculator), kBrandYellow);
    expect(t.getSize(find.descendant(of: find.byTooltip('Estimator'), matching: find.byType(AnimatedContainer))), const Size(AppNavBar.centreSize, AppNavBar.centreSize));
    final pill = t.widget<AnimatedOpacity>(find.descendant(of: find.byType(AnimatedPositioned), matching: find.byType(AnimatedOpacity)));
    expect(pill.opacity, 0);
    await _shot(t, 'nav-estimator-selected');
    // and back to a normal tab brings the highlight back, under that tab
    await t.tap(_barText('Service'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(s.tab, 4);
    expect(t.widget<AnimatedOpacity>(find.descendant(of: find.byType(AnimatedPositioned), matching: find.byType(AnimatedOpacity))).opacity, 1);
    expect(_pillX(t), closeTo(_pillFor(4), 0.5));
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
    expect(_pillX(t), closeTo(_pillFor(0), 0.5)); // the highlight went back under the first tab
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('customer bar has Home, a round Appliance button and Service only', (t) async {
    final s = await _signedIn(t, UserRole.customer);
    expect(s.visibleTabs, [0, 2, 4]);
    expect(_barText('Inverter'), findsNothing);
    expect(find.byTooltip('Estimator'), findsNothing);
    expect(find.byTooltip('Appliance Analysis'), findsOneWidget);
    expect(t.getCenter(find.byTooltip('Appliance Analysis')).dx, closeTo(206, 1));
    expect(_barText('Home'), findsOneWidget);
    expect(_barText('Service'), findsOneWidget);
    await _shot(t, 'nav-customer-home');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('dark mode bar', (t) async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await t.runAsync(() => s.load());
    s.role = UserRole.employee;
    s.loginMobile = '9533334645';
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: _key, child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(true), home: Shell(state: s))));
    await t.pump(const Duration(seconds: 1));
    expect(_iconColor(t, TablerIcons.home), kBrandOrangeDark);
    await _shot(t, 'nav-employee-dark');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('the Appliance Analysis tab name is written on two rows and stays inside the bar', (t) async {
    final s = await _signedIn(t, UserRole.employee);
    final f = _barText('Appliance Analysis');
    expect(f, findsOneWidget);
    expect(t.widget<Text>(f).data, 'Appliance\nAnalysis');
    final two = t.getRect(f);
    final one = t.getRect(_barText('Home'));
    expect(two.height, greaterThan(one.height * 1.7), reason: 'two rows against one');
    expect(two.bottom, lessThanOrEqualTo(_capsule(t).bottom));
    expect(two.width, lessThan(_capsule(t).width / 5), reason: 'inside its own tab');
    expect(t.takeException(), isNull);
    await _shot(t, 'nav-two-row-label');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('icon sheet: the old set next to the Tabler set', (t) async {
    const labels = ['Home', 'Inverter', 'Estimator', 'Appliance', 'Service'];
    const before = [Icons.home_outlined, Icons.solar_power_outlined, Icons.request_quote_outlined, Icons.devices_other_outlined, Icons.handyman_outlined];
    const now = [TablerIcons.home, TablerIcons.bolt, TablerIcons.calculator, TablerIcons.fridge, TablerIcons.tool];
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
              row('Now', 'Tabler line icons, 2 px rounded stroke', [for (final i in now) Icon(i, size: 30)]),
              row('Picked', 'same icon in orange', [for (final i in now) Icon(i, size: 30, color: kBrandOrange)]),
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
