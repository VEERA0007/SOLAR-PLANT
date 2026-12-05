import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/quotation_export_service.dart';
import '../services/solar_math.dart';
import '../state/app_state.dart';
import '../widgets/rooftop_map_widget.dart';

/// Employee Solar Estimator, USC Lookup (with History ONLY shown when selected),
/// HD Rooftop Satellite Designer, Month-wise + 25-Year Charts, and Unified 10-Page PDF/Word Export Studio.
class EstimatorScreen extends StatefulWidget {
  final AppState state;
  const EstimatorScreen({super.key, required this.state});

  @override
  State<EstimatorScreen> createState() => _EstimatorScreenState();
}

class _EstimatorScreenState extends State<EstimatorScreen> {
  final _uscCtrl = TextEditingController();
  final _unitsCtrl = TextEditingController();
  final _plantTitleCtrl = TextEditingController();
  final _customerNameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _placeCtrl = TextEditingController();

  bool _fetchingUsc = false;
  bool _exporting = false;
  String? _uscMsg;

  @override
  void initState() {
    super.initState();
    final inp = widget.state.estimatorInputs;
    _uscCtrl.text = inp.uscNumber;
    _unitsCtrl.text = inp.monthlyUnits.round().toString();
    _placeCtrl.text = inp.locationName;
  }

