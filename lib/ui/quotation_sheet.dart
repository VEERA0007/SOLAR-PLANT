import 'dart:io' show File;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/accounts.dart';
import '../core/calc.dart';
import '../core/emp_data.dart';
import '../core/lead_docs.dart';
import '../core/quotation.dart';
import '../core/store.dart';
import '../export/quotation_share.dart';
import 'quotation_preview.dart';
import 'theme.dart';
import 'widgets.dart';

/// The one download window used by Quick Estimator, Give a Quotation and the Estimator tab.
/// It builds the PDF and Word file from the same [QuotationInput]: the full 7-page quotation, or with [short] (Quick
/// Estimator) the 5-page proposal: cover, proposal page, price schedule, scope page and closing page.
///
/// With a [leadId] the file that is created is also kept in that lead's Documents (under "Quotation").
Future<void> showQuotationSheet(BuildContext context, AppState s, QuotationInput input, {bool short = false, String? leadId}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (_) => _QuotationSheet(state: s, input: input.copy(), short: short, leadId: leadId),
  );
}

/// Fills in who prepared the quotation from the signed-in employee.
QuotationInput withPreparedBy(AppState s, QuotationInput q) {
  final a = s.account;
  if (a != null && a.role == UserRole.employee) {
    if (q.preparedBy.isEmpty) q.preparedBy = a.name.isNotEmpty ? a.name : a.designation;
    if (q.preparedByRole.isEmpty && a.name.isNotEmpty) q.preparedByRole = a.designation;
    if (q.preparedByMobile.isEmpty) q.preparedByMobile = a.mobile;
  }
  return q;
}

class _QuotationSheet extends StatefulWidget {
  final AppState state;
  final QuotationInput input;
  final bool short;
  final String? leadId;
  const _QuotationSheet({required this.state, required this.input, this.short = false, this.leadId});
  @override
  State<_QuotationSheet> createState() => _QuotationSheetState();
}

