import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/calc.dart';
import '../core/quotation.dart';
import '../export/quotation_content.dart';
import 'theme.dart';

/// Preview of the quotation before it is downloaded: the 7 pages of the PDF, or of the Word file (the 5 pages of the short
/// proposal of the Quick Estimator with [short]).
///
/// The pages are drawn from the same blocks ([coverOf] and [quotationPages]) that the PDF and Word writers use,
/// on an A4 sheet of 595 x 842 points, so the words, numbers, colours and the order are what the files carry.
/// Fine spacing can differ a little from what a PDF viewer or Word shows.
Future<void> showQuotationPreview(BuildContext context, Quotation q, {bool word = false, bool short = false}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => QuotationPreviewPage(quotation: q, initialWord: word, short: short)));

const double _pageW = 595.28, _pageH = 841.89;
/// The font of the reference quotation is Calibri; Carlito has the same letter widths.
const String _font = 'Carlito';

const _green = Color(0xFF000000 | kQuoteGreen);
const _navy = Color(0xFF0F2942);
const _gold = Color(0xFFFBBF24);
const _slate = Color(0xFF334155);
const _muted = Color(0xFF64748B);
const _light = Color(0xFFF1F5F9);
const _border = Color(0xFFCBD5E1);
const _grid = Color(0xFFE2E8F0);

class QuotationPreviewPage extends StatefulWidget {
  final Quotation quotation;
  final bool initialWord;
  final bool short;
  const QuotationPreviewPage({super.key, required this.quotation, this.initialWord = false, this.short = false});
  @override
  State<QuotationPreviewPage> createState() => _QuotationPreviewPageState();
}

class _QuotationPreviewPageState extends State<QuotationPreviewPage> {
  late bool word = widget.initialWord;

  @override
  Widget build(BuildContext context) {
    final q = widget.quotation;
    final pages = quotationPages(q, short: widget.short);
    final total = pages.length + 1;
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(
        backgroundColor: C.bg,
        foregroundColor: C.text,
        elevation: 0,
        title: const Text('Preview', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              key: const ValueKey('preview-mode'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.picture_as_pdf_outlined, size: 18), label: Text('PDF')),
                ButtonSegment(value: true, icon: Icon(Icons.article_outlined, size: 18), label: Text('Word')),
              ],
              selected: {word},
              onSelectionChanged: (v) => setState(() => word = v.first),
            ),
          ),
        ),
        Text(
          '$total pages · A4 · ${word ? 'Word (.docx)' : 'PDF'}',
          style: TextStyle(color: C.mute, fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: ListView(
            key: ValueKey('preview-list-$word'),
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
            children: [
              _Paper(number: 1, total: total, child: _Cover(cover: coverOf(q), short: widget.short)),
              for (var i = 0; i < pages.length; i++)
                _Paper(number: i + 2, total: total, child: _LetterheadPage(quotation: q, number: i + 2, total: total, page: pages[i], word: word)),
            ],
          ),
        ),
      ]),
    );
  }
}

/// One A4 sheet: the page is laid out at 595 x 842 and scaled to the width of the screen.
class _Paper extends StatelessWidget {
  final int number, total;
  final Widget child;
  const _Paper({required this.number, required this.total, required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(children: [
            AspectRatio(
              aspectRatio: _pageW / _pageH,
              child: RepaintBoundary(
                key: ValueKey('preview-page-$number'),
                child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 10, offset: Offset(0, 3))],
                ),
                child: ClipRect(
                  child: FittedBox(
                    fit: BoxFit.fill,
                    child: SizedBox(width: _pageW, height: _pageH, child: DefaultTextStyle(style: const TextStyle(fontFamily: _font, color: _slate, fontSize: 9, decoration: TextDecoration.none), child: child)),
                  ),
                ),
              ),
              ),
            ),
            const SizedBox(height: 6),
            Text('Page $number of $total', style: TextStyle(color: C.mute, fontSize: 11.5)),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- cover

class _Cover extends StatelessWidget {
  final QuoteCover cover;
  final bool short;
  const _Cover({required this.cover, required this.short});

