import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/calc.dart';
import '../core/quotation.dart';
import '../export/quotation_content.dart';
import 'theme.dart';

/// Preview of the quotation before it is downloaded: the 6 pages of the PDF, or of the Word file.
///
/// The pages are drawn from the same blocks ([coverOf] and [quotationPages]) that the PDF and Word writers use,
/// on an A4 sheet of 595 x 842 points, so the words, numbers, colours and the order are what the files carry.
/// Fine spacing can differ a little from what a PDF viewer or Word shows.
Future<void> showQuotationPreview(BuildContext context, Quotation q, {bool word = false}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => QuotationPreviewPage(quotation: q, initialWord: word)));

const double _pageW = 595.28, _pageH = 841.89, _sideGap = 28;
const double _contentW = _pageW - 2 * _sideGap;

const _green = Color(0xFF000000 | kQuoteGreen);
const _mint = Color(0xFFE6F2EE);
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
  const QuotationPreviewPage({super.key, required this.quotation, this.initialWord = false});
  @override
  State<QuotationPreviewPage> createState() => _QuotationPreviewPageState();
}

class _QuotationPreviewPageState extends State<QuotationPreviewPage> {
  late bool word = widget.initialWord;

  @override
  Widget build(BuildContext context) {
    final q = widget.quotation;
    final pages = quotationPages(q);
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
              _Paper(number: 1, total: total, child: _Cover(cover: coverOf(q))),
              for (var i = 0; i < pages.length; i++)
                _Paper(number: i + 2, total: total, child: _LetterheadPage(quotation: q, number: i + 2, total: total, blocks: pages[i], word: word)),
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
                    child: SizedBox(width: _pageW, height: _pageH, child: DefaultTextStyle(style: const TextStyle(color: _slate, fontSize: 8.7, decoration: TextDecoration.none), child: child)),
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
  const _Cover({required this.cover});

  @override
  Widget build(BuildContext context) {
    const k = _pageW / kCoverPx; // points per pixel of the cover picture
    TextStyle mono(double size) => TextStyle(fontFamily: 'Courier New', fontFamilyFallback: const ['Courier', 'monospace'], fontWeight: FontWeight.w800, fontSize: size, height: 1, color: Colors.black);
    return Stack(children: [
      Positioned.fill(child: Image.asset('assets/images/gensolar-cover.jpg', fit: BoxFit.fill, errorBuilder: (_, __, ___) => const ColoredBox(color: _green))),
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

// ---------------------------------------------------------------- pages 2 to 6

class _LetterheadPage extends StatelessWidget {
  final Quotation quotation;
  final int number, total;
  final List<QBlock> blocks;
  final bool word;
  const _LetterheadPage({required this.quotation, required this.number, required this.total, required this.blocks, required this.word});

  @override
  Widget build(BuildContext context) {
    final ref = quotation.i.quoteNumber;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Image.asset('assets/images/gensolar-lh-header.png', width: _pageW, fit: BoxFit.fitWidth, errorBuilder: (_, __, ___) => const SizedBox(height: 49)),
      Padding(
        padding: const EdgeInsets.fromLTRB(_sideGap, 4, _sideGap, 6),
        child: Text(
          '${ref.isEmpty ? '' : 'Ref: $ref  |  '}Page $number of $total',
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 7.6, color: _muted),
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
                padding: const EdgeInsets.symmetric(horizontal: _sideGap),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final b in blocks) _block(b, word)]),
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

Widget _t(String s, {double size = 8.7, FontWeight? weight, Color color = _slate, TextAlign? align, double height = 1.32}) =>
    Text(s, textAlign: align, style: TextStyle(fontSize: size, fontWeight: weight, color: color, height: height));

Widget _block(QBlock b, bool word) {
  if (b is QBanner) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
      decoration: BoxDecoration(color: _green, borderRadius: BorderRadius.circular(word ? 0 : 4)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _t(b.tagline, size: 7.6, weight: FontWeight.bold, color: _gold),
        const SizedBox(height: 5),
        _t(b.title, size: 17, weight: FontWeight.bold, color: Colors.white, height: 1.15),
      ]),
    );
  }
  if (b is QHeading) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Container(
        key: const ValueKey('preview-heading'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: const BoxDecoration(color: _green),
        child: _t(b.text, size: 9.4, weight: FontWeight.bold, color: Colors.white, height: 1.15),
      ),
    );
  }
  if (b is QSub) return Padding(padding: const EdgeInsets.only(top: 5, bottom: 3), child: _t(b.text, size: 9.2, weight: FontWeight.bold, color: _green));
  if (b is QPara) return Padding(padding: const EdgeInsets.only(bottom: 4), child: _t(b.text, weight: b.bold ? FontWeight.bold : null));
  if (b is QBullets) return _bullets(b.items);
  if (b is QKv) return Padding(padding: const EdgeInsets.only(bottom: 2), child: _kv(b));
  if (b is QTable) return Padding(padding: const EdgeInsets.only(bottom: 2), child: _table(b));
  if (b is QSteps) return Padding(padding: const EdgeInsets.only(bottom: 2), child: word ? _stepsTable(b) : _stepsCircles(b));
  if (b is QBars) return _bars(b);
  if (b is QGap) return SizedBox(height: b.pt);
  return const SizedBox.shrink();
}

Widget _bullets(List<String> items) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final s in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 3.6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 3.6, right: 6, left: 2), child: Container(width: 3.2, height: 3.2, color: _green)),
            Expanded(child: _t(s)),
          ]),
        ),
    ]);

