import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:archive/archive.dart';
import '../core/calc.dart';
import '../core/quotation.dart';
import 'quotation_content.dart';

const _navy = '0F2942';
// One green for every banner, heading, table head and highlight (the cover's green).
const _green = '0E745C';
const _gold = 'FBBF24';
const _slate = '334155';
const _muted = '64748B';
const _border = 'CBD5E1';
const _light = 'F1F5F9';

const int _textWidth = 10178; // A4 width 11906 minus two 864 margins (twips)

String _esc(String s) => s
    .replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _run(String text, {bool bold = false, int size = 18, String color = _slate, String? font}) =>
    '<w:r><w:rPr>${font != null ? '<w:rFonts w:ascii="$font" w:hAnsi="$font" w:cs="$font"/>' : ''}${bold ? '<w:b/>' : ''}<w:color w:val="$color"/><w:sz w:val="$size"/><w:szCs w:val="$size"/></w:rPr>'
    '<w:t xml:space="preserve">${_esc(text)}</w:t></w:r>';

String _para(
  String text, {
  bool bold = false,
  int size = 18,
  String color = _slate,
  String align = 'left',
  int before = 0,
  int after = 80,
  String? fill,
  int indent = 0,
  int rightIndent = 0,
  int firstLine = 0,
  bool justify = false,
  bool keepNext = false,
}) {
  final lines = text.split('\n');
  final runs = StringBuffer();
  for (var i = 0; i < lines.length; i++) {
    if (i > 0) runs.write('<w:r><w:br/></w:r>');
    runs.write(_run(lines[i], bold: bold, size: size, color: color));
  }
  return '<w:p><w:pPr>${keepNext ? '<w:keepNext/>' : ''}'
      '${fill != null ? '<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>' : ''}'
      '<w:spacing w:before="$before" w:after="$after"/>'
      '${indent > 0 || rightIndent > 0 || firstLine > 0 ? '<w:ind w:left="$indent" w:right="$rightIndent"${firstLine > 0 ? ' w:firstLine="$firstLine"' : ''}/>' : ''}<w:jc w:val="${justify ? 'both' : align}"/></w:pPr>$runs</w:p>';
}

String _heading(String text, {int left = 0, int right = 0}) =>
    '<w:p><w:pPr><w:keepNext/><w:shd w:val="clear" w:color="auto" w:fill="$_green"/><w:spacing w:before="40" w:after="70"/>'
    '${left > 0 || right > 0 ? '<w:ind w:left="$left" w:right="$right"/>' : ''}</w:pPr>${_run(' $text', bold: true, size: 19, color: 'FFFFFF')}</w:p>';

/// A list: each item has its marker at the marker position and its text at the text position (hanging indent).
String _bullets(QBullets b) {
  final at = bulletAt(b.style, b.level);
  final markerRun = switch (b.style) {
    QBullet.dot => _run('•', bold: true, size: 18, color: _green),
    QBullet.dash => _run('-', bold: true, size: 18, color: _green),
    QBullet.diamond => _run('❖', size: 14, color: _green, font: 'Segoe UI Symbol'),
    QBullet.disc => _run('●', size: 12, color: '1F2937'),
  };
  final text = (at.text * 20).round(), hang = ((at.text - at.marker) * 20).round();
  return [
    for (final item in b.items)
      '<w:p><w:pPr><w:tabs><w:tab w:val="left" w:pos="$text"/></w:tabs><w:spacing w:before="0" w:after="${(b.gap * 20).round()}"/><w:ind w:left="$text" w:hanging="$hang"/></w:pPr>'
          '$markerRun<w:r><w:tab/></w:r>${_run(item, size: 18)}</w:p>',
  ].join();
}

String _tc(String inner, int width, {String? fill, String borders = '', bool middle = false}) =>
    '<w:tc><w:tcPr><w:tcW w:w="$width" w:type="dxa"/>${fill != null ? '<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>' : ''}$borders${middle ? '<w:vAlign w:val="center"/>' : ''}</w:tcPr>$inner</w:tc>';