  @override
  Widget build(BuildContext context) {
    const k = _pageW / kCoverPx; // points per pixel of the cover picture
    TextStyle mono(double size) => TextStyle(fontFamily: 'Courier New', fontFamilyFallback: const ['Courier', 'monospace'], fontWeight: FontWeight.w800, fontSize: size, height: 1, color: Colors.black);
    return Stack(children: [
      Positioned.fill(child: Image.asset(short ? 'assets/images/gensolar-cover-proposal.jpg' : 'assets/images/gensolar-cover.jpg', fit: BoxFit.fill, errorBuilder: (_, __, ___) => const ColoredBox(color: _green))),
      for (var i = 0; i < cover.rows.length; i++) ...[
        Positioned(left: kCoverLabelX * k, top: kCoverRowY[i] * k, child: Text(cover.rows[i].$1, style: mono(12))),
        Positioned(
          left: kCoverValueX * k,
          top: kCoverRowY[i] * k,
          child: () {
            final f = coverFit(': ${cover.rows[i].$2}');
            return Text(f.text, style: mono(f.size));
          }(),
        ),
      ],
      Positioned(
        left: kCoverValueX * k,
        top: kCoverAddressY * k,
        width: kCoverValueW * k - 10,
        child: Text(': ${cover.address}', maxLines: 3, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 12, height: 1.25, color: Colors.black)),
      ),
      Positioned(
        left: kCoverDateX * k,
        top: kCoverDateY * k,
        width: kCoverDateW * k,
        child: Text(cover.date, textAlign: TextAlign.right, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- the pages after the cover

class _LetterheadPage extends StatelessWidget {
  final Quotation quotation;
  final int number, total;
  final QuotePage page;
  final bool word;
  const _LetterheadPage({required this.quotation, required this.number, required this.total, required this.page, required this.word});

  @override
  Widget build(BuildContext context) {
    final ref = quotation.i.quoteNumber;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Image.asset('assets/images/gensolar-lh-header.png', width: _pageW, fit: BoxFit.fitWidth, errorBuilder: (_, __, ___) => const SizedBox(height: 49)),
      Padding(
        padding: const EdgeInsets.fromLTRB(kQuoteSideGap, 4, kQuoteSideGap, 6),
        child: Text(
          '${ref.isEmpty ? '' : 'Ref: $ref  |  '}Page $number of $total',
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 7.5, color: _muted),
        ),
      ),
      Expanded(
        child: ClipRect(
          // a page whose words run a little longer on this screen is shrunk to fit, never cut off
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: _pageW,
              child: Padding(
                padding: EdgeInsets.fromLTRB(page.sideGap, 7.5, page.sideGap, 0),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final b in page.blocks) _block(b, word, _pageW - 2 * page.sideGap)]),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Image.asset('assets/images/gensolar-lh-footer.png', width: _pageW, fit: BoxFit.fitWidth, errorBuilder: (_, __, ___) => const SizedBox(height: 107)),
    ]);
  }
}

Widget _t(String s, {double size = 9, FontWeight? weight, Color color = _slate, TextAlign? align, double height = 1.2}) =>
    Text(s, textAlign: align, style: TextStyle(fontSize: size, fontWeight: weight, color: color, height: height));

Widget _block(QBlock b, bool word, double width) {
  if (b is QBanner) {
    return Container(
      padding: EdgeInsets.fromLTRB(4, b.tagline.isEmpty ? 2 : 0.8, 4, 1),
      color: _green,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (b.tagline.isNotEmpty) _t(b.tagline, size: 7.5, weight: FontWeight.bold, color: _gold),
        _t(b.title, size: 17.4, weight: FontWeight.bold, color: Colors.white, height: 1.15),
      ]),
    );
  }
  if (b is QHeading) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Container(
        key: const ValueKey('preview-heading'),
        padding: const EdgeInsets.symmetric(horizontal: 3.6, vertical: 0.9),
        decoration: const BoxDecoration(color: _green),
        child: _t(b.text, size: 9.5, weight: FontWeight.bold, color: Colors.white, height: 1.2),
      ),
    );
  }
  if (b is QSub) return Padding(padding: const EdgeInsets.only(left: 4, bottom: 3), child: _t(b.text, weight: b.bold ? FontWeight.bold : null, color: _green));
  if (b is QPara) {
    final style = TextStyle(fontFamily: 'Carlito', fontSize: 9, height: 1.2, color: _slate, fontWeight: b.bold ? FontWeight.bold : null);
    return Padding(
      padding: EdgeInsets.only(left: b.indent, bottom: 3.3),
      child: b.firstLine > 0
          ? Text.rich(TextSpan(style: style, children: [WidgetSpan(child: SizedBox(width: b.firstLine, height: 1)), TextSpan(text: b.text)]))
          : _t(b.text, weight: b.bold ? FontWeight.bold : null),
    );
  }
  if (b is QBullets) return _bullets(b);
  if (b is QKv) return Padding(padding: const EdgeInsets.only(bottom: 2), child: _kv(b));
  if (b is QTable) return Padding(padding: const EdgeInsets.only(bottom: 2), child: _table(b));
  if (b is QBars) return _bars(b, width);
  if (b is QImage) {
    return Image.asset(
      kQuoteImageAsset[b.name] ?? '',
      key: ValueKey('preview-image-${b.name}'),
      width: width,
      height: width / (kQuoteImageAspect[b.name] ?? 4),
      fit: BoxFit.fill,
      errorBuilder: (_, __, ___) => SizedBox(width: width, height: width / (kQuoteImageAspect[b.name] ?? 4), child: const ColoredBox(color: _light)),
    );
  }
  if (b is QSerif) {
    final style = TextStyle(fontFamily: 'Times New Roman', fontFamilyFallback: const ['Times', 'Liberation Serif', 'serif'], fontSize: b.size, fontWeight: b.bold ? FontWeight.bold : null, color: b.green ? _green : Colors.black, height: 1.2);
    final text = Text(b.text, textAlign: b.center ? TextAlign.center : null, style: style);
    return Padding(
      padding: EdgeInsets.only(left: b.left),
      child: b.bullet ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 18, child: Text('•', style: style)), Expanded(child: text)]) : text,
    );
  }
  if (b is QInset) return Padding(padding: EdgeInsets.only(left: b.left, right: b.right), child: _block(b.child, word, width - b.left - b.right));
  if (b is QGap) return SizedBox(height: b.pt);
  return const SizedBox.shrink();
}

