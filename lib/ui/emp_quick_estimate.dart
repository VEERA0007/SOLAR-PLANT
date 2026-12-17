import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/calc.dart';
import '../core/quotation.dart';
import '../core/store.dart';
import 'emp_quotation.dart';
import 'quotation_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// Quick Estimator: bill or units in, the amount values out in seconds (system size, price, GST, subsidy, net amount).
/// The numbers come from the same engine as the quotation. Its PDF is the 5-page proposal (cover, proposal page, price
/// schedule, scope page, closing page); the full 7-page quotation comes from the Estimator tab and Give a Quotation.
class QuickEstimatePage extends StatefulWidget {
  final AppState state;
  const QuickEstimatePage({super.key, required this.state});
  @override
  State<QuickEstimatePage> createState() => _QuickEstimatePageState();
}

class _QuickEstimatePageState extends State<QuickEstimatePage> {
  bool byBill = true;
  bool dcr = true;
  String category = 'Residential';
  late final TextEditingController amount = TextEditingController(text: '3000');
  late final TextEditingController tariff = TextEditingController(text: widget.state.site.tariff.toStringAsFixed(2));
  final name = TextEditingController();
  final mobile = TextEditingController();
  final place = TextEditingController();

  AppState get s => widget.state;

  @override
  void dispose() {
    for (final c in [amount, tariff, name, mobile, place]) {
      c.dispose();
    }
    super.dispose();
  }

  double _d(TextEditingController c, double def) => double.tryParse(c.text.trim()) ?? def;

  QuotationInput? _input() {
    final a = _d(amount, 0);
    final t = _d(tariff, 0);
    if (a <= 0 || t <= 0) return null;
    final std = dcr ? 'DCR' : 'Non-DCR';
    final e = EstimateInput(
      mode: byBill ? 'bill' : 'units',
      monthlyBill: byBill ? a : 0,
      monthlyUnits: byBill ? 0 : a,
      tariff: t,
      yieldPerKwDay: s.locationYield,
      costPerKw: defaultRatePerKw(4, std, 'On-Grid'),
      category: category == 'Residential' ? 'residential' : 'commercial',
      dcr: dcr,
      subsidy: true,
    );
    final first = calculate(e);
    // price per kW depends on the size, so work it out and calculate once more
    e.costPerKw = defaultRatePerKw(first.kw, std, 'On-Grid');
    final r = calculate(e);
    return quotationFromEstimate(
      e: e,
      r: r,
      customerName: name.text.trim(),
      customerMobile: mobile.text.trim(),
      sitePlace: place.text.trim().isNotEmpty ? place.text.trim() : '',
      consumerCategory: category,
      monthlyYield: monthlyYieldFor(s),
    );
  }

  Widget _toggle(String label, bool on, VoidCallback tap) => Expanded(
        child: GestureDetector(
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? C.orange : C.card2, borderRadius: BorderRadius.circular(14), border: Border.all(color: on ? C.orange : C.line)),
            child: Text(label, style: TextStyle(fontWeight: FontWeight.w800, color: on ? Colors.white : C.text)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final q = _input();
    final quote = q == null ? null : Quotation.build(q);
    final r = quote?.est;
    return Scaffold(
      appBar: AppBar(title: const Text('Quick Estimator', style: TextStyle(fontWeight: FontWeight.w800))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              children: [
                SectionCard(
                  icon: Icons.bolt_outlined,
                  title: 'Customer usage',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      _toggle('Monthly bill', byBill, () => setState(() => byBill = true)),
                      const SizedBox(width: 8),
                      _toggle('Units (kWh)', !byBill, () => setState(() => byBill = false)),
                    ]),
                    FieldLabel(byBill ? 'Average monthly bill (Rs.)' : 'Average monthly units (kWh)'),
                    TextField(
                      controller: amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: plainField(),
                      onChanged: (_) => setState(() {}),
                    ),
                    const FieldLabel('Tariff (Rs. per unit)'),
                    TextField(
                      controller: tariff,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: plainField(),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      _toggle('Residential', category == 'Residential', () => setState(() => category = 'Residential')),
                      const SizedBox(width: 8),
                      _toggle('Commercial', category == 'Commercial', () => setState(() => category = 'Commercial')),
                    ]),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: dcr,
                      onChanged: (v) => setState(() => dcr = v),
                      title: const Text('DCR modules (subsidy eligible)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    ),
                  ]),
                ),
                if (quote == null || r == null)
                  Panel(child: Text('Enter the bill or units to see the estimate.', style: TextStyle(color: C.mute)))
                else ...[
                  _AmountValues(quote: quote),
                  SectionCard(
                    icon: Icons.person_outline,
                    title: 'For the quotation (optional here)',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: plainField().copyWith(hintText: 'Customer name')),
                      const SizedBox(height: 10),
                      TextField(controller: mobile, keyboardType: TextInputType.phone, inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')), LengthLimitingTextInputFormatter(14)], decoration: plainField().copyWith(hintText: 'Mobile number')),
                      const SizedBox(height: 10),
                      TextField(controller: place, textCapitalization: TextCapitalization.words, decoration: plainField().copyWith(hintText: 'Site place')),
                    ]),
                  ),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => showQuotationSheet(context, s, _input()!, short: true),
                        icon: const Icon(Icons.description_outlined, size: 20),
                        label: const Text('PDF / Word', style: TextStyle(fontWeight: FontWeight.w800)),
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: C.orange, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuotationPage(state: s, initial: _input()))),
                        icon: const Icon(Icons.tune, size: 20),
                        label: const Text('Full form', style: TextStyle(fontWeight: FontWeight.w800)),
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text('Estimate only. The PDF is the 5-page proposal. Final design, cost and subsidy depend on the site survey and DISCOM approval.', textAlign: TextAlign.center, style: TextStyle(color: C.mute, fontSize: 11.5)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The amount values only, the same rows as the "Commercial price schedule" of the proposal PDF.
class _AmountValues extends StatelessWidget {
  final Quotation quote;
  const _AmountValues({required this.quote});

  Widget _row(String k, String v, {bool bold = false, Color? color, bool last = false}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: C.line))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(k, style: TextStyle(color: bold ? C.text : C.mute, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, fontSize: 13.5))),
          const SizedBox(width: 10),
          Text(v, style: TextStyle(fontWeight: FontWeight.w800, fontSize: bold ? 17 : 14, color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final p = quote.i;
    final subsidy = quote.subsidy > 0;
    return Panel(
      key: const ValueKey('quick-amounts'),
      radius: 22,
      border: C.orange,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Commercial price schedule (INR)', style: TextStyle(color: C.mute, fontWeight: FontWeight.w700, fontSize: 12.5)),
        const SizedBox(height: 4),
        _row('System size', '${trimNum(quote.capacityKwp)} KW'),
        _row('Basic system price (supply, installation and commissioning)', inr(quote.basicCost)),
        if (p.gstOn) _row('Composite GST (${trimNum(p.gstPercent)}%)', '+ ${inr(quote.gstAmount)}'),
        _row(p.gstOn ? 'Total contract value (inclusive of GST)' : 'Total contract value (excluding GST)', inr(quote.grossCost)),
        _row('Less: PM Surya Ghar central subsidy', subsidy ? '- ${inr(quote.subsidy)}' : 'Not applicable', color: subsidy ? C.green : null),
        _row('Effective net customer investment', inr(quote.netPayable), bold: true, color: C.orange, last: true),
      ]),
    );
  }
}