class _QuotationSheetState extends State<_QuotationSheet> {
  late final QuotationInput q;
  late final TextEditingController name, mobile, place, title;
  bool busy = false;
  String msg = '';
  bool msgErr = false;

  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    q = withPreparedBy(s, widget.input);
    if (q.dateLabel.isEmpty) {
      final d = DateTime.now();
      q.dateLabel = dayMonthYear(d);
    }
    name = TextEditingController(text: q.customerName);
    mobile = TextEditingController(text: q.customerMobile);
    place = TextEditingController(text: q.sitePlace);
    title = TextEditingController(text: q.plantTitle);
  }

  @override
  void dispose() {
    for (final c in [name, mobile, place, title]) {
      c.dispose();
    }
    super.dispose();
  }

  void _readFields() {
    q.customerName = name.text.trim();
    q.customerMobile = onlyDigits(mobile.text).length >= 10 ? normalizeMobile(mobile.text) : mobile.text.trim();
    q.sitePlace = place.text.trim();
    q.plantTitle = title.text.trim();
  }

  bool _check() {
    _readFields();
    if (q.customerName.isEmpty) {
      setState(() {
        msg = 'Enter the customer name.';
        msgErr = true;
      });
      return false;
    }
    if (q.customerMobile.isNotEmpty && normalizeMobile(q.customerMobile).length != 10) {
      setState(() {
        msg = 'The mobile number should have 10 digits.';
        msgErr = true;
      });
      return false;
    }
    if (q.sitePlace.isEmpty) {
      setState(() {
        msg = 'Enter the site place. It is printed on the cover page.';
        msgErr = true;
      });
      return false;
    }
    return true;
  }

  /// Shows the pages as the PDF and the Word file will carry them. No quotation number is used up by a preview.
  void _preview() {
    _readFields();
    showQuotationPreview(context, Quotation.build(q), short: widget.short);
  }

  Future<void> _go(bool word) async {
    if (!_check()) return;
    if (q.quoteNumber.isEmpty) {
      setState(() {
        busy = true;
        msg = 'Getting the quotation number...';
        msgErr = false;
      });
      q.quoteNumber = await s.issueQuoteNumber();
      if (!mounted) return;
    }
    final quote = Quotation.build(q);
    setState(() {
      busy = true;
      msg = word ? 'Preparing the Word file...' : 'Preparing the PDF...';
      msgErr = false;
    });
    try {
      final saved = word ? await downloadQuotationDocx(quote, short: widget.short) : await downloadQuotationPdf(quote, short: widget.short);
      s.emp.addQuote(QuoteRec(
        id: q.quoteNumber,
        number: q.quoteNumber,
        title: quote.title,
        customer: q.customerName,
        mobile: q.customerMobile,
        place: q.sitePlace,
        kwp: quote.capacityKwp,
        net: quote.netPayable,
        createdMs: DateTime.now().millisecondsSinceEpoch,
        data: q.toJson(),
      ));
      await _keepInLead(saved, word);
      if (!mounted) return;
      setState(() {
        busy = false;
        msgErr = false;
        msg = saved.isEmpty ? 'Ready. ${word ? 'Word' : 'PDF'} file created.' : 'Saved in the app (Quotations folder). Choose where to keep or send it.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        msgErr = true;
        msg = 'Could not create the file: $e';
      });
    }
  }

  /// The file also goes into the lead's Documents, so the quotation is kept with the rest of the job.
  Future<void> _keepInLead(String path, bool word) async {
    final id = widget.leadId;
    if (id == null || path.isEmpty || kIsWeb || s.emp.leadById(id) == null) return;
    try {
      final size = await File(path).length();
      final name = path.split(RegExp(r'[\\/]')).last;
      final safe = q.quoteNumber.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
      s.emp.addLeadDoc(id, LeadDoc(id: 'q-$safe-${word ? 'docx' : 'pdf'}', key: 'quotation', name: name, mime: mimeFromName(name), size: size, ms: DateTime.now().millisecondsSinceEpoch, ref: path));
    } catch (_) {
      // the quotation itself is made; keeping a copy in the lead is a bonus
    }
  }

  /// Asks Proposal or DPR, then sends that version to WhatsApp.
  Future<void> _whatsapp() async {
    if (!_check()) return;
    final proposal = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _KindPicker(suggestProposal: widget.short),
    );
    if (proposal == null || !mounted) return;
    if (q.quoteNumber.isEmpty) {
      setState(() {
        busy = true;
        msg = 'Getting the quotation number...';
        msgErr = false;
      });
      q.quoteNumber = await s.issueQuoteNumber();
      if (!mounted) return;
    }
    final quote = Quotation.build(q);
    setState(() {
      busy = true;
      msg = proposal ? 'Preparing the Proposal...' : 'Preparing the DPR...';
      msgErr = false;
    });
    try {
      final r = await whatsAppSharer(quote, proposal: proposal);
      s.emp.addQuote(QuoteRec(
        id: q.quoteNumber,
        number: q.quoteNumber,
        title: quote.title,
        customer: q.customerName,
        mobile: q.customerMobile,
        place: q.sitePlace,
        kwp: quote.capacityKwp,
        net: quote.netPayable,
        createdMs: DateTime.now().millisecondsSinceEpoch,
        data: q.toJson(),
      ));
      await _keepInLead(r.savedPath, false);
      if (!mounted) return;
      setState(() {
        busy = false;
        msgErr = false;
        msg = r.attachByHand
            ? 'The ${proposal ? 'Proposal' : 'DPR'} PDF is saved. WhatsApp is open with the message. Attach the saved PDF there and send.'
            : 'The ${proposal ? 'Proposal' : 'DPR'} is ready. Choose WhatsApp, then the customer, and send.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        msgErr = true;
        msg = 'Could not prepare the file: $e';
      });
    }
  }

  Widget _row(String k, String v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(k, style: TextStyle(color: C.mute, fontWeight: FontWeight.w600, fontSize: 13))),
          Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w700, fontSize: 13.5, color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final quote = Quotation.build(q);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
        children: [
          Row(children: [
            Container(width: 42, height: 42, decoration: BoxDecoration(color: C.chipSun, shape: BoxShape.circle), child: Icon(Icons.description_outlined, color: C.orange)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.short ? 'Proposal' : 'Quotation', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                Text(q.quoteNumber.isEmpty ? 'Number is given when you download' : q.quoteNumber, style: TextStyle(color: C.mute, fontSize: 12.5)),
              ]),
            ),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
          const FieldLabel('Customer name', icon: Icons.person_outline),
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: plainField(), onChanged: (_) => setState(() {})),
          const FieldLabel('Mobile number', icon: Icons.phone_outlined),
          TextField(
            controller: mobile,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')), LengthLimitingTextInputFormatter(14)],
            decoration: plainField(),
          ),
          const FieldLabel('Site place', icon: Icons.location_on_outlined),
          TextField(controller: place, textCapitalization: TextCapitalization.words, decoration: plainField().copyWith(hintText: 'Area, city'), onChanged: (_) => setState(() {})),
          const FieldLabel('Project name (leave empty for automatic)', icon: Icons.solar_power_outlined),
          TextField(
            controller: title,
            decoration: plainField().copyWith(hintText: autoPlantTitle(name.text, q.capacityKwp, q.moduleStandard, q.systemType)),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            key: const ValueKey('gst-switch'),
            contentPadding: EdgeInsets.zero,
            value: q.gstOn,
            onChanged: busy ? null : (v) => setState(() => q.gstOn = v),
            title: Text('GST ${trimNum(q.gstPercent)}%', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
            subtitle: Text(q.gstOn ? 'On: the GST is inside the rate per kW and shown in the price schedule.' : 'Off: the price schedule shows no GST.', style: TextStyle(color: C.mute, fontSize: 12)),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.line)),
            child: Column(children: [
              _row('System size', '${quote.capacityKwp.toStringAsFixed(2)} kWp (${q.panelCount} x ${q.panelWp} Wp)'),
              _row(q.gstOn ? 'Gross cost (incl. GST)' : 'Total cost (without GST)', inr(quote.grossCost)),
              _row('PM Surya Ghar subsidy', quote.subsidy > 0 ? '- ${inr(quote.subsidy)}' : 'Not applicable', color: quote.subsidy > 0 ? C.green : null),
              _row('Net payable', inr(quote.netPayable), bold: true, color: C.orange),
              _row('Generation per year', '${groupIndian(quote.annualGen)} kWh'),
              _row('Payback', quote.payback == null ? '-' : '${fmt1(quote.payback!)} years'),
            ]),
          ),
          if (msg.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (msgErr ? C.red : C.green).withValues(alpha: .1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: (msgErr ? C.red : C.green).withValues(alpha: .45)),
              ),
              child: Text(msg, style: TextStyle(color: msgErr ? C.red : C.green, fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            key: const ValueKey('quote-preview'),
            onPressed: busy ? null : _preview,
            icon: const Icon(Icons.visibility_outlined, size: 20),
            label: const Text('Preview PDF and Word', style: TextStyle(fontWeight: FontWeight.w800)),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              foregroundColor: C.text,
              side: BorderSide(color: C.line),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: busy ? null : () => _go(false),
                icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white)) : const Icon(Icons.picture_as_pdf_outlined, size: 20),
                label: const Text('PDF', style: TextStyle(fontWeight: FontWeight.w800)),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: C.orange, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: busy ? null : () => _go(true),
                icon: const Icon(Icons.article_outlined, size: 20),
                label: const Text('Word (.docx)', style: TextStyle(fontWeight: FontWeight.w800)),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: C.blue, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const ValueKey('quote-whatsapp'),
            onPressed: busy ? null : _whatsapp,
            icon: const Icon(Icons.send_rounded, size: 20),
            label: const Text('Share on WhatsApp', style: TextStyle(fontWeight: FontWeight.w800)),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: const Color(0xFF25D366), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
          ),
          const SizedBox(height: 8),
          Text(widget.short ? '5-page proposal: cover, proposal page, price schedule, scope and closing page. PDF and Word carry the same numbers.' : '7-page quotation: your cover page, then 6 pages on the Gensolar letterhead. PDF and Word carry the same numbers.', textAlign: TextAlign.center, style: TextStyle(color: C.mute, fontSize: 11.5)),
        ],
      ),
    );
  }
}

