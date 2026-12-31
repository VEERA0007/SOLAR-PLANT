import 'dart:io' show File, Directory;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/accounts.dart' show normalizeMobile;
import '../core/quotation.dart';
import 'quotation_content.dart';
import 'quotation_docx.dart';
import 'quotation_pdf.dart';

const _docxMime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

/// Reads the letterhead, the covers, the two pictures of the quotation and the fonts (Carlito for the text, Liberation Serif for the energy page) from the app.
Future<QuoteAssets> loadQuoteAssets() async {
  Future<Uint8List> load(String path) async => (await rootBundle.load(path)).buffer.asUint8List();
  return QuoteAssets(
    header: await load('assets/images/gensolar-lh-header.png'),
    footer: await load('assets/images/gensolar-lh-footer.png'),
    cover: await load('assets/images/gensolar-cover.jpg'),
    coverProposal: await load('assets/images/gensolar-cover-proposal.jpg'),
    steps: await load('assets/images/quote-steps.jpg'),
    payment: await load('assets/images/quote-payment-steps.jpg'),
    fontRegular: await load('assets/fonts/Carlito-Regular.ttf'),
    fontBold: await load('assets/fonts/Carlito-Bold.ttf'),
    serifRegular: await load('assets/fonts/LiberationSerif-Regular.ttf'),
    serifBold: await load('assets/fonts/LiberationSerif-Bold.ttf'),
  );
}

/// The quotation as a PDF: 7 pages, or with [short] the 5-page proposal of the Quick Estimator.
Future<Uint8List> quotationPdfBytes(Quotation q, {bool short = false}) async => buildQuotationPdf(q, assets: await loadQuoteAssets(), short: short);

Future<Uint8List> quotationDocxBytes(Quotation q, {bool short = false}) async => buildQuotationDocx(q, assets: await loadQuoteAssets(), short: short);

/// Keeps a copy in the app's Quotations folder (phones only) and returns the path, or '' on the web.
Future<String> _keep(String name, Uint8List bytes) async {
  if (kIsWeb) return '';
  try {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/Quotations');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  } catch (_) {
    return '';
  }
}

/// Builds the PDF, keeps a copy, and opens the share / save sheet. Returns the saved path.
Future<String> downloadQuotationPdf(Quotation q, {bool short = false}) async {
  final bytes = await quotationPdfBytes(q, short: short);
  final name = '${q.fileBase}${short ? '_Proposal' : ''}.pdf';
  final saved = await _keep(name, bytes);
  await Printing.sharePdf(bytes: bytes, filename: name);
  return saved;
}

/// Builds the Word file, keeps a copy, and opens the share / save sheet. Returns the saved path.
Future<String> downloadQuotationDocx(Quotation q, {bool short = false}) async {
  final bytes = await quotationDocxBytes(q, short: short);
  final name = '${q.fileBase}${short ? '_Proposal' : ''}.docx';
  final saved = await _keep(name, bytes);
  final file = saved.isNotEmpty ? XFile(saved, mimeType: _docxMime, name: name) : XFile.fromData(bytes, mimeType: _docxMime, name: name);
  await Share.shareXFiles([file], subject: '${q.title} - Gensolar ${short ? 'proposal' : 'quotation'}', text: 'Gensolar ${short ? 'proposal' : 'quotation'} ${q.i.quoteNumber}');
  return saved;
}

/// The words that go with the file on WhatsApp.
String whatsAppMessage(Quotation q, {required bool proposal}) {
  final i = q.i;
  final b = StringBuffer('Dear ${i.customerName.isEmpty ? 'Sir/Madam' : i.customerName},\n');
  b.write('Please find the Gensolar ${proposal ? 'proposal' : 'DPR (detailed quotation)'} for your ${_kwText(q.capacityKwp)} kW rooftop solar plant');
  if (i.sitePlace.isNotEmpty) b.write(' at ${i.sitePlace}');
  b.write('.');
  if (i.quoteNumber.isNotEmpty) b.write('\nReference: ${i.quoteNumber}');
  final who = [i.preparedBy, if (i.preparedByMobile.isNotEmpty) i.preparedByMobile].where((e) => e.isNotEmpty).join(', ');
  b.write('\nFor any question, call me.${who.isEmpty ? '' : '\n- $who, Gensolar'}');
  return b.toString();
}

String _kwText(double kw) => kw == kw.roundToDouble() ? kw.toStringAsFixed(0) : kw.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');

/// What happened when the quotation was sent to WhatsApp: the saved copy (phones), and whether the file still has to be
/// attached by hand (web and computers cannot hand a file to WhatsApp).
class WhatsAppShareResult {
  final String savedPath;
  final bool attachByHand;
  const WhatsAppShareResult(this.savedPath, {this.attachByHand = false});
}

typedef WhatsAppSharer = Future<WhatsAppShareResult> Function(Quotation q, {required bool proposal});

/// Builds the chosen PDF, a Proposal (short) or the DPR (full), and gives it to WhatsApp.
///
/// On a phone the share sheet opens with the PDF and the message, and the person picks WhatsApp and the customer. On
/// the web and on computers the PDF is saved and the customer's WhatsApp chat is opened with the message, and the person
/// attaches the saved file. Tests replace this to avoid opening real apps.
WhatsAppSharer whatsAppSharer = shareQuotationOnWhatsApp;

Future<WhatsAppShareResult> shareQuotationOnWhatsApp(Quotation q, {required bool proposal}) async {
  final bytes = await quotationPdfBytes(q, short: proposal);
  final name = '${q.fileBase}_${proposal ? 'Proposal' : 'DPR'}.pdf';
  final saved = await _keep(name, bytes);
  final text = whatsAppMessage(q, proposal: proposal);
  final phone = normalizeMobile(q.i.customerMobile);
  final phone91 = phone.length == 10 ? '91$phone' : '';
  final phoneShare = !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
  if (phoneShare) {
    final file = saved.isNotEmpty ? XFile(saved, mimeType: 'application/pdf', name: name) : XFile.fromData(bytes, mimeType: 'application/pdf', name: name);
    await Share.shareXFiles([file], subject: '${q.title} - Gensolar ${proposal ? 'proposal' : 'DPR'}', text: text);
    return WhatsAppShareResult(saved);
  }
  await Printing.sharePdf(bytes: bytes, filename: name);
  final link = Uri.parse(phone91.isEmpty ? 'https://wa.me/?text=${Uri.encodeComponent(text)}' : 'https://wa.me/$phone91?text=${Uri.encodeComponent(text)}');
  try {
    await launchUrl(link, mode: LaunchMode.externalApplication);
  } catch (_) {}
  return WhatsAppShareResult(saved, attachByHand: true);
}
