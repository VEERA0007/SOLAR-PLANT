import 'dart:math' as math;
import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../core/calc.dart';
import '../core/quotation.dart';
import 'quotation_content.dart';
import 'text_clean.dart';

const _navy = PdfColor.fromInt(0xFF0F2942); // text only
const _green = PdfColor.fromInt(0xFF000000 | kQuoteGreen); // every heading bar, table head and highlight row
const _gold = PdfColor.fromInt(0xFFFBBF24);
const _slate = PdfColor.fromInt(0xFF334155);
const _muted = PdfColor.fromInt(0xFF64748B);
const _light = PdfColor.fromInt(0xFFF1F5F9);
const _border = PdfColor.fromInt(0xFFCBD5E1);
const _grid = PdfColor.fromInt(0xFFE2E8F0);
const _ink = PdfColor.fromInt(0xFF1F2937);

pw.Font _ttf(Uint8List b) => pw.Font.ttf(ByteData.sublistView(b));

/// Builds the quotation PDF: the cover page, then the pages on the Gensolar letterhead (see quotation_content.dart for
/// what is on each page). The full quotation is 7 pages; with [short] (Quick Estimator) it is 5 pages, with the
/// "PROPOSAL" cover.
///
/// Every page is its own PDF page, with its blocks scaled down a little if a long name or address ever makes them
/// taller than the page, so a page never spills onto a second one.
Future<Uint8List> buildQuotationPdf(Quotation q, {required QuoteAssets assets, bool short = false}) async {
  final p = q.i;
  final headerImg = pw.MemoryImage(assets.header);
  final footerImg = pw.MemoryImage(assets.footer);
  final coverImg = pw.MemoryImage(assets.coverFor(short));
  final regular = _ttf(assets.fontRegular);
  final bold = _ttf(assets.fontBold);
  final sans = pw.Font.helvetica(); // the charts are drawn in Arial in the reference
  final sansBold = pw.Font.helveticaBold();
  final serif = _ttf(assets.serifRegular); // Times metrics, and it has the approximately sign
  final serifBold = _ttf(assets.serifBold);

  final doc = pw.Document(title: '${cleanText(q.title)} - Gensolar ${short ? 'proposal' : 'quotation'}', author: 'Gensolar', theme: pw.ThemeData.withFont(base: regular, bold: bold));

  final pageW = PdfPageFormat.a4.width;
  final pageH = PdfPageFormat.a4.height;

  // ---------- page 1: the cover picture with the project details written on it ----------
  doc.addPage(_coverPage(coverOf(q), coverImg, pageW, pageH));

  pw.Text t(String s, {double size = 9, pw.FontWeight? weight, PdfColor color = _slate, pw.TextAlign? align, double spacing = 1.0}) =>
      pw.Text(cleanTextWide(s), textAlign: align, style: pw.TextStyle(fontSize: size, fontWeight: weight, color: color, lineSpacing: spacing));

  pw.Widget cell(String s, {bool head = false, bool bold = false, PdfColor? color, pw.TextAlign? align, double minH = 0, PdfColor? fill, bool left = false}) => pw.Container(
        color: fill,
        constraints: minH > 0 ? pw.BoxConstraints(minHeight: minH) : null,
        alignment: minH > 0 ? pw.Alignment.centerLeft : null,
        padding: const pw.EdgeInsets.symmetric(horizontal: 3.6, vertical: 2.8),
        child: t(s, size: 8.5, weight: (head || bold || left) ? pw.FontWeight.bold : null, color: color ?? (left ? _navy : _slate), align: align),
      );

  pw.Widget kv(QKv b) => pw.Table(
        border: pw.TableBorder.all(color: _border, width: 0.5),
        columnWidths: const {0: pw.FlexColumnWidth(3), 1: pw.FlexColumnWidth(7)},
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
        children: [
          for (final r in b.rows) pw.TableRow(children: [cell(r.$1, left: true, fill: _light, minH: b.minRow), cell(r.$2, minH: b.minRow)]),
        ],
      );

  pw.Widget table(QTable b) => pw.Table(
        border: pw.TableBorder.all(color: _border, width: 0.5),
        columnWidths: {for (var i = 0; i < b.shares.length; i++) i: pw.FlexColumnWidth(b.shares[i])},
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: _green),
            children: [
              for (var c = 0; c < b.headers.length; c++)
                cell(b.headers[c], head: true, color: PdfColors.white, align: b.rightCols.contains(c) ? pw.TextAlign.right : null),
            ],
          ),
          for (var r = 0; r < b.rows.length; r++)
            pw.TableRow(
              decoration: b.barRow == r ? const pw.BoxDecoration(color: _green) : null,
              children: [
                for (var c = 0; c < b.rows[r].length; c++)
                  cell(
                    b.rows[r][c],
                    bold: b.boldRows.contains(r) || b.barRow == r,
                    color: b.barRow == r ? PdfColors.white : (b.boldRows.contains(r) ? _navy : null),
                    align: b.rightCols.contains(c) ? pw.TextAlign.right : null,
                  ),
              ],
            ),
        ],
      );

  // The marker of a list item: a green dot, dash or diamond, or a black round bullet.
  pw.Widget marker(QBullet style) {
    switch (style) {
      case QBullet.dot:
        return pw.Align(alignment: pw.Alignment.topLeft, child: pw.Padding(padding: const pw.EdgeInsets.only(top: 3.6), child: pw.Container(width: 3.6, height: 3.6, decoration: const pw.BoxDecoration(color: _green, shape: pw.BoxShape.circle))));
      case QBullet.disc:
        return pw.Align(alignment: pw.Alignment.topLeft, child: pw.Padding(padding: const pw.EdgeInsets.only(top: 3.3), child: pw.Container(width: 4.6, height: 4.6, decoration: const pw.BoxDecoration(color: _ink, shape: pw.BoxShape.circle))));
      case QBullet.diamond:
        return pw.Align(alignment: pw.Alignment.topLeft, child: pw.Padding(padding: const pw.EdgeInsets.only(top: 4.2), child: pw.Transform.rotate(angle: math.pi / 4, child: pw.Container(width: 3.4, height: 3.4, color: _green))));
      case QBullet.dash:
        return pw.Align(alignment: pw.Alignment.topLeft, child: pw.Text('-', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _green)));
    }
  }

  pw.Widget bullets(QBullets b) {
    final at = bulletAt(b.style, b.level);
    return pw.Padding(
      padding: pw.EdgeInsets.only(top: b.top, bottom: 3 + b.top),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        for (final s in b.items)
          pw.Padding(
            padding: pw.EdgeInsets.only(bottom: b.gap),
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.SizedBox(width: at.marker),
              pw.SizedBox(width: at.text - at.marker, child: marker(b.style)),
              pw.Expanded(child: t(s)),
            ]),
          ),
      ]),
    );
  }

  pw.Widget legend(PdfColor c, String name) => pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
        pw.Container(width: 7, height: 7, color: c),
        pw.SizedBox(width: 3),
        pw.Text(cleanText(name), style: pw.TextStyle(font: sans, fontSize: 7.4, color: _muted)),
      ]);

  pw.Widget bars(QBars b, double width) {
    final colA = b.scheme == QBarScheme.usageSolar ? const PdfColor.fromInt(0xFF94A3B8) : const PdfColor.fromInt(0xFF2563EB);
    final colB = b.scheme == QBarScheme.usageSolar ? const PdfColor.fromInt(0xFF16A34A) : const PdfColor.fromInt(0xFFF59E0B);
    final axis = chartAxis([...b.a, ...b.b].fold<double>(0, math.max));
    final n = b.labels.length;
    final isYears = n > 14;
    const chartH = 128.0, labelW = 36.0, xLabelH = 10.0;
    final plotW = width - labelW - 14;
    final slot = plotW / math.max(1, n);
    final bw = math.min(slot * 0.36, isYears ? 6.0 : 12.0);
    final ticks = [for (var i = 4; i >= 0; i--) groupIndian(axis.step * i)];

    double h(double v) => v <= 0 ? 0 : math.max(0.8, v / axis.top * chartH);
    // Plain widgets (grid lines, then the bars standing on the bottom line): no drawing callbacks to get upside down.
    final plot = pw.SizedBox(
      width: plotW,
      height: chartH,
      child: pw.Stack(children: [
        for (var i = 0; i <= 4; i++)
          pw.Positioned(left: 0, top: chartH * i / 4 - 0.25, child: pw.Container(width: plotW, height: 0.5, color: _grid)),
        pw.SizedBox(
          width: plotW,
          height: chartH,
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            for (var k = 0; k < n; k++)
              pw.SizedBox(
                width: slot,
                height: chartH,
                child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.center, crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                  pw.Container(width: bw, height: h(b.a[k]), color: colA),
                  pw.SizedBox(width: 1.5),
                  pw.Container(width: bw, height: h(b.b[k]), color: colB),
                ]),
              ),
          ]),
        ),
      ]),
    );

    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text(cleanText(b.title), style: pw.TextStyle(font: sansBold, fontSize: 8.8, color: _navy)),
      pw.SizedBox(height: 3),
      pw.Row(children: [legend(colA, b.aName), pw.SizedBox(width: 12), legend(colB, b.bName)]),
      pw.SizedBox(height: 4),
      pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(4, 6, 6, 4),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _border, width: 0.6)),
        child: pw.Column(children: [
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            // the number beside each grid line: the label column is 7 pt taller than the plot, so each label sits on its line
            pw.SizedBox(
              width: labelW,
              height: chartH + 7,
              child: pw.Column(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                for (final tk in ticks) pw.Padding(padding: const pw.EdgeInsets.only(right: 3), child: pw.Text(tk, style: pw.TextStyle(font: sans, fontSize: 6.4, color: _muted))),
              ]),
            ),
            pw.Padding(padding: const pw.EdgeInsets.only(top: 3.5), child: plot),
          ]),
          pw.SizedBox(height: 2),
          pw.Row(children: [
            pw.SizedBox(width: labelW),
            pw.SizedBox(
              width: plotW,
              height: xLabelH,
              child: pw.Row(children: [
                for (var k = 0; k < n; k++)
                  pw.Expanded(
                    child: pw.Center(
                      child: pw.Text(!isYears || k == 0 || (k + 1) % 5 == 0 ? cleanText(b.labels[k]) : '', style: pw.TextStyle(font: sans, fontSize: 6.6, color: _muted)),
                    ),
                  ),
              ]),
            ),
          ]),
        ]),
      ),
    ]);
  }

  // The Times-metric text of the energy page.
  pw.Widget serifText(QSerif b, double width) {
    final base = pw.TextStyle(font: b.bold ? serifBold : serif, fontSize: b.size, color: b.green ? _green : PdfColors.black, lineSpacing: 1.2);
    final text = pw.Text(cleanTextWide(b.text), textAlign: b.center ? pw.TextAlign.center : null, style: base);
    if (!b.bullet) return pw.Padding(padding: pw.EdgeInsets.only(left: b.left), child: text);
    return pw.Padding(
      padding: pw.EdgeInsets.only(left: b.left),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.SizedBox(width: 18, child: pw.Text('•', style: base)),
        pw.Expanded(child: text),
      ]),
    );
  }

  pw.Widget block(QBlock b, double width) {
    if (b is QBanner) {
      return pw.Container(
        padding: pw.EdgeInsets.fromLTRB(4, b.tagline.isEmpty ? 2 : 0.8, 4, 1),
        color: _green,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          if (b.tagline.isNotEmpty) pw.Text(cleanTextWide(b.tagline), style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: _gold)),
          pw.Text(cleanTextWide(b.title), style: pw.TextStyle(fontSize: 17.4, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
        ]),
      );
    }
    if (b is QHeading) {
      return pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 4),
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 3.6, vertical: 0.9),
          color: _green,
          child: pw.Text(cleanTextWide(b.text), style: pw.TextStyle(color: PdfColors.white, fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
        ),
      );
    }
    if (b is QSub) return pw.Padding(padding: const pw.EdgeInsets.only(left: 4, bottom: 3), child: t(b.text, weight: b.bold ? pw.FontWeight.bold : null, color: _green));
    if (b is QPara) {
      final weight = b.bold ? pw.FontWeight.bold : null;
      return pw.Padding(
        padding: pw.EdgeInsets.only(left: b.indent, bottom: 3.3),
        child: b.firstLine > 0
            // only the first line starts further right: an empty box of that width leads the text
            ? pw.RichText(
                text: pw.TextSpan(
                  style: pw.TextStyle(fontSize: 9, fontWeight: weight, color: _slate),
                  children: [
                    pw.WidgetSpan(child: pw.SizedBox(width: b.firstLine, height: 1)),
                    pw.TextSpan(text: cleanTextWide(b.text)),
                  ],
                ),
              )
            : t(b.text, weight: weight),
      );
    }
    if (b is QBullets) return bullets(b);
    if (b is QKv) return pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2), child: kv(b));
    if (b is QTable) return pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2), child: table(b));
    if (b is QBars) return bars(b, width);
    if (b is QImage) {
      final aspect = kQuoteImageAspect[b.name] ?? 4;
      return pw.Image(pw.MemoryImage(assets.imageNamed(b.name)), width: width, height: width / aspect, fit: pw.BoxFit.fill);
    }
    if (b is QSerif) return serifText(b, width);
    if (b is QInset) {
      final w = width - b.left - b.right;
      // Align lets the box be narrower than the tight width the page column hands down
      return pw.Align(alignment: pw.Alignment.topLeft, child: pw.Padding(padding: pw.EdgeInsets.only(left: b.left), child: pw.SizedBox(width: w, child: block(b.child, w))));
    }
    if (b is QGap) return pw.SizedBox(height: b.pt);
    return pw.SizedBox();
  }

  final pages = quotationPages(q, short: short);
  final total = pages.length + 1; // the cover is page 1

  // Fixed box for each letterhead image: an Image with only a fit mode takes all the height it is offered.
  final hs = _pngSize(assets.header) ?? (2067, 170);
  final fs = _pngSize(assets.footer) ?? (2067, 371);
  final headerH = pageW * hs.$2 / hs.$1;
  final footerH = pageW * fs.$2 / fs.$1;

  for (var i = 0; i < pages.length; i++) {
    final page = pages[i];
    final number = i + 2;
    final contentW = pageW - 2 * page.sideGap;
    doc.addPage(pw.Page(
      // zero margin: the letterhead images run edge to edge, the body is padded block by block
      pageTheme: pw.PageTheme(pageFormat: PdfPageFormat.a4, margin: pw.EdgeInsets.zero, theme: pw.ThemeData.withFont(base: regular, bold: bold)),
      build: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Image(headerImg, width: pageW, height: headerH, fit: pw.BoxFit.fill),
        pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(kQuoteSideGap, 4, kQuoteSideGap, 6),
          child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
            pw.RichText(
              text: pw.TextSpan(
                style: const pw.TextStyle(fontSize: 7.5, color: _muted),
                children: [
                  pw.TextSpan(text: cleanText('${p.quoteNumber.isEmpty ? '' : 'Ref: ${p.quoteNumber}  |  '}Page ')),
                  pw.TextSpan(text: '$number', style: const pw.TextStyle(fontSize: 9, color: _navy)),
                  const pw.TextSpan(text: ' of '),
                  pw.TextSpan(text: '$total', style: const pw.TextStyle(fontSize: 9, color: _navy)),
                ],
              ),
            ),
          ]),
        ),
        pw.Expanded(
          child: pw.FittedBox(
            fit: pw.BoxFit.scaleDown,
            alignment: pw.Alignment.topLeft,
            child: pw.SizedBox(
              width: pageW,
              child: pw.Padding(
                padding: pw.EdgeInsets.fromLTRB(page.sideGap, 7.5, page.sideGap, 0),
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  for (final b in page.blocks) pw.SizedBox(width: contentW, child: block(b, contentW)),
                ]),
              ),
            ),
          ),
        ),
        pw.SizedBox(height: 6),
        pw.Image(footerImg, width: pageW, height: footerH, fit: pw.BoxFit.fill),
      ]),
    ));
  }

  return doc.save();
}

