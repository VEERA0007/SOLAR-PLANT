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
const _mint = PdfColor.fromInt(0xFFE6F2EE);
const _gold = PdfColor.fromInt(0xFFFBBF24);
const _slate = PdfColor.fromInt(0xFF334155);
const _muted = PdfColor.fromInt(0xFF64748B);
const _light = PdfColor.fromInt(0xFFF1F5F9);
const _border = PdfColor.fromInt(0xFFCBD5E1);
const _grid = PdfColor.fromInt(0xFFE2E8F0);

const double _sideGap = 28; // space left and right of the text on the letterhead pages

/// Builds the quotation: the cover page, then 5 pages on the Gensolar letterhead (see quotation_content.dart for what is
/// on each page). [header] and [footer] are the letterhead images, [cover] is the A4 cover picture.
Future<Uint8List> buildQuotationPdf(Quotation q, {required Uint8List header, required Uint8List footer, required Uint8List cover}) async {
  final p = q.i;
  final headerImg = pw.MemoryImage(header);
  final footerImg = pw.MemoryImage(footer);
  final coverImg = pw.MemoryImage(cover);

  final doc = pw.Document(title: '${cleanText(q.title)} - Gensolar quotation', author: 'Gensolar');

  final pageW = PdfPageFormat.a4.width;
  final pageH = PdfPageFormat.a4.height;
  final contentW = pageW - 2 * _sideGap;

  // ---------- page 1: the cover picture with the project details written on it ----------
  doc.addPage(_coverPage(coverOf(q), coverImg, pageW, pageH));

  // ---------- pages 2 to 6 ----------
  pw.Text t(String s, {double size = 8.7, pw.FontWeight? weight, PdfColor color = _slate, pw.TextAlign? align, double spacing = 1.6}) =>
      pw.Text(cleanText(s), textAlign: align, style: pw.TextStyle(fontSize: size, fontWeight: weight, color: color, lineSpacing: spacing));

  pw.Widget cell(String s, {bool head = false, bool bold = false, PdfColor? color, pw.TextAlign? align, double minH = 0, PdfColor? fill, bool left = false}) => pw.Container(
        color: fill,
        constraints: minH > 0 ? pw.BoxConstraints(minHeight: minH) : null,
        alignment: minH > 0 ? pw.Alignment.centerLeft : null,
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4.2),
        child: t(s, size: 8.4, weight: (head || bold || left) ? pw.FontWeight.bold : null, color: color ?? (left ? _navy : _slate), align: align, spacing: 1),
      );

  pw.Widget kv(QKv b) => pw.Table(
        border: pw.TableBorder.all(color: _border, width: 0.6),
        columnWidths: const {0: pw.FlexColumnWidth(2.3), 1: pw.FlexColumnWidth(5)},
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
        children: [
          for (final r in b.rows) pw.TableRow(children: [cell(r.$1, left: true, fill: _light, minH: b.minRow), cell(r.$2, minH: b.minRow)]),
        ],
      );

  pw.Widget table(QTable b) => pw.Table(
        border: pw.TableBorder.all(color: _border, width: 0.6),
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

  pw.Widget bullets(List<String> items) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        for (final s in items)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 3.6),
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Padding(padding: const pw.EdgeInsets.only(top: 3.2, right: 6, left: 2), child: pw.Container(width: 3.2, height: 3.2, color: _green)),
              pw.Expanded(child: t(s)),
            ]),
          ),
      ]);

  pw.Widget legend(PdfColor c, String name) => pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
        pw.Container(width: 7, height: 7, color: c),
        pw.SizedBox(width: 3),
        pw.Text(cleanText(name), style: const pw.TextStyle(fontSize: 7.4, color: _muted)),
      ]);

  pw.Widget bars(QBars b) {
    final colA = b.scheme == QBarScheme.usageSolar ? const PdfColor.fromInt(0xFF94A3B8) : const PdfColor.fromInt(0xFF2563EB);
    final colB = b.scheme == QBarScheme.usageSolar ? const PdfColor.fromInt(0xFF16A34A) : const PdfColor.fromInt(0xFFF59E0B);
    final axis = chartAxis([...b.a, ...b.b].fold<double>(0, math.max));
    final n = b.labels.length;
    final isYears = n > 14;
    const chartH = 128.0, labelW = 36.0, xLabelH = 10.0;
    final plotW = contentW - labelW - 14;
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
      pw.Text(cleanText(b.title), style: pw.TextStyle(fontSize: 8.8, fontWeight: pw.FontWeight.bold, color: _navy)),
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
                for (final tk in ticks) pw.Padding(padding: const pw.EdgeInsets.only(right: 3), child: pw.Text(tk, style: const pw.TextStyle(fontSize: 6.4, color: _muted))),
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
                      child: pw.Text(!isYears || k == 0 || (k + 1) % 5 == 0 ? cleanText(b.labels[k]) : '', style: const pw.TextStyle(fontSize: 6.6, color: _muted)),
                    ),
                  ),
              ]),
            ),
          ]),
        ]),
      ),
    ]);
  }

  // The steps to go solar: numbered circles on a line, each with its title and one line of detail.
  pw.Widget steps(QSteps b) {
    final n = b.steps.length;
    final w = contentW - 20; // inside the padding
    final slot = w / n;
    return pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(10, 10, 10, 9),
      decoration: pw.BoxDecoration(color: _mint, border: pw.Border.all(color: _green, width: 0.6), borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6))),
      child: pw.Column(children: [
        pw.SizedBox(
          width: w,
          height: 24,
          child: pw.Stack(children: [
            pw.Positioned(left: slot / 2, top: 11.4, child: pw.Container(width: w - slot, height: 1.2, color: _green)),
            pw.Row(children: [
              for (var i = 0; i < n; i++)
                pw.SizedBox(
                  width: slot,
                  height: 24,
                  child: pw.Center(
                    child: pw.Container(
                      width: 24,
                      height: 24,
                      alignment: pw.Alignment.center,
                      decoration: pw.BoxDecoration(color: _green, shape: pw.BoxShape.circle, border: pw.Border.all(color: PdfColors.white, width: 1.6)),
                      child: pw.Text('${i + 1}', style: pw.TextStyle(color: PdfColors.white, fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
        pw.SizedBox(height: 5),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          for (final st in b.steps)
            pw.SizedBox(
              width: slot,
              child: pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 3),
                child: pw.Column(children: [
                  t(st.$1, size: 7.9, weight: pw.FontWeight.bold, color: _green, align: pw.TextAlign.center, spacing: 1),
                  pw.SizedBox(height: 2.4),
                  t(st.$2, size: 6.9, align: pw.TextAlign.center, spacing: 1.2),
                ]),
              ),
            ),
        ]),
      ]),
    );
  }

  pw.Widget block(QBlock b) {
    if (b is QBanner) {
      return pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(14, 10, 14, 11),
        decoration: const pw.BoxDecoration(color: _green, borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(cleanText(b.tagline), style: pw.TextStyle(fontSize: 7.6, fontWeight: pw.FontWeight.bold, color: _gold)),
          pw.SizedBox(height: 5),
          pw.Text(cleanText(b.title), style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
        ]),
      );
    }
    if (b is QHeading) {
      return pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 4),
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          color: _green,
          child: pw.Text(cleanText(b.text), style: pw.TextStyle(color: PdfColors.white, fontSize: 9.4, fontWeight: pw.FontWeight.bold)),
        ),
      );
    }
    if (b is QSub) return pw.Padding(padding: const pw.EdgeInsets.only(top: 5, bottom: 3), child: t(b.text, size: 9.2, weight: pw.FontWeight.bold, color: _green));
    if (b is QPara) return pw.Padding(padding: const pw.EdgeInsets.only(bottom: 4), child: t(b.text, weight: b.bold ? pw.FontWeight.bold : null));
    if (b is QBullets) return bullets(b.items);
    if (b is QKv) return pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2), child: kv(b));
    if (b is QTable) return pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2), child: table(b));
    if (b is QSteps) return pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2), child: steps(b));
    if (b is QBars) return bars(b);
    if (b is QGap) return pw.SizedBox(height: b.pt);
    return pw.SizedBox();
  }

  final body = <pw.Widget>[];
  final pages = quotationPages(q);
  for (var i = 0; i < pages.length; i++) {
    if (i > 0) body.add(pw.NewPage());
    for (final b in pages[i]) {
      body.add(pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: _sideGap), child: pw.SizedBox(width: contentW, child: block(b))));
    }
  }

  // Fixed box for each letterhead image: an Image with only a fit mode takes all the height it is offered.
  final hs = _pngSize(header) ?? (2067, 170);
  final fs = _pngSize(footer) ?? (2067, 371);
  final headerH = pageW * hs.$2 / hs.$1;
  final footerH = pageW * fs.$2 / fs.$1;
  final lastPage = pages.length + 1; // the cover is page 1

  doc.addPage(pw.MultiPage(
    // zero margin: the letterhead images run edge to edge, the body is padded block by block
    pageTheme: pw.PageTheme(pageFormat: PdfPageFormat.a4, margin: pw.EdgeInsets.zero),
    header: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Image(headerImg, width: pageW, height: headerH, fit: pw.BoxFit.fill),
      pw.Padding(
        padding: const pw.EdgeInsets.fromLTRB(_sideGap, 4, _sideGap, 6),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
          pw.Text(
            cleanText('${p.quoteNumber.isEmpty ? '' : 'Ref: ${p.quoteNumber}  |  '}Page ${ctx.pageNumber} of $lastPage'),
            style: const pw.TextStyle(fontSize: 7.6, color: _muted),
          ),
        ]),
      ),
    ]),
    footer: (ctx) => pw.Column(mainAxisSize: pw.MainAxisSize.min, crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.SizedBox(height: 6),
      pw.Image(footerImg, width: pageW, height: footerH, fit: pw.BoxFit.fill),
    ]),
    build: (ctx) => body,
  ));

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