String _tblStart(List<int> widths, {bool borders = true, int indent = 0}) {
  final b = borders
      ? '<w:tblBorders><w:top w:val="single" w:sz="4" w:space="0" w:color="$_border"/><w:left w:val="single" w:sz="4" w:space="0" w:color="$_border"/>'
          '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="$_border"/><w:right w:val="single" w:sz="4" w:space="0" w:color="$_border"/>'
          '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="$_border"/><w:insideV w:val="single" w:sz="4" w:space="0" w:color="$_border"/></w:tblBorders>'
      : '';
  return '<w:tbl><w:tblPr><w:tblW w:w="${widths.fold(0, (a, b) => a + b)}" w:type="dxa"/>${indent > 0 ? '<w:tblInd w:w="$indent" w:type="dxa"/>' : ''}$b<w:tblLayout w:type="fixed"/>'
      '<w:tblCellMar><w:top w:w="40" w:type="dxa"/><w:left w:w="70" w:type="dxa"/><w:bottom w:w="40" w:type="dxa"/><w:right w:w="70" w:type="dxa"/></w:tblCellMar></w:tblPr>'
      '<w:tblGrid>${[for (final w in widths) '<w:gridCol w:w="$w"/>'].join()}</w:tblGrid>';
}

String _spacer() => _para('', after: 40, size: 8);

String _table(QTable t, {int left = 0, int right = 0}) {
  final total = t.shares.fold<double>(0, (a, b) => a + b);
  final w = [for (final x in t.shares) ((_textWidth - left - right) * x / total).floor()];
  const size = 17;
  final b = StringBuffer(_tblStart(w, indent: left));
  b.write('<w:tr><w:trPr><w:cantSplit/><w:tblHeader/></w:trPr>');
  for (var i = 0; i < t.headers.length; i++) {
    b.write(_tc(_para(t.headers[i], bold: true, size: size, color: 'FFFFFF', after: 0, align: t.rightCols.contains(i) ? 'right' : 'left'), w[i], fill: _green, middle: true));
  }
  b.write('</w:tr>');
  for (var r = 0; r < t.rows.length; r++) {
    final bar = t.barRow == r;
    final bold = bar || t.boldRows.contains(r);
    b.write('<w:tr><w:trPr><w:cantSplit/></w:trPr>');
    for (var i = 0; i < t.rows[r].length; i++) {
      b.write(_tc(
        _para(t.rows[r][i], size: size, after: 0, bold: bold, color: bar ? 'FFFFFF' : (bold ? _navy : _slate), align: t.rightCols.contains(i) ? 'right' : 'left'),
        w[i],
        fill: bar ? _green : null,
        middle: true,
      ));
    }
    b.write('</w:tr>');
  }
  b.write('</w:tbl>');
  b.write(_spacer());
  return b.toString();
}

/// Label / value rows.
String _kv(QKv k) {
  final w = [(_textWidth * .3).floor(), (_textWidth * .7).floor()];
  final b = StringBuffer(_tblStart(w));
  for (final r in k.rows) {
    b.write('<w:tr><w:trPr><w:cantSplit/>${k.minRow > 0 ? '<w:trHeight w:val="${(k.minRow * 20).round()}" w:hRule="atLeast"/>' : ''}</w:trPr>');
    b.write(_tc(_para(r.$1, size: 17, after: 0, bold: true, color: _navy), w[0], fill: _light, middle: true));
    b.write(_tc(_para(r.$2, size: 17, after: 0), w[1], middle: true));
    b.write('</w:tr>');
  }
  b.write('</w:tbl>');
  b.write(_spacer());
  return b.toString();
}

