import 'dart:math' as math;
import 'quotation.dart';

/// Turns the quotation request that Veera's AI prepared (name, place, size and a few choices, already checked on the
/// laptop server) into the same [QuotationInput] the "Give a Quotation" form makes.
///
/// The AI never supplies money amounts except a rate per kW the employee stated: every price, the subsidy, the
/// savings and the payback come from the app's own quotation engine, exactly as for a quotation made by hand.
///
/// [tariffFor] gives the rupees per unit for a connection category ('residential', 'commercial', 'industrial') and
/// the monthly units; [yieldPerKwDay] is the place's kWh per kW per day.
QuotationInput? quotationFromVeera(
  Map<String, dynamic> a, {
  required double Function(String category, double units) tariffFor,
  required double yieldPerKwDay,
  List<double>? monthlyYield,
}) {
  String text(String k) => '${a[k] ?? ''}'.trim();
  final name = text('customerName');
  final place = text('sitePlace');
  final kw = a['capacityKw'] is num ? (a['capacityKw'] as num).toDouble() : 0.0;
  if (name.isEmpty || place.isEmpty || kw < 0.5) return null;

  String choice(String k, List<String> allowed, String def) => allowed.contains(text(k)) ? text(k) : def;
  final category = choice('consumerCategory', const ['Residential', 'Commercial', 'Industrial'], 'Residential');
  final standard = choice('moduleStandard', const ['DCR', 'Non-DCR'], 'DCR');
  final system = choice('systemType', const ['On-Grid', 'Hybrid', 'Off-Grid'], 'On-Grid');
  final phase = choice('phaseType', const ['1-Phase', '3-Phase'], kw > 5 ? '3-Phase' : '1-Phase');
  const panelWp = 540;
  final panels = math.max(1, (kw * 1000 / panelWp).ceil());
  final units = a['monthlyUnits'] is num && (a['monthlyUnits'] as num) > 0 ? (a['monthlyUnits'] as num).toDouble() : (kw * 120).roundToDouble();
  final rate = a['ratePerKw'] is num && (a['ratePerKw'] as num) > 0 ? (a['ratePerKw'] as num).toDouble() : defaultRatePerKw(kw, standard, system);
  return QuotationInput(
    customerName: name,
    customerMobile: text('customerMobile'),
    sitePlace: place,
    usc: text('usc'),
    consumerCategory: category,
    moduleStandard: standard,
    systemType: system,
    phaseType: phase,
    panelWp: panelWp,
    panelCount: panels,
    ratePerKw: rate,
    gstOn: a['gstOn'] is bool ? a['gstOn'] as bool : true,
    subsidy: a['subsidy'] is bool ? a['subsidy'] as bool : category == 'Residential',
    monthlyUnits: units,
    tariff: double.parse(tariffFor(category.toLowerCase(), units).toStringAsFixed(2)).clamp(0.1, 100).toDouble(),
    yieldPerKwDay: yieldPerKwDay.clamp(1, 7).toDouble(),
    monthlyYield: monthlyYield,
  );
}
