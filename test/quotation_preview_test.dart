import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_plant/core/calc.dart';
import 'package:solar_plant/core/quotation.dart';
import 'package:solar_plant/export/quotation_content.dart';
import 'package:solar_plant/ui/quotation_preview.dart';
import 'package:solar_plant/ui/theme.dart';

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

Quotation _quote({bool gstOn = true}) {
  final e = EstimateInput(mode: 'bill', monthlyBill: 4000, tariff: 7.5, yieldPerKwDay: 4.3, dcr: true, subsidy: true);
  final first = calculate(e);
  e.costPerKw = defaultRatePerKw(first.kw, 'DCR', 'On-Grid') * 1.089;
  final r = calculate(e);
  return Quotation.build(quotationFromEstimate(
    e: e,
    r: r,
    quoteNumber: 'GS-TEST-001',
    customerName: 'Ravi Kumar',
    customerMobile: '9876543210',
    sitePlace: 'Kukatpally, Hyderabad',
    plantTitle: '',
    gstOn: gstOn,
    preparedBy: 'Solar Manager',
    preparedByMobile: '9533334645',
  ));
}

Future<void> _pagePng(WidgetTester t, int page, String name) async {
  final dir = Directory('screenshots')..createSync(recursive: true);
  await t.runAsync(() async {
    final b = t.renderObject(find.byKey(ValueKey('preview-page-$page'))) as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<void> _open(WidgetTester t, Quotation q) async {
  C.apply(false);
  t.view.physicalSize = const Size(700, 9000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(false), home: QuotationPreviewPage(quotation: q)));
  // let the three letterhead pictures decode
  await t.runAsync(() async {
    final ctx = t.element(find.byType(QuotationPreviewPage));
    for (final a in ['gensolar-cover.jpg', 'gensolar-lh-header.png', 'gensolar-lh-footer.png']) {
      await precacheImage(AssetImage('assets/images/$a'), ctx);
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  testWidgets('the preview shows all 6 pages, every heading on the one green, and the 5 steps', (t) async {
    await _open(t, _quote());
    for (var i = 1; i <= 6; i++) {
      expect(find.byKey(ValueKey('preview-page-$i')), findsOneWidget, reason: 'page $i');
    }
    expect(find.text('Page 6 of 6'), findsOneWidget);
    expect(find.text('6 pages · A4 · PDF'), findsOneWidget);
    // cover text from the quotation
    expect(find.textContaining('RAVI KUMAR'), findsWidgets);
    // every section heading is on the same green
    final headings = find.byKey(const ValueKey('preview-heading'));
    expect(headings, findsWidgets);
    for (final e in headings.evaluate()) {
      final c = e.widget as Container;
      expect((c.decoration as BoxDecoration).color, const Color(0xFF0E745C));
    }
    // PDF: circles 1..5; the Word-only STEP n heads are not there
    expect(find.byKey(const ValueKey('preview-steps')), findsOneWidget);
    expect(find.text('Instant Estimate'), findsWidgets);
    expect(find.text('STEP 1'), findsNothing);
    for (var i = 1; i <= 5; i++) {
      expect(find.text('$i'), findsWidgets);
    }
    await _pagePng(t, 1, 'preview-pdf-1');
    await _pagePng(t, 2, 'preview-pdf-2');
    await _pagePng(t, 3, 'preview-pdf-3');
    await _pagePng(t, 5, 'preview-pdf-5');
    expect(t.takeException(), isNull);
  });

  testWidgets('switching to Word shows the same pages with the 5 steps as a table', (t) async {
    await _open(t, _quote());
    await t.tap(find.text('Word'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('6 pages · A4 · Word (.docx)'), findsOneWidget);
    expect(find.byType(Table), findsWidgets);
    for (var i = 1; i <= 5; i++) {
      expect(find.text('STEP $i'), findsOneWidget);
    }
    expect(find.text('Monitor Live Performance'), findsWidgets);
    await _pagePng(t, 3, 'preview-word-3');
    // and back
    await t.tap(find.text('PDF'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('STEP 1'), findsNothing);
  });

  testWidgets('with GST off the preview has no GST row', (t) async {
    await _open(t, _quote(gstOn: false));
    expect(find.textContaining('Composite GST'), findsNothing);
    expect(find.textContaining('excluding GST'), findsWidgets);
  });
}
