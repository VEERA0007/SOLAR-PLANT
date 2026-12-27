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
  UscConnection? lastConnection;
  String? lastUsc;
  _FakeSource(this.make);

  @override
  bool needsCaptcha(UscDiscom discom) => false;

  @override
  bool offersMobile(UscDiscom discom) => false;

  @override
  Future<UscRecord> fetch({
    required String usc,
    required UscDiscom discom,
    String? captcha,
    String? captchaId,
    String? mobile,
    UscConnection connection = UscConnection.lt,
  }) async {
    calls++;
    lastConnection = connection;
    lastUsc = usc;
    return make(usc, discom);
  }
}

UscRecord _tgRecord(String usc, UscDiscom d) => UscRecord(
      usc: usc,
      discom: d,
      consumerName: 'Test Consumer',
      address: '12-3-45, Gandhi Nagar, Hyderabad',
      months: _twelve(),
      fetchedAt: DateTime(2026, 12, 26, 14, 30),
      sourceLabel: 'TGSPDCL Direct API',
      category: 'Domestic',
      loadKw: 5,
      phase: 'three_phase',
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

/// Scrolls the page so [f] is at the top of the screen, so a screenshot shows it.
Future<void> _scrollTo(WidgetTester t, Finder f) async {
  // With no duration the page jumps straight there.
  Scrollable.ensureVisible(t.element(f.first), alignment: 0.0);
  await t.pump();
  await t.pump(const Duration(milliseconds: 50));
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


  Future<void> openSection(WidgetTester t, UscSource source, {UscLink? link, void Function(UscRecord)? onApply}) async {
    await t.pumpWidget(_shell(SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: UscSection(link: link ?? UscLink(), source: source, onApply: onApply ?? (_) {}),
    )));
  }

  Future<void> fetchNow(WidgetTester t) async {
    await t.tap(find.text('Fetch Govt Bill'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('Past Year Bill History: replaces the 13-month box and is locked to one year', (t) async {
    await phone(t);
    await openSection(t, _FakeSource(_tgRecord));
    expect(find.text('Past Year Bill History'), findsOneWidget);
    expect(find.text('1 Year · Locked'), findsOneWidget);
    expect(find.textContaining('13-Mo'), findsNothing);
    expect(find.textContaining('Searching End Month'), findsNothing);
    // Twelve month chips, none pickable before a bill is fetched.
    for (var i = 0; i < 12; i++) {
      expect(find.byKey(ValueKey('year-chip-$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('year-chip-12')), findsNothing);
    expect(find.textContaining('Fetch a bill to pick months'), findsOneWidget);
    await _shot(t, 'usc-past-year-before-fetch');
  });

  testWidgets('picking one month shows that month, two months show the months between them', (t) async {
    await phone(t);
    UscRecord? applied;
    await openSection(t, _FakeSource(_tgRecord), onApply: (r) => applied = r);
    await t.enterText(_uscField, '110420138');
    await t.pump();
    await fetchNow(t);
    expect(find.text('Whole year: Dec 2025 to Nov 2026'), findsOneWidget);
    expect(find.text('12-Mo Verified Avg Units'), findsOneWidget);

    // One month: Oct 2026 (units 300, bill 1700).
    await t.tap(find.byKey(const ValueKey('year-chip-10')));
    await t.pump();
    expect(find.text('Showing Oct 2026'), findsOneWidget);
    expect(find.text('Oct 2026 Units'), findsOneWidget);
    expect(find.text('300 kWh'), findsNWidgets(2), reason: 'the average card and the one row in the bill list');
    expect(find.text('Oct 2026'), findsOneWidget, reason: 'one row in the bill list');
    expect(find.text('Hide 1-Mo DISCOM Bills'), findsOneWidget);
    await _shot(t, 'usc-picker-one-month');
    await _scrollTo(t, find.text('USC #110420138'));
    await _shot(t, 'usc-results-one-month');
    await _scrollTo(t, find.byKey(const ValueKey('year-chip-11')));

    // A second month: Oct and Nov, average of 300 and 310.
    await t.tap(find.byKey(const ValueKey('year-chip-11')));
    await t.pump();
    expect(find.text('Showing Oct 2026 to Nov 2026 · 2 months'), findsOneWidget);
    expect(find.text('2-Mo Avg Units'), findsOneWidget);
    expect(find.text('305 kWh'), findsOneWidget);
    expect(find.text('Hide 2-Mo DISCOM Bills'), findsOneWidget);
    await _shot(t, 'usc-picker-two-months');
    await _scrollTo(t, find.text('USC #110420138'));
    await _shot(t, 'usc-results-two-months');
    await _scrollTo(t, find.byKey(const ValueKey('year-last3')));

    // Last 3 months, and Synced hands over only those months.
    await t.tap(find.byKey(const ValueKey('year-last3')));
    await t.pump();
    expect(find.text('Showing Sep 2026 to Nov 2026 · 3 months'), findsOneWidget);
    await _press(t, find.textContaining('Synced ('));
    expect(applied!.billedCount, 3);
    expect(applied!.avgUnits, closeTo(300, 1e-9));
    expect(applied!.billed.first.month, 'Sep 2026');

    // Whole year again.
    await t.tap(find.byKey(const ValueKey('year-whole')));
    await t.pump();
    expect(find.text('Whole year: Dec 2025 to Nov 2026'), findsOneWidget);
    expect(find.text('12-Mo Verified Avg Units'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('name, DISCOM, contract load and address show above the averages', (t) async {
    await phone(t);
    await openSection(t, _FakeSource(_tgRecord));
    await t.enterText(_uscField, '110420138');
    await t.pump();
    await fetchNow(t);
    final details = find.byKey(const ValueKey('usc-details'));
    expect(details, findsOneWidget);
    expect(find.descendant(of: details, matching: find.text('Test Consumer')), findsOneWidget);
    expect(find.descendant(of: details, matching: find.text('5 kW · 3-phase')), findsOneWidget);
    expect(find.descendant(of: details, matching: find.text('12-3-45, Gandhi Nagar, Hyderabad')), findsOneWidget);
    expect(find.descendant(of: details, matching: find.textContaining('TGSPDCL ·')), findsOneWidget);
    expect(find.descendant(of: details, matching: find.textContaining('LT (Low Tension)')), findsOneWidget);
    // Above the average cards.
    expect(t.getTopLeft(details).dy < t.getTopLeft(find.text('12-Mo Verified Avg Units')).dy, isTrue);
    await _scrollTo(t, find.text('USC #110420138'));
    await _shot(t, 'usc-details-block');
  });

  testWidgets('a detail the portal did not give says so instead of disappearing', (t) async {
    await phone(t);
    await openSection(t, _FakeSource(_latestOnly));
    await t.tap(find.text('AP'));
    await t.pump();
    await t.tap(find.text('APEPDCL'));
    await t.pump();
    await t.enterText(_uscField, '1234567890123');
    await t.pump();
    await fetchNow(t);
    final details = find.byKey(const ValueKey('usc-details'));
    expect(find.descendant(of: details, matching: find.text('AP Consumer')), findsOneWidget);
    expect(find.descendant(of: details, matching: find.text('Not shown by APEPDCL')), findsNWidgets(2));
    expect(find.textContaining('No bill yet for: Dec 2025'), findsOneWidget);
    await _scrollTo(t, find.text('USC #1234567890123'));
    await _shot(t, 'usc-apepdcl-details-missing');
  });

  testWidgets('months saved for the same USC are kept when it is fetched again', (t) async {
    await phone(t);
    final apepdcl = kDiscoms.firstWhere((d) => d.code == 'APEPDCL');
    final link = UscLink();
    addTearDown(link.dispose);
    link.saved.value = [
      UscRecord(
        usc: '1234567890123',
        discom: apepdcl,
        consumerName: 'AP Consumer',
        months: [for (final m in parsePastedBills([for (var i = 0; i < 11; i++) '${_names[(i + 11) % 12]} ${i == 0 ? 2025 : 2026} ${200 + i * 10} ${1200 + i * 50}'].join('\n')).months) m],
        fetchedAt: DateTime(2026, 11, 20),
      ),
    ];
    await openSection(t, _FakeSource(_latestOnly), link: link);
    await t.tap(find.text('AP'));
    await t.pump();
    await t.tap(find.text('APEPDCL'));
    await t.pump();
    await t.enterText(_uscField, '1234567890123');
    await t.pump();
    await fetchNow(t);
    expect(find.text('Kept 11 earlier months you saved for this USC.'), findsOneWidget);
    expect(find.text('12-Mo Verified Avg Units'), findsOneWidget);
    expect(find.textContaining('No bill yet for'), findsNothing);
    expect(link.saved.value.single.billedCount, 12);
  });

  testWidgets('HT: its own number box, its own page, and a miss opens the paste box', (t) async {
    await phone(t);
    final source = _FakeSource((usc, d) => throw UscException('No bill found for this number.'));
    await openSection(t, source);
    await t.tap(find.byKey(const ValueKey('conn-HT')));
    await t.pump();
    expect(find.text('HT Service Number'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Enter HT service number'), findsOneWidget);
    expect(find.text('HT bills: open the HT page · paste the rows'), findsOneWidget);
    // An HT number with an area code and a space is accepted, and the space is kept for the portal.
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Enter HT service number'), '1234  56789');
    await t.pump();
    expect(find.text('HT Number Ready'), findsOneWidget);
    expect(find.textContaining('Valid HT service number'), findsOneWidget);
    await t.tap(find.text('Fetch Govt Bill'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(source.calls, 1);
    expect(source.lastConnection, UscConnection.ht);
    expect(source.lastUsc, '1234 56789');
    expect(find.textContaining('No bill found for this number.'), findsOneWidget);
    expect(find.text('Use pasted bills'), findsOneWidget, reason: 'the paste box opened by itself');
    await _shot(t, 'usc-ht-not-found');
    // Back to LT: the normal number box is back.
    await t.tap(find.byKey(const ValueKey('conn-LT')));
    await t.pump();
    expect(find.text('Unique Service Number (USC No.)'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('HT: a fetched HT connection is shown as HT and offers the HT bill page', (t) async {
    await phone(t);
    final source = _FakeSource((usc, d) => UscRecord(
          usc: usc,
          discom: d,
          consumerName: 'Factory Ltd',
          months: const [UscMonth(month: 'Nov 2026', units: 9000, bill: 72000, present: true)],
          fetchedAt: DateTime(2026, 12, 26),
          connection: UscConnection.ht,
          loadKw: 150,
          category: 'HT-I Industry',
        ));
    await openSection(t, source);
    await t.tap(find.byKey(const ValueKey('conn-HT')));
    await t.pump();
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Enter HT service number'), '1234 56789');
    await t.pump();
    await fetchNow(t);
    final details = find.byKey(const ValueKey('usc-details'));
    expect(find.descendant(of: details, matching: find.textContaining('HT (High Tension)')), findsOneWidget);
    expect(find.descendant(of: details, matching: find.text('150 kW')), findsOneWidget);
    expect(find.text('Open TGSPDCL HT bill page'), findsOneWidget);
    expect(find.textContaining('keeps HT bills on its HT bill page'), findsOneWidget);
  });

  testWidgets('TGNPDCL offers its second history page next to the main one', (t) async {
    await phone(t);
    await openSection(t, _FakeSource((usc, d) => UscRecord(
          usc: usc,
          discom: d,
          consumerName: 'N Consumer',
          months: const [UscMonth(month: 'Nov 2026', units: 150, bill: 900, present: true)],
          fetchedAt: DateTime(2026, 12, 26),
        )));
    await t.tap(find.text('TGNPDCL'));
    await t.pump();
    final tn = kDiscoms.firstWhere((d) => d.code == 'TGNPDCL');
    await t.enterText(_uscField, '1' * tn.usclengths.first);
    await t.pump();
    await fetchNow(t);
    expect(find.text('Open TGNPDCL history page'), findsOneWidget);
    expect(find.text('Open TGNPDCL EBS page'), findsOneWidget);
  });

  testWidgets('USC History is a drop-down: closed by default, a number is picked from the list', (t) async {
    await phone(t);
    final link = UscLink();
    addTearDown(link.dispose);
    final tg = kDiscoms.first;
    link.saved.value = [
      for (var i = 0; i < 7; i++)
        UscRecord(
          usc: '11042010$i',
          discom: tg,
          consumerName: 'Consumer $i',
          months: _twelve(),
          fetchedAt: DateTime(2026, 12, 26),
        ),
    ];
    final opened = <UscLoad>[];
    await t.pumpWidget(_shell(SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: UscHistory(link: link, onOpen: opened.add),
    )));
    expect(find.text('USC History'), findsOneWidget);
    expect(find.text('7 Saved'), findsOneWidget);
    expect(find.text('Tap to choose from your saved USC numbers'), findsOneWidget);
    expect(find.byKey(const ValueKey('usc-history-110420103')), findsNothing, reason: 'closed: no list');
    await _shot(t, 'usc-history-closed');

    await t.tap(find.byKey(const ValueKey('usc-history-toggle')));
    await t.pump();
    expect(find.byKey(const ValueKey('usc-history-110420103')), findsOneWidget);
    expect(find.byKey(const ValueKey('usc-history-filter')), findsOneWidget, reason: 'a long list gets a search box');
    await _shot(t, 'usc-history-open');

    // The search box narrows the list.
    await t.enterText(find.byKey(const ValueKey('usc-history-filter')), '0106');
    await t.pump();
    expect(find.byKey(const ValueKey('usc-history-110420106')), findsOneWidget);
    expect(find.byKey(const ValueKey('usc-history-110420103')), findsNothing);

    // Picking a number shows that lookup again and closes the list.
    await t.tap(find.byKey(const ValueKey('usc-history-110420106')));
    await t.pump();
    expect(opened.length, 1);
    expect(opened.single.record.usc, '110420106');
    expect(opened.single.refetch, isFalse);
    expect(find.text('Showing #110420106 · TGSPDCL'), findsOneWidget);
    expect(find.byKey(const ValueKey('usc-history-110420106')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('USC History with nothing saved shows nothing', (t) async {
    await phone(t);
    final link = UscLink();
    addTearDown(link.dispose);
    await t.pumpWidget(_shell(UscHistory(link: link, onOpen: (_) {})));
    expect(find.text('USC History'), findsNothing);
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
