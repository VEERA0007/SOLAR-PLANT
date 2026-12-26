import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/core/usc.dart';
import 'package:solar_plant/ui/estimator_page.dart';
import 'package:solar_plant/ui/theme.dart';
import 'package:solar_plant/ui/usc_section.dart';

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

final _shotKey = GlobalKey();

Future<void> _shot(WidgetTester t, String name) async {
  final dir = Directory('screenshots')..createSync(recursive: true);
  await t.runAsync(() async {
    final b = _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1.5);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

const _names = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Twelve months, Dec 2025 to Nov 2026, as TGSPDCL returns them.
List<UscMonth> _twelve() => [
      for (var i = 0; i < 12; i++)
        UscMonth(
          month: '${_names[(i + 11) % 12]} ${i == 0 ? 2025 : 2026}',
          units: 200.0 + i * 10,
          bill: 1200.0 + i * 50,
        ),
    ];

/// A source that answers from memory and counts the calls. No network.
class _FakeSource implements UscSource {
  final UscRecord Function(String usc, UscDiscom d) make;
  int calls = 0;
  _FakeSource(this.make);

  @override
  bool needsCaptcha(UscDiscom discom) => false;

  @override
  bool offersMobile(UscDiscom discom) => false;

  @override
  Future<UscRecord> fetch({required String usc, required UscDiscom discom, String? captcha, String? captchaId, String? mobile}) async {
    calls++;
    return make(usc, discom);
  }
}

UscRecord _tgRecord(String usc, UscDiscom d) => UscRecord(
      usc: usc,
      discom: d,
      consumerName: 'Test Consumer',
      months: _twelve(),
      fetchedAt: DateTime(2026, 12, 26, 14, 30),
      sourceLabel: 'TGSPDCL Direct API',
      category: 'Domestic',
    );

UscRecord _latestOnly(String usc, UscDiscom d) => UscRecord(
      usc: usc,
      discom: d,
      consumerName: 'AP Consumer',
      months: const [UscMonth(month: 'Nov 2026', units: 310, bill: 2100, present: true)],
      fetchedAt: DateTime(2026, 12, 26, 14, 30),
      sourceLabel: 'APEPDCL Live',
    );

/// Presses the button that holds [label], without depending on where the page is scrolled to.
Future<void> _press(WidgetTester t, Finder label) async {
  final button = find.ancestor(of: label, matching: find.byWidgetPredicate((w) => w is FilledButton));
  final onPressed = t.widget<FilledButton>(button.first).onPressed;
  expect(onPressed, isNotNull);
  onPressed!();
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

Finder get _uscField => find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Enter USC number');

Widget _shell(Widget child) => RepaintBoundary(
      key: _shotKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(false),
        home: Scaffold(body: child),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  Future<void> phone(WidgetTester t) async {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('TGSPDCL: 12 months show, no short-history note, and Synced hands the record over', (t) async {
    await phone(t);
    final source = _FakeSource(_tgRecord);
    UscRecord? applied;
    final link = UscLink();
    addTearDown(link.dispose);
    await t.pumpWidget(_shell(SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: UscSection(link: link, source: source, onApply: (r) => applied = r),
    )));
    await t.enterText(_uscField, '110420138');
    await t.pump();
    expect(find.text('Fetch gives 12 months automatically'), findsOneWidget);
    await t.tap(find.text('Fetch Govt Bill'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(source.calls, 1);
    expect(find.text('12-Mo Verified Avg Units'), findsOneWidget);
    expect(find.text('12/12 Portal Verified'), findsOneWidget);
    expect(find.textContaining('shows only the latest bill'), findsNothing);
    expect(find.textContaining('Only 1 of 12'), findsNothing);
    await _shot(t, 'usc-tg-12-months');
    await _press(t, find.textContaining('Synced ('));
    expect(applied, isNotNull);
    expect(applied!.billedCount, 12);
    expect(applied!.avgUnits, closeTo(255, 1e-9));
    expect(t.takeException(), isNull);
  });

  testWidgets('APEPDCL: only the latest bill says so, then pasted rows fill the 12 months', (t) async {
    await phone(t);
    final source = _FakeSource(_latestOnly);
    UscRecord? applied;
    final link = UscLink();
    addTearDown(link.dispose);
    await t.pumpWidget(_shell(SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: UscSection(link: link, source: source, onApply: (r) => applied = r),
    )));
    await t.tap(find.text('AP'));
    await t.pump();
    await t.tap(find.text('APEPDCL'));
    await t.pump();
    expect(find.text('Fetch gives the latest bill · paste the rest'), findsOneWidget);
    await t.enterText(_uscField, '1234567890123');
    await t.pump();
    // A number that fits the chosen DISCOM is not moved to another one.
    expect(find.textContaining('Matched'), findsNothing);
    await t.tap(find.text('Fetch Govt Bill'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(source.calls, 1);
    expect(find.textContaining('APEPDCL shows only the latest bill on its public website. Only 1 of 12 months were found'), findsOneWidget);
    expect(find.textContaining('To fill the 12 months'), findsOneWidget);
    expect(find.text('Paste history'), findsOneWidget);
    await _shot(t, 'usc-apepdcl-latest-only');

    // The paste box opened by itself. Eleven earlier months, copied from the portal in a different style.
    final rows = [
      for (var i = 0; i < 11; i++) '${_names[(i + 11) % 12].toUpperCase()}-${i == 0 ? 2025 : 2026} | ${200 + i * 10} | ${1200 + i * 50}.00',
    ].join('\n');
    await t.enterText(find.byType(TextField).last, rows);
    await _press(t, find.text('Use pasted bills'));
    expect(find.text('12-Mo Verified Avg Units'), findsOneWidget);
    expect(find.text('1/12 Portal Verified'), findsOneWidget);
    expect(find.text('11 Pasted'), findsOneWidget);
    expect(find.textContaining('shows only the latest bill'), findsNothing);
    await _shot(t, 'usc-apepdcl-after-paste');
    await _press(t, find.textContaining('Synced ('));
    expect(applied!.billedCount, 12);
    expect(applied!.fetchedMonths, 1);
    expect(applied!.pastedMonths, 11);
    expect(t.takeException(), isNull);
  });

  testWidgets('units worked out from an amount are marked as estimated', (t) async {
    await phone(t);
    final source = _FakeSource((usc, d) => UscRecord(
          usc: usc,
          discom: d,
          consumerName: '',
          months: const [UscMonth(month: 'Nov 2026', units: 150, bill: 900, present: true)],
          fetchedAt: DateTime(2026, 12, 26),
          unitsEstimated: true,
        ));
    final link = UscLink();
    addTearDown(link.dispose);
    await t.pumpWidget(_shell(SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: UscSection(link: link, source: source, onApply: (_) {}),
    )));
    await t.enterText(_uscField, '110420138');
    await t.tap(find.text('Fetch Govt Bill'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('units are worked out from the amount'), findsOneWidget);
  });

  testWidgets('Estimator: USC Number tab fetches, applies the average, and shows the record again', (t) async {
    await phone(t);
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await t.runAsync(() => s.load());
    final source = _FakeSource(_tgRecord);
    await t.pumpWidget(_shell(EstimatorPage(state: s, uscSource: source)));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('USC Number'));
    await t.pump();
    expect(find.text('4-State DISCOM Portal Interlink'), findsOneWidget);
    await t.enterText(_uscField, '110420138');
    await t.pump();
    await t.ensureVisible(find.text('Fetch Govt Bill'));
    await t.pump();
    await t.tap(find.text('Fetch Govt Bill'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('12-Mo Verified Avg Units'), findsOneWidget);
    await _shot(t, 'usc-estimator-fetched');
    await _press(t, find.textContaining('Synced ('));
    await t.pump(const Duration(milliseconds: 300));
    // Back on the Units tab with the 12-month average filled in, from the DISCOM.
    expect(find.widgetWithText(TextField, '255'), findsOneWidget);
    expect(find.text('kWh (Govt DISCOM)'), findsOneWidget);
    expect(s.discom.id, 'tgspdcl');
    // Opening USC Number again shows the same record, not an empty form.
    await t.ensureVisible(find.text('USC Number'));
    await t.pump();
    await t.tap(find.text('USC Number'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('12-Mo Verified Avg Units'), findsOneWidget);
    expect(source.calls, 1);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