Widget _marker(QBullet style) {
  switch (style) {
    case QBullet.dot:
      return Align(alignment: Alignment.topLeft, child: Padding(padding: const EdgeInsets.only(top: 3.6), child: Container(width: 3.6, height: 3.6, decoration: const BoxDecoration(color: _green, shape: BoxShape.circle))));
    case QBullet.disc:
      return Align(alignment: Alignment.topLeft, child: Padding(padding: const EdgeInsets.only(top: 3.3), child: Container(width: 4.6, height: 4.6, decoration: const BoxDecoration(color: Color(0xFF1F2937), shape: BoxShape.circle))));
    case QBullet.diamond:
      return Align(alignment: Alignment.topLeft, child: Padding(padding: const EdgeInsets.only(top: 4.2), child: Transform.rotate(angle: math.pi / 4, child: Container(width: 3.4, height: 3.4, color: _green))));
    case QBullet.dash:
      return Align(alignment: Alignment.topLeft, child: _t('-', weight: FontWeight.bold, color: _green));
  }
}

Widget _bullets(QBullets b) {
  final at = bulletAt(b.style, b.level);
  return Padding(
    padding: EdgeInsets.only(top: b.top, bottom: 3 + b.top),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final s in b.items)
        Padding(
          padding: EdgeInsets.only(bottom: b.gap),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: at.marker),
            SizedBox(width: at.text - at.marker, child: _marker(b.style)),
            Expanded(child: _t(s)),
          ]),
        ),
    ]),
  );
}

Widget _cell(String s, {bool head = false, bool bold = false, Color? color, TextAlign? align, double minH = 0, Color? fill, bool left = false}) => Container(
      color: fill,
      constraints: minH > 0 ? BoxConstraints(minHeight: minH) : null,
      alignment: minH > 0 ? Alignment.centerLeft : null,
      padding: const EdgeInsets.symmetric(horizontal: 3.6, vertical: 2.8),
      child: _t(s, size: 8.5, weight: (head || bold || left) ? FontWeight.bold : null, color: color ?? (left ? _navy : _slate), align: align),
    );

Widget _kv(QKv b) => Table(
      border: TableBorder.all(color: _border, width: .5),
      columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(7)},
      defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
      children: [
        for (final r in b.rows) TableRow(children: [_cell(r.$1, left: true, fill: _light, minH: b.minRow), _cell(r.$2, minH: b.minRow)]),
      ],
    );