/// "What do you want to send?" Proposal (short) or DPR (full). The one that fits where the person came from is marked.
class _KindPicker extends StatelessWidget {
  final bool suggestProposal;
  const _KindPicker({required this.suggestProposal});

  Widget _tile(BuildContext context, {required Key k, required IconData icon, required String title, required String sub, required bool proposal, required bool suggested}) {
    return InkWell(
      key: k,
      borderRadius: BorderRadius.circular(18),
      onTap: () => Navigator.pop(context, proposal),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: suggested ? C.orange.withValues(alpha: .08) : C.card2,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: suggested ? C.orange : C.line, width: suggested ? 1.6 : 1),
        ),
        child: Row(children: [
          Container(width: 44, height: 44, decoration: BoxDecoration(color: C.chipSun, shape: BoxShape.circle), child: Icon(icon, color: C.orange)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                if (suggested) ...[const SizedBox(width: 8), Tag('Suggested', C.orange)],
              ]),
              const SizedBox(height: 2),
              Text(sub, style: TextStyle(color: C.mute, fontSize: 12.5)),
            ]),
          ),
          Icon(Icons.chevron_right, color: C.mute),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Expanded(child: Text('What do you want to send?', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
          const SizedBox(height: 8),
          _tile(context, k: const ValueKey('wa-proposal'), icon: Icons.description_outlined, title: 'Proposal', sub: 'Short version, 5 pages: cover, proposal, price, scope and closing page.', proposal: true, suggested: suggestProposal),
          const SizedBox(height: 10),
          _tile(context, k: const ValueKey('wa-dpr'), icon: Icons.menu_book_outlined, title: 'DPR', sub: 'Full detailed quotation, 7 pages, on the Gensolar letterhead.', proposal: false, suggested: !suggestProposal),
        ]),
      ),
    );
  }
}