  @override
  void dispose() {
    _uscCtrl.dispose();
    _unitsCtrl.dispose();
    _plantTitleCtrl.dispose();
    _customerNameCtrl.dispose();
    _mobileCtrl.dispose();
    _placeCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchUsc() async {
    setState(() {
      _fetchingUsc = true;
      _uscMsg = null;
    });
    final inp = widget.state.estimatorInputs;
    final err = await widget.state.lookupAndSaveUsc(
      uscNumber: _uscCtrl.text.trim(),
      stateName: inp.state,
      discomName: inp.discom,
    );
    if (!mounted) return;
    setState(() {
      _fetchingUsc = false;
      _uscMsg = err ?? 'USC bill fetched and synced to Estimator!';
      if (err == null) {
        _unitsCtrl.text = widget.state.estimatorInputs.monthlyUnits.round().toString();
      }
    });
  }

  Future<void> _exportUnified({required bool asWord, required SolarCalculationResult calc}) async {
    setState(() => _exporting = true);
    try {
      final inp = widget.state.estimatorInputs;
      final std = inp.moduleStandard == 'DCR' ? 'DCR' : 'Non-DCR';
      final sys = inp.systemType == 'hybrid'
          ? 'Hybrid'
          : (inp.systemType == 'off-grid' ? 'Off-Grid' : 'On-Grid');
      final cat = inp.consumerCategory[0].toUpperCase() + inp.consumerCategory.substring(1);
      final phase = inp.phaseType == 'three_phase' ? '3-Phase' : '1-Phase';
      final rate = defaultRatePerKwInr(calc.recommendedKwp, std, sys);
      final qNum = 'GS-${DateFormat('yyMMdd-HHmm').format(DateTime.now())}';

      final payload = UnifiedQuotationPayload(
        quoteNumber: qNum,
        dateLabel: DateFormat('dd MMM yyyy').format(DateTime.now()),
        plantTitle: _plantTitleCtrl.text.trim().isEmpty
            ? buildDefaultPlantTitle(calc.recommendedKwp, std, sys)
            : _plantTitleCtrl.text.trim(),
        customerName: _customerNameCtrl.text.trim().isEmpty ? 'Valued Solar Customer' : _customerNameCtrl.text.trim(),
        customerMobile: _mobileCtrl.text.trim().isEmpty ? '+91 90000 00000' : _mobileCtrl.text.trim(),
        sitePlace: _placeCtrl.text.trim().isEmpty ? inp.locationName : _placeCtrl.text.trim(),
        consumerCategory: cat,
        moduleStandard: std,
        systemType: sys,
        phaseType: phase,
        capacityKwp: calc.recommendedKwp,
        panelWattageWp: calc.panelWattageWp,
        panelCount: calc.panelCount,
        ratePerKwInr: rate,
        gstPercent: 8.9,
        subsidyInr: calc.subsidyInr,
        monthlyUsageKwh: inp.monthlyUnits,
        tariffPerKwh: inp.tariffPerKwh,
        peakSunHours: inp.peakSunHours,
        monthlyHistory12: inp.monthlyHistory12,
      );

      if (asWord) {
        await QuotationExportService.exportUnifiedQuotationDocx(payload);
      } else {
        await QuotationExportService.exportUnifiedQuotationPdf(payload);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final inp = state.estimatorInputs;
    final calc = calculateSolarProposal(inp);
    final monthly = build12MonthSeries(
      monthlyGenKwh: calc.monthlyGenKwh,
      monthlyUsageKwh: inp.monthlyUnits,
      history: inp.monthlyHistory12,
    );
    final yearly = build25YearSeries(
      annualGenKwh: calc.annualGenKwh,
      annualUsageKwh: inp.monthlyUnits * 12,
      tariffPerKwh: inp.tariffPerKwh,
    );
    final yearlyPlot = [yearly[0], yearly[4], yearly[9], yearly[14], yearly[19], yearly[24]];
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // 1. USC Lookup & History Selector (ONLY shown in Estimator Tab when selected)
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('DISCOM USC Lookup & Billing Input', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: inp.discom,
                        decoration: const InputDecoration(labelText: 'DISCOM', border: OutlineInputBorder(), isDense: true),
                        items: const ['TGSPDCL', 'TGNPDCL', 'APCPDCL', 'APEPDCL', 'APSPDCL', 'BESCOM', 'MSEDCL', 'TANGEDCO']
                            .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) state.updateEstimatorInputs(inp.copyWith(discom: v));
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _uscCtrl,
                        decoration: const InputDecoration(labelText: 'USC / Consumer Number', border: OutlineInputBorder(), isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _unitsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Avg Monthly Units (kWh)', border: OutlineInputBorder(), isDense: true),
                        onChanged: (v) {
                          final u = double.tryParse(v);
                          if (u != null && u > 0) {
                            state.updateEstimatorInputs(inp.copyWith(monthlyUnits: u, monthlyBill: u * inp.tariffPerKwh));
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _fetchingUsc ? null : _fetchUsc,
                      icon: _fetchingUsc
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.search_rounded, size: 18),
                      label: const Text('Fetch USC'),
                    ),
                  ],
                ),
                if (_uscMsg != null) ...[
                  const SizedBox(height: 6),
                  Text(_uscMsg!, style: const TextStyle(fontSize: 11.5, color: Color(0xFF059669), fontWeight: FontWeight.w600)),
                ],

                // USC History Selector (Shows detailed 12-month history ONLY when a USC number is selected)
                if (state.uscHistory.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: state.uscHistory.any((e) => e.id == state.selectedUscHistoryId) ? state.selectedUscHistoryId : null,
                    decoration: const InputDecoration(
                      labelText: 'Select Saved USC Number to View History',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: state.uscHistory
                        .map((e) => DropdownMenuItem(
                              value: e.id,
                              child: Text('${e.uscNumber} (${e.discomName} · ${e.avgMonthlyUnits.round()} kWh/mo)'),
                            ))
                        .toList(),
                    onChanged: (id) {
                      if (id == null) return;
                      final match = state.uscHistory.firstWhere((e) => e.id == id);
                      state.selectUscHistoryEntry(match);
                      _uscCtrl.text = match.uscNumber;
                      _unitsCtrl.text = match.avgMonthlyUnits.round().toString();
                    },
                  ),
                ],
                const SizedBox(height: 10),

                // System Config Selectors
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('DCR (Subsidy)'),
                      selected: inp.moduleStandard == 'DCR',
                      onSelected: (_) => state.updateEstimatorInputs(inp.copyWith(moduleStandard: 'DCR')),
                    ),
                    ChoiceChip(
                      label: const Text('Non-DCR'),
                      selected: inp.moduleStandard != 'DCR',
                      onSelected: (_) => state.updateEstimatorInputs(inp.copyWith(moduleStandard: 'NON_DCR')),
                    ),
                    ChoiceChip(
                      label: const Text('On-Grid'),
                      selected: inp.systemType == 'on-grid',
                      onSelected: (_) => state.updateEstimatorInputs(inp.copyWith(systemType: 'on-grid')),
                    ),
                    ChoiceChip(
                      label: const Text('Hybrid'),
                      selected: inp.systemType == 'hybrid',
                      onSelected: (_) => state.updateEstimatorInputs(inp.copyWith(systemType: 'hybrid')),
                    ),
                    ChoiceChip(
                      label: const Text('Off-Grid'),
                      selected: inp.systemType == 'off-grid',
                      onSelected: (_) => state.updateEstimatorInputs(inp.copyWith(systemType: 'off-grid')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 2. Sizing & Commercial KPI Summary
        Card(
          elevation: 0,
          color: const Color(0xFF0F2942),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _DarkKpi('Recommended Size', '${calc.recommendedKwp} kWp', '${calc.panelCount} × ${calc.panelWattageWp}Wp'),
                    _DarkKpi('Net Payable', inr.format(calc.netPayableInr), calc.subsidyInr > 0 ? 'After ${inr.format(calc.subsidyInr)} Subsidy' : 'Incl. 8.9% GST'),
                    _DarkKpi('Payback', '${calc.paybackYears} Yrs', '${inr.format(calc.annualSavingsInr)}/yr'),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 3. HD Satellite Rooftop & Shadow Designer (6x8 South-Facing Panels)
        RooftopMapWidget(
          initialLat: state.weather.latitude,
          initialLng: state.weather.longitude,
          panelWattageWp: inp.panelWattageWp,
          onUsableAreaChanged: (sqft) => state.updateEstimatorInputs(inp.copyWith(availableRoofSqft: sqft)),
        ),
        const SizedBox(height: 12),

        // 4. Month-Wise Generation vs Usage Chart
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Month-Wise Generation vs Usage (kWh)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                const Text('Green = Solar Generation  |  Amber = Electricity Usage', style: TextStyle(fontSize: 11, color: Colors.grey)),
                const SizedBox(height: 12),
                SizedBox(
                  height: 190,
                  child: BarChart(
                    BarChartData(
                      gridData: const FlGridData(show: true, drawVerticalLine: false),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 38)),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (v, _) {
                              final idx = v.toInt();
                              if (idx < 0 || idx >= monthly.length) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(monthly[idx].label, style: const TextStyle(fontSize: 9.5)),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: List.generate(
                        monthly.length,
                        (i) => BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(toY: monthly[i].solarKwh, color: const Color(0xFF059669), width: 6, borderRadius: BorderRadius.circular(3)),
                            BarChartRodData(toY: monthly[i].usageKwh, color: Colors.amber.shade700, width: 6, borderRadius: BorderRadius.circular(3)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const Divider(height: 28),

                // 5. Year-Wise 25-Year Generation & Usage Chart (Directly below Month-Wise Graph!)
                const Text('Year-Wise Generation & Usage (25-Year Lifecycle)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                const Text('Navy = Annual Solar Output (kWh)  |  Amber = Projected Demand (kWh)', style: TextStyle(fontSize: 11, color: Colors.grey)),
                const SizedBox(height: 12),
                SizedBox(
                  height: 185,
                  child: BarChart(
                    BarChartData(
                      gridData: const FlGridData(show: true, drawVerticalLine: false),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 44)),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (v, _) {
                              final idx = v.toInt();
                              if (idx < 0 || idx >= yearlyPlot.length) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text('Yr ${yearlyPlot[idx].year}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: List.generate(
                        yearlyPlot.length,
                        (i) => BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(toY: yearlyPlot[i].solarKwh, color: const Color(0xFF0F2942), width: 12, borderRadius: BorderRadius.circular(4)),
                            BarChartRodData(toY: yearlyPlot[i].usageKwh, color: Colors.amber.shade700, width: 12, borderRadius: BorderRadius.circular(4)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 6. Unified 10-Page Gen Solar PDF & Word Export Studio
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: const Color(0xFF059669).withOpacity(0.5)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Download Official 10-Page Gen Solar Quotation', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                const Text('Includes Official Letterhead, 14-Item BOM, Month-wise & 25-Year Graphs (PDF & Word)', style: TextStyle(fontSize: 11.5, color: Colors.grey)),
                const SizedBox(height: 10),
                TextField(controller: _plantTitleCtrl, decoration: const InputDecoration(labelText: 'Plant Title (Optional Custom Header)', border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _customerNameCtrl, decoration: const InputDecoration(labelText: 'Customer Name', border: OutlineInputBorder(), isDense: true))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _mobileCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile Number', border: OutlineInputBorder(), isDense: true))),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(controller: _placeCtrl, decoration: const InputDecoration(labelText: 'Site Place / Location', border: OutlineInputBorder(), isDense: true)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _exporting ? null : () => _exportUnified(asWord: false, calc: calc),
                        icon: const Icon(Icons.picture_as_pdf_rounded),
                        label: const Text('Download 10-Page PDF'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _exporting ? null : () => _exportUnified(asWord: true, calc: calc),
                        icon: const Icon(Icons.description_rounded),
                        label: const Text('Download Word (.docx)'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DarkKpi extends StatelessWidget {
  final String label;
  final String val;
  final String sub;
  const _DarkKpi(this.label, this.val, this.sub);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
          const SizedBox(height: 2),
          Text(val, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
          Text(sub, style: const TextStyle(color: Color(0xFF6EE7B7), fontSize: 10.5)),
        ],
      ),
    );
  }
}