/// One row of bars made from shaded table cells, so the chart works in any Word viewer.
String _barTable(QBars c, {int rowTwips = 190, int cells = 16, int fontSize = 14}) {
  final colA = c.scheme == QBarScheme.usageSolar ? '94A3B8' : '2563EB';
  final colB = c.scheme == QBarScheme.usageSolar ? '16A34A' : 'F59E0B';
  final maxV = [...c.a, ...c.b].fold<double>(0, math.max);
  const cellW = 170, labelW = 560, valW = 900;
  final widths = [labelW, for (var i = 0; i < cells; i++) cellW, valW, for (var i = 0; i < cells; i++) cellW, valW];
  final out = StringBuffer();

  String swatch(String colour, String name) =>
      '<w:r><w:rPr><w:color w:val="$colour"/><w:sz w:val="18"/></w:rPr><w:t xml:space="preserve">■ </w:t></w:r>${_run('$name   ', size: 15, color: _muted)}';
  out.write(_para(c.title, bold: true, size: 17, color: _navy, before: 60, after: 20, keepNext: true));
  out.write('<w:p><w:pPr><w:keepNext/><w:spacing w:before="0" w:after="40"/></w:pPr>${swatch(colA, c.aName)}${swatch(colB, c.bName)}</w:p>');

  out.write(_tblStart(widths, borders: false));
  const noB = '<w:tcBorders><w:top w:val="nil"/><w:left w:val="nil"/><w:bottom w:val="nil"/><w:right w:val="nil"/></w:tcBorders>';
  String tiny(String text, {String color = _slate, String align = 'left'}) =>
      '<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="$rowTwips" w:lineRule="exact"/><w:jc w:val="$align"/></w:pPr>${text.isEmpty ? '' : _run(text, size: fontSize, color: color)}</w:p>';
  for (var k = 0; k < c.labels.length; k++) {
    final a = c.a[k], b = c.b[k];
    final ka = a <= 0 || maxV <= 0 ? 0 : math.max(1, (a / maxV * cells).round());
    final kb = b <= 0 || maxV <= 0 ? 0 : math.max(1, (b / maxV * cells).round());
    out.write('<w:tr><w:trPr><w:trHeight w:val="$rowTwips" w:hRule="exact"/></w:trPr>');
    out.write(_tc(tiny(c.labels[k]), labelW, borders: noB));
    for (var i = 0; i < cells; i++) {
      out.write(_tc(tiny(''), cellW, fill: i < ka ? colA : null, borders: noB));
    }
    out.write(_tc(tiny(groupIndian(a), align: 'right'), valW, borders: noB));
    for (var i = 0; i < cells; i++) {
      out.write(_tc(tiny(''), cellW, fill: i < kb ? colB : null, borders: noB));
    }
    out.write(_tc(tiny(groupIndian(b), align: 'right'), valW, borders: noB));
    out.write('</w:tr>');
  }
  out.write('</w:tbl>');
  out.write(_spacer());
  return out.toString();
}

String _block(QBlock b, {int left = 0, int right = 0}) {
  if (b is QBanner) {
    return (b.tagline.isEmpty ? '' : _para(' ${b.tagline}', bold: true, size: 15, color: _gold, fill: _green, before: 0, after: 0)) +
        _para(' ${b.title}', bold: true, size: 34, color: 'FFFFFF', fill: _green, before: 0, after: 90);
  }
  if (b is QHeading) return _heading(b.text, left: left, right: right);
  if (b is QSub) return _para(b.text, bold: b.bold, size: 18, color: _green, before: 80, after: 40, keepNext: true);
  if (b is QPara) return _para(b.text, bold: b.bold, size: 18, after: 70, indent: (b.indent * 20).round(), rightIndent: (b.indent * 20).round(), firstLine: (b.firstLine * 20).round(), justify: b.justify);
  if (b is QBullets) return _bullets(b);
  if (b is QKv) return _kv(b);
  if (b is QTable) return _table(b, left: left, right: right);
  if (b is QBars) return _barTable(b, rowTwips: b.labels.length > 14 ? 140 : 170, fontSize: b.labels.length > 14 ? 13 : 14);
  if (b is QImage) {
    final wTw = _textWidth - left - right;
    final cx = wTw * 635; // twips to EMU
    final cy = (cx / (kQuoteImageAspect[b.name] ?? 4)).round();
    final rId = b.name == 'steps' ? 'rIdI1' : 'rIdI2';
    return _inlineImage(rId, b.name == 'steps' ? 11 : 12, b.name, cx, cy, left: left, right: right);
  }
  if (b is QSerif) {
    final runs = _run(b.text, bold: b.bold, size: (b.size * 2).round(), color: b.green ? _green : '000000', font: 'Times New Roman');
    final lead = b.bullet ? _run('•  ', size: (b.size * 2).round(), color: '000000', font: 'Times New Roman') : '';
    return '<w:p><w:pPr><w:spacing w:before="0" w:after="60"/><w:ind w:left="${(b.left * 20).round()}"/><w:jc w:val="${b.center ? 'center' : 'left'}"/></w:pPr>$lead$runs</w:p>';
  }
  if (b is QInset) return _block(b.child, left: (b.left * 20).round(), right: (b.right * 20).round());
  if (b is QGap) return '<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="${(b.pt * 20).round()}" w:lineRule="exact"/></w:pPr></w:p>';
  return '';
}

int _pngSize(Uint8List b, int offset) => ByteData.sublistView(b).getUint32(offset);

String _imageXml(int rId, int id, String name, int cx, int cy) =>
    '<w:p><w:pPr><w:spacing w:before="0" w:after="0"/><w:ind w:left="-864" w:right="-864"/></w:pPr><w:r><w:drawing>'
    '<wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="$cx" cy="$cy"/><wp:docPr id="$id" name="$name"/>'
    '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
    '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:nvPicPr><pic:cNvPr id="$id" name="$name.png"/><pic:cNvPicPr/></pic:nvPicPr>'
    '<pic:blipFill><a:blip r:embed="rId$rId"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
    '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
    '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>';

