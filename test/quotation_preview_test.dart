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
  // the font of the quotation (the same letter widths as Calibri)
  final carlito = FontLoader('Carlito');
  for (final f in ['Regular', 'Bold']) {
    carlito.addFont(Future.value(ByteData.view(Uint8List.fromList(File('assets/fonts/Carlito-$f.ttf').readAsBytesSync()).buffer)));
  }
  await carlito.load();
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

Future<void> _open(WidgetTester t, Quotation q, {bool short = false}) async {
  C.apply(false);
  t.view.physicalSize = const Size(700, 9000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(false), home: QuotationPreviewPage(quotation: q, short: short)));
  // let the letterhead and the quotation pictures decode
  await t.runAsync(() async {
    final ctx = t.element(find.byType(QuotationPreviewPage));
    for (final a in ['gensolar-cover.jpg', 'gensolar-cover-proposal.jpg', 'gensolar-lh-header.png', 'gensolar-lh-footer.png', 'quote-steps.jpg', 'quote-payment-steps.jpg']) {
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

  testWidgets('the preview shows all 7 pages, every heading on the one green, and the two pictures', (t) async {
    await _open(t, _quote());
    for (var i = 1; i <= 7; i++) {
      expect(find.byKey(ValueKey('preview-page-$i')), findsOneWidget, reason: 'page $i');
    }
    expect(find.text('Page 7 of 7'), findsOneWidget);
    expect(find.text('7 pages · A4 · PDF'), findsOneWidget);
    // cover text from the quotation
    expect(find.textContaining('RAVI KUMAR'), findsWidgets);
    // every section heading is on the same green
    final headings = find.byKey(const ValueKey('preview-heading'));
    expect(headings, findsWidgets);
    for (final e in headings.evaluate()) {
      final c = e.widget as Container;
      expect((c.decoration as BoxDecoration).color, const Color(0xFF0E745C));
    }
    // the steps picture (page 3) and the payment chevrons (page 5)
    expect(find.byKey(const ValueKey('preview-image-steps')), findsOneWidget);
    expect(find.byKey(const ValueKey('preview-image-payment')), findsOneWidget);
    expect(find.text('DETAILED PROJECT REPORT'), findsOneWidget);
    expect(find.text('Estimated Energy Generation'), findsOneWidget);
    for (var i = 1; i <= 7; i++) {
      await _pagePng(t, i, 'preview-pdf-$i');
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('the short proposal shows 5 pages with PROPOSAL instead of the DPR wording', (t) async {
    await _open(t, _quote(), short: true);
    for (var i = 1; i <= 5; i++) {
      expect(find.byKey(ValueKey('preview-page-$i')), findsOneWidget, reason: 'page $i');
    }
    expect(find.byKey(const ValueKey('preview-page-6')), findsNothing);
    expect(find.text('Page 5 of 5'), findsOneWidget);
    expect(find.text('5 pages · A4 · PDF'), findsOneWidget);
    expect(find.text('PROPOSAL'), findsOneWidget);
    expect(find.text('DETAILED PROJECT REPORT'), findsNothing);
    expect(find.textContaining('25 YEARS OF GENESIS'), findsNothing);
    expect(find.textContaining('ANNEXURE'), findsNothing);
    expect(find.text('COMMERCIAL PRICE SCHEDULE (INR)'), findsOneWidget);
    expect(find.byKey(const ValueKey('preview-image-steps')), findsNothing);
    for (var i = 1; i <= 5; i++) {
      await _pagePng(t, i, 'preview-short-$i');
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('switching to Word shows the same pages', (t) async {
    await _open(t, _quote());
    await t.tap(find.text('Word'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('7 pages · A4 · Word (.docx)'), findsOneWidget);
    expect(find.byType(Table), findsWidgets);
    expect(find.byKey(const ValueKey('preview-image-steps')), findsOneWidget);
    // and back
    await t.tap(find.text('PDF'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('7 pages · A4 · PDF'), findsOneWidget);
  });

  testWidgets('with GST off the preview has no GST row', (t) async {
    await _open(t, _quote(gstOn: false));
    expect(find.textContaining('Composite GST'), findsNothing);
    expect(find.textContaining('excluding GST'), findsWidgets);
  });
}