Widget _cell(String s, {bool head = false, bool bold = false, Color? color, TextAlign? align, double minH = 0, Color? fill, bool left = false}) => Container(
      color: fill,
      constraints: minH > 0 ? BoxConstraints(minHeight: minH) : null,
      alignment: minH > 0 ? Alignment.centerLeft : null,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4.2),
      child: _t(s, size: 8.4, weight: (head || bold || left) ? FontWeight.bold : null, color: color ?? (left ? _navy : _slate), align: align, height: 1.2),
    );

Widget _kv(QKv b) => Table(
      border: TableBorder.all(color: _border, width: .6),
      columnWidths: const {0: FlexColumnWidth(2.3), 1: FlexColumnWidth(5)},
      defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
      children: [
        for (final r in b.rows) TableRow(children: [_cell(r.$1, left: true, fill: _light, minH: b.minRow), _cell(r.$2, minH: b.minRow)]),
      ],
    );

Widget _table(QTable b) => Table(
      border: TableBorder.all(color: _border, width: .6),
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

// ---- the five steps

Widget _stepsCircles(QSteps b) {
  final n = b.steps.length;
  const w = _contentW - 20;
  final slot = w / n;
  return Container(
    key: const ValueKey('preview-steps'),
    padding: const EdgeInsets.fromLTRB(10, 10, 10, 9),
    decoration: BoxDecoration(color: _mint, border: Border.all(color: _green, width: .6), borderRadius: BorderRadius.circular(6)),
    child: Column(children: [
      SizedBox(
        height: 24,
        child: Stack(children: [
          Positioned(left: slot / 2, right: slot / 2, top: 11.4, child: Container(height: 1.2, color: _green)),
          Row(children: [
            for (var i = 0; i < n; i++)
              Expanded(
                child: Center(
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: _green, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.6)),
                    child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold, height: 1)),
                  ),
                ),
              ),
          ]),
        ]),
      ),
      const SizedBox(height: 5),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final st in b.steps)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(children: [
                _t(st.$1, size: 7.9, weight: FontWeight.bold, color: _green, align: TextAlign.center, height: 1.15),
                const SizedBox(height: 2.4),
                _t(st.$2, size: 6.9, align: TextAlign.center, height: 1.2),
              ]),
            ),
          ),
      ]),
    ]),
  );
}

/// The Word file draws the steps as a three-row table: STEP n on a green head, then the title and the detail.
Widget _stepsTable(QSteps b) {
  const edge = BorderSide(color: Colors.white, width: .6);
  return Table(
    key: const ValueKey('preview-steps'),
    border: const TableBorder(left: edge, right: edge, top: edge, bottom: edge, verticalInside: edge),
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    children: [
      TableRow(
        decoration: const BoxDecoration(color: _green),
        children: [for (var i = 0; i < b.steps.length; i++) _cell('STEP ${i + 1}', head: true, color: Colors.white, align: TextAlign.center)],
      ),
      TableRow(
        decoration: const BoxDecoration(color: _mint),
        children: [for (final st in b.steps) _cell(st.$1, bold: true, color: _green, align: TextAlign.center)],
      ),
      TableRow(
        decoration: const BoxDecoration(color: _mint),
        children: [
          for (final st in b.steps)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4), child: _t(st.$2, size: 7, color: _muted, align: TextAlign.center, height: 1.2)),
        ],
      ),
    ],
  );
}

// ---- charts

Widget _legend(Color c, String name) => Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 7, height: 7, color: c),
      const SizedBox(width: 3),
      Text(name, style: const TextStyle(fontSize: 7.4, color: _muted)),
    ]);

Widget _bars(QBars b) {
  final colA = b.scheme == QBarScheme.usageSolar ? const Color(0xFF94A3B8) : const Color(0xFF2563EB);
  final colB = b.scheme == QBarScheme.usageSolar ? const Color(0xFF16A34A) : const Color(0xFFF59E0B);
  final axis = chartAxis([...b.a, ...b.b].fold<double>(0, math.max));
  final n = b.labels.length;
  final isYears = n > 14;
  const chartH = 128.0, labelW = 36.0, xLabelH = 10.0;
  const plotW = _contentW - labelW - 14;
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