Widget _table(QTable b) => Table(
      border: TableBorder.all(color: _border, width: .5),
      columnWidths: {for (var i = 0; i < b.shares.length; i++) i: FlexColumnWidth(b.shares[i])},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: const BoxDecoration(color: _green),
          children: [
            for (var c = 0; c < b.headers.length; c++) _cell(b.headers[c], head: true, color: Colors.white, align: b.rightCols.contains(c) ? TextAlign.right : null),
          ],
        ),
        for (var r = 0; r < b.rows.length; r++)
          TableRow(
            decoration: b.barRow == r ? const BoxDecoration(color: _green) : null,
            children: [
              for (var c = 0; c < b.rows[r].length; c++)
                _cell(
                  b.rows[r][c],
                  bold: b.boldRows.contains(r) || b.barRow == r,
                  color: b.barRow == r ? Colors.white : (b.boldRows.contains(r) ? _navy : null),
                  align: b.rightCols.contains(c) ? TextAlign.right : null,
                ),
            ],
          ),
      ],
    );

// ---- charts

Widget _legend(Color c, String name) => Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 7, height: 7, color: c),
      const SizedBox(width: 3),
      Text(name, style: const TextStyle(fontSize: 7.4, color: _muted)),
    ]);

Widget _bars(QBars b, double width) {
  final colA = b.scheme == QBarScheme.usageSolar ? const Color(0xFF94A3B8) : const Color(0xFF2563EB);
  final colB = b.scheme == QBarScheme.usageSolar ? const Color(0xFF16A34A) : const Color(0xFFF59E0B);
  final axis = chartAxis([...b.a, ...b.b].fold<double>(0, math.max));
  final n = b.labels.length;
  final isYears = n > 14;
  const chartH = 128.0, labelW = 36.0, xLabelH = 10.0;
  final plotW = width - labelW - 14;
  final slot = plotW / math.max(1, n);
  final bw = math.min(slot * 0.36, isYears ? 6.0 : 12.0);
  final ticks = [for (var i = 4; i >= 0; i--) groupIndian(axis.step * i)];
  double h(double v) => v <= 0 ? 0 : math.max(0.8, v / axis.top * chartH);

  final plot = SizedBox(
    width: plotW,
    height: chartH,
    child: Stack(children: [
      for (var i = 0; i <= 4; i++) Positioned(left: 0, right: 0, top: chartH * i / 4 - 0.25, child: Container(height: .5, color: _grid)),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var k = 0; k < n; k++)
          Expanded(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Container(width: bw, height: h(b.a[k]), color: colA),
              const SizedBox(width: 1.5),
              Container(width: bw, height: h(b.b[k]), color: colB),
            ]),
          ),
      ]),
    ]),
  );

  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(b.title, style: const TextStyle(fontSize: 8.8, fontWeight: FontWeight.bold, color: _navy)),
    const SizedBox(height: 3),
    Row(children: [_legend(colA, b.aName), const SizedBox(width: 12), _legend(colB, b.bName)]),
    const SizedBox(height: 4),
    Container(
      padding: const EdgeInsets.fromLTRB(4, 6, 6, 4),
      decoration: BoxDecoration(border: Border.all(color: _border, width: .6)),
      child: Column(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: labelW,
            height: chartH + 7,
            child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final tk in ticks) Padding(padding: const EdgeInsets.only(right: 3), child: Text(tk, style: const TextStyle(fontSize: 6.4, color: _muted, height: 1))),
            ]),
          ),
          Padding(padding: const EdgeInsets.only(top: 3.5), child: plot),
        ]),
        const SizedBox(height: 2),
        Row(children: [
          const SizedBox(width: labelW),
          SizedBox(
            width: plotW,
            height: xLabelH,
            child: Row(children: [
              for (var k = 0; k < n; k++)
                Expanded(
                  child: Center(
                    child: Text(
                      !isYears || k == 0 || (k + 1) % 5 == 0 ? b.labels[k] : '',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: const TextStyle(fontSize: 6.6, color: _muted, height: 1),
                    ),
                  ),
                ),
            ]),
          ),
        ]),
      ]),
    ),
  ]);
}