/// A picture inside the text, as wide as the text (less the insets).
String _inlineImage(String rId, int id, String name, int cx, int cy, {int left = 0, int right = 0}) =>
    '<w:p><w:pPr><w:spacing w:before="0" w:after="40"/>${left > 0 || right > 0 ? '<w:ind w:left="$left" w:right="$right"/>' : ''}</w:pPr><w:r><w:drawing>'
    '<wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="$cx" cy="$cy"/><wp:docPr id="$id" name="$name"/>'
    '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
    '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:nvPicPr><pic:cNvPr id="$id" name="$name.jpg"/><pic:cNvPicPr/></pic:nvPicPr>'
    '<pic:blipFill><a:blip r:embed="$rId"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
    '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
    '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>';

/// The full-page cover picture, anchored behind the text at the top-left corner of the page.
String _coverImageXml(String rId, int cx, int cy) =>
    '<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/></w:pPr><w:r><w:drawing>'
    '<wp:anchor distT="0" distB="0" distL="0" distR="0" simplePos="0" relativeHeight="0" behindDoc="1" locked="0" layoutInCell="1" allowOverlap="1">'
    '<wp:simplePos x="0" y="0"/>'
    '<wp:positionH relativeFrom="page"><wp:posOffset>0</wp:posOffset></wp:positionH>'
    '<wp:positionV relativeFrom="page"><wp:posOffset>0</wp:posOffset></wp:positionV>'
    '<wp:extent cx="$cx" cy="$cy"/><wp:effectExtent l="0" t="0" r="0" b="0"/><wp:wrapNone/>'
    '<wp:docPr id="3" name="Cover page"/><wp:cNvGraphicFramePr/>'
    '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
    '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:nvPicPr><pic:cNvPr id="3" name="cover.jpg"/><pic:cNvPicPr/></pic:nvPicPr>'
    '<pic:blipFill><a:blip r:embed="$rId"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
    '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
    '</a:graphicData></a:graphic></wp:anchor></w:drawing></w:r></w:p>';

/// A line of text at a fixed place on the page (a text frame), positions in pixels of the cover picture.
String _frame(String text, double xPx, double yPx, double wPx, {String? font, double sizePt = 12, bool bold = true, String color = '000000', String align = 'left', int lines = 1}) {
  const twipsPerPx = 595.28 * 20 / kCoverPx;
  final lineTwips = (sizePt * 1.25 * 20).round();
  final x = (xPx * twipsPerPx).round(), y = (yPx * twipsPerPx).round(), w = (wPx * twipsPerPx).round();
  final sz = (sizePt * 2).round();
  return '<w:p><w:pPr><w:framePr w:w="$w" w:h="${lineTwips * lines}" w:hRule="exact" w:wrap="around" w:vAnchor="page" w:hAnchor="page" w:x="$x" w:y="$y"/>'
      '<w:spacing w:before="0" w:after="0" w:line="$lineTwips" w:lineRule="exact"/><w:jc w:val="$align"/></w:pPr>'
      '${_run(text, bold: bold, size: sz, color: color, font: font)}</w:p>';
}

const _ns = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"';