pw.Page _coverPage(QuoteCover c, pw.MemoryImage img, double pageW, double pageH) {
  const k = 595.28 / kCoverPx; // points per pixel of the cover picture
  final mono = pw.Font.courierBold();
  pw.TextStyle mst(double size) => pw.TextStyle(font: mono, fontSize: size, color: PdfColors.black);

  return pw.Page(
    pageTheme: pw.PageTheme(pageFormat: PdfPageFormat.a4, margin: pw.EdgeInsets.zero),
    build: (ctx) => pw.Stack(children: [
      pw.SizedBox(width: pageW, height: pageH, child: pw.Image(img, fit: pw.BoxFit.fill)),
      for (var i = 0; i < c.rows.length; i++) ...[
        pw.Positioned(left: kCoverLabelX * k, top: kCoverRowY[i] * k, child: pw.Text(c.rows[i].$1, style: mst(12))),
        pw.Positioned(
          left: kCoverValueX * k,
          top: kCoverRowY[i] * k,
          child: () {
            final f = coverFit(': ${cleanText(c.rows[i].$2)}');
            return pw.Text(f.text, style: mst(f.size));
          }(),
        ),
      ],
      pw.Positioned(
        left: kCoverValueX * k,
        top: kCoverAddressY * k,
        child: pw.SizedBox(
          width: kCoverValueW * k - 10,
          child: pw.Text(': ${cleanText(c.address)}', maxLines: 3, style: const pw.TextStyle(fontSize: 12, lineSpacing: 2.5, color: PdfColors.black)),
        ),
      ),
      pw.Positioned(
        left: kCoverDateX * k,
        top: kCoverDateY * k,
        child: pw.SizedBox(
          width: kCoverDateW * k,
          child: pw.Text(c.date, textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
        ),
      ),
    ]),
  );
}

/// Reads the width and height of a PNG without decoding it (null for other formats).
(int, int)? _pngSize(Uint8List b) {
  if (b.length < 24 || b[0] != 0x89 || b[1] != 0x50 || b[2] != 0x4E || b[3] != 0x47) return null;
  int u32(int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
  final w = u32(16), h = u32(20);
  return (w > 0 && h > 0) ? (w, h) : null;
}