/// The same quotation as the PDF (7 pages, or the 5-page short one), as a real Word (.docx) file: the cover picture with the
/// project details, then the pages on the Gensolar letterhead (the letterhead sits in the page header and footer).
Uint8List buildQuotationDocx(Quotation q, {required QuoteAssets assets, bool short = false}) {
  final p = q.i;
  final header = assets.header, footer = assets.footer, cover = assets.coverFor(short);
  const pageW = 7560310; // A4 width in EMU
  const pageH = 10692130; // A4 height in EMU
  final hCy = (pageW * _pngSize(header, 20) / _pngSize(header, 16)).round();
  final fCy = (pageW * _pngSize(footer, 20) / _pngSize(footer, 16)).round();

  final b = StringBuffer();

  // ---- page 1: cover picture, details written on it, in a section of its own (no letterhead)
  final c = coverOf(q);
  b.write(_coverImageXml('rIdC', pageW, pageH));
  for (var i = 0; i < c.rows.length; i++) {
    b.write(_frame(c.rows[i].$1, kCoverLabelX, kCoverRowY[i], kCoverValueX - kCoverLabelX, font: 'Courier New'));
    final f = coverFit(': ${c.rows[i].$2}');
    b.write(_frame(f.text, kCoverValueX, kCoverRowY[i], kCoverValueW, font: 'Courier New', sizePt: f.size));
  }
  b.write(_frame(': ${c.address}', kCoverValueX, kCoverAddressY, kCoverValueW - 20, bold: false, lines: 3));
  b.write(_frame(c.date, kCoverDateX, kCoverDateY, kCoverDateW, sizePt: 16, color: 'FFFFFF', align: 'right'));
  b.write('<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/>'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="0" w:right="0" w:bottom="0" w:left="0" w:header="0" w:footer="0" w:gutter="0"/></w:sectPr></w:pPr></w:p>');

  // ---- the pages after the cover
  final pages = quotationPages(q, short: short);
  for (var i = 0; i < pages.length; i++) {
    if (i > 0) b.write('<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/></w:pPr><w:r><w:br w:type="page"/></w:r></w:p>');
    for (final blk in pages[i].blocks) {
      b.write(_block(blk));
    }
  }

  final documentXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document $_ns><w:body>${b.toString()}'
      '<w:sectPr><w:headerReference w:type="default" r:id="rIdH"/><w:footerReference w:type="default" r:id="rIdF"/>'
      '<w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1560" w:right="864" w:bottom="2350" w:left="864" w:header="0" w:footer="0" w:gutter="0"/></w:sectPr>'
      '</w:body></w:document>';

  String field(String instr) =>
      '<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> $instr </w:instrText></w:r>'
      '<w:r><w:fldChar w:fldCharType="separate"/></w:r>${_run('1', size: 15, color: _muted)}<w:r><w:fldChar w:fldCharType="end"/></w:r>';

  final headerXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:hdr $_ns>${_imageXml(1, 1, 'Letterhead header', pageW, hCy)}'
      '<w:p><w:pPr><w:spacing w:before="40" w:after="60"/><w:jc w:val="right"/></w:pPr>'
      '${_run('${p.quoteNumber.isEmpty ? '' : 'Ref: ${p.quoteNumber}  |  '}Page ', size: 15, color: _muted)}${field('PAGE')}${_run(' of ', size: 15, color: _muted)}${field('NUMPAGES')}</w:p></w:hdr>';

  final footerXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:ftr $_ns>${_imageXml(1, 2, 'Letterhead footer', pageW, fCy)}</w:ftr>';

  const stylesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri" w:eastAsia="Calibri"/><w:sz w:val="18"/><w:szCs w:val="18"/><w:lang w:val="en-IN"/></w:rPr></w:rPrDefault>'
      '<w:pPrDefault><w:pPr><w:spacing w:after="80" w:line="259" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>'
      '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style></w:styles>';

  const contentTypes = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/>'
      '<Default Extension="jpg" ContentType="image/jpeg"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      '<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>'
      '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>'
      '</Types>';

  const rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';

  const docRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rIdS" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '<Relationship Id="rIdH" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>'
      '<Relationship Id="rIdF" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>'
      '<Relationship Id="rIdC" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/cover.jpg"/>'
      '<Relationship Id="rIdI1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/quote-steps.jpg"/>'
      '<Relationship Id="rIdI2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/quote-payment-steps.jpg"/>'
      '</Relationships>';

  String imgRels(String file) => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/$file"/>'
      '</Relationships>';

  final archive = Archive();
  void addText(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  void addBin(String name, Uint8List bytes) => archive.addFile(ArchiveFile(name, bytes.length, bytes));

  addText('[Content_Types].xml', contentTypes);
  addText('_rels/.rels', rels);
  addText('word/document.xml', documentXml);
  addText('word/styles.xml', stylesXml);
  addText('word/header1.xml', headerXml);
  addText('word/footer1.xml', footerXml);
  addText('word/_rels/document.xml.rels', docRels);
  addText('word/_rels/header1.xml.rels', imgRels('letterhead-header.png'));
  addText('word/_rels/footer1.xml.rels', imgRels('letterhead-footer.png'));
  addBin('word/media/letterhead-header.png', header);
  addBin('word/media/letterhead-footer.png', footer);
  addBin('word/media/cover.jpg', cover);
  addBin('word/media/quote-steps.jpg', assets.steps);
  addBin('word/media/quote-payment-steps.jpg', assets.payment);

  final encoded = ZipEncoder().encode(archive);
  return Uint8List.fromList(encoded ?? const <int>[]);
}
