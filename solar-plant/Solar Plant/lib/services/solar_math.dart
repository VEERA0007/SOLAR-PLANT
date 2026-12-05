import 'dart:math';
import '../models/solar_models.dart';

class SolarCalculationResult {
  final double recommendedKwp;
  final int panelCount;
  final int panelWattageWp;
  final double roofAreaNeededSqft;
  final double dailyGenKwh;
  final double monthlyGenKwh;
  final double annualGenKwh;
  final double basicCostInr;
  final double gstAmountInr;
  final double grossTurnkeyInr;
  final double subsidyInr;
  final double netPayableInr;
  final double monthlySavingsInr;
  final double annualSavingsInr;
  final double paybackYears;
  final double lifetimeSavings25Yr;
  final double co2AvoidedKgPerYear;

  const SolarCalculationResult({
    required this.recommendedKwp,
    required this.panelCount,
    required this.panelWattageWp,
    required this.roofAreaNeededSqft,
    required this.dailyGenKwh,
    required this.monthlyGenKwh,
    required this.annualGenKwh,
    required this.basicCostInr,
    required this.gstAmountInr,
    required this.grossTurnkeyInr,
    required this.subsidyInr,
    required this.netPayableInr,
    required this.monthlySavingsInr,
    required this.annualSavingsInr,
    required this.paybackYears,
    required this.lifetimeSavings25Yr,
    required this.co2AvoidedKgPerYear,
  });
}

class MonthlyGenUsagePoint {
  final String label;
  final double usageKwh;
  final double solarKwh;

  const MonthlyGenUsagePoint({
    required this.label,
    required this.usageKwh,
    required this.solarKwh,
  });
}

class YearlyGenUsagePoint {
  final int year;
  final double solarKwh;
  final double usageKwh;
  final double cumulativeSavingsInr;

  const YearlyGenUsagePoint({
    required this.year,
    required this.solarKwh,
    required this.usageKwh,
    required this.cumulativeSavingsInr,
  });
}

/// PM Surya Ghar Muft Bijli Yojana DCR Residential Subsidy
double computePmSuryaGharSubsidy({
  required double capacityKwp,
  required String consumerCategory,
  required String moduleStandard,
}) {
  if (consumerCategory.toLowerCase() != 'residential') return 0;
  if (moduleStandard.toUpperCase() != 'DCR') return 0;
  if (capacityKwp < 1.0) return 0;
  if (capacityKwp < 2.0) return 30000;
  if (capacityKwp < 3.0) return 60000;
  return 78000;
}

double defaultRatePerKwInr(double capacityKwp, String moduleStandard, String systemType) {
  double base = moduleStandard.toUpperCase() == 'DCR' ? 62000 : 51000;
  if (capacityKwp >= 10) {
    base -= 7000;
  } else if (capacityKwp >= 5) {
    base -= 4000;
  }
  if (systemType.toLowerCase() == 'hybrid') base += 24000;
  if (systemType.toLowerCase() == 'off-grid') base += 28000;
  return base;
}

String buildDefaultPlantTitle(double capacityKwp, String moduleStandard, String systemType) {
  final kw = capacityKwp % 1 == 0 ? capacityKwp.toStringAsFixed(0) : capacityKwp.toStringAsFixed(1);
  return '$kw kW ${moduleStandard.toUpperCase()} $systemType Rooftop Solar Plant';
}

SolarCalculationResult calculateSolarProposal(EstimatorInputs inputs, {double? overrideKwp}) {
  final rawKwp = overrideKwp ?? max(1.0, (inputs.monthlyUnits / 120.0));
  final recommendedKwp = (rawKwp * 2).round() / 2.0; // nearest 0.5 kW
  final panelW = inputs.panelWattageWp.clamp(400, 750);
  final panelCount = max(2, ((recommendedKwp * 1000) / panelW).ceil());
  final exactKwp = double.parse(((panelCount * panelW) / 1000.0).toStringAsFixed(2));
  final roofAreaSqft = exactKwp * 100.0;

  final dailyGen = exactKwp * (inputs.peakSunHours * 0.76);
  final monthlyGen = dailyGen * 30.0;
  final annualGen = dailyGen * 365.0;

  final rateKw = defaultRatePerKwInr(exactKwp, inputs.moduleStandard, inputs.systemType);
  final basicCost = exactKwp * rateKw;
  final gstAmount = basicCost * 0.089; // 8.9% composite solar GST
  final grossTurnkey = basicCost + gstAmount;
  final subsidy = computePmSuryaGharSubsidy(
    capacityKwp: exactKwp,
    consumerCategory: inputs.consumerCategory,
    moduleStandard: inputs.moduleStandard,
  );
  final netPayable = max(0.0, grossTurnkey - subsidy);

  final tariff = max(3.0, inputs.tariffPerKwh);
  final monthlySav = min(inputs.monthlyUnits, monthlyGen) * tariff +
      max(0.0, monthlyGen - inputs.monthlyUnits) * inputs.feedInTariffPerKwh;
  final annualSav = monthlySav * 12.0;
  final payback = annualSav > 0 ? netPayable / annualSav : 5.0;

  double lifetimeSav = 0;
  for (int y = 1; y <= 25; y++) {
    final deg = pow(0.9945, y - 1).toDouble();
    final esc = pow(1.04, y - 1).toDouble();
    lifetimeSav += annualSav * deg * esc;
  }

  return SolarCalculationResult(
    recommendedKwp: exactKwp,
    panelCount: panelCount,
    panelWattageWp: panelW,
    roofAreaNeededSqft: roofAreaSqft,
    dailyGenKwh: double.parse(dailyGen.toStringAsFixed(1)),
    monthlyGenKwh: monthlyGen.roundToDouble(),
    annualGenKwh: annualGen.roundToDouble(),
    basicCostInr: basicCost.roundToDouble(),
    gstAmountInr: gstAmount.roundToDouble(),
    grossTurnkeyInr: grossTurnkey.roundToDouble(),
    subsidyInr: subsidy.roundToDouble(),
    netPayableInr: netPayable.roundToDouble(),
    monthlySavingsInr: monthlySav.roundToDouble(),
    annualSavingsInr: annualSav.roundToDouble(),
    paybackYears: double.parse(payback.toStringAsFixed(1)),
    lifetimeSavings25Yr: lifetimeSav.roundToDouble(),
    co2AvoidedKgPerYear: (annualGen * 0.82).roundToDouble(),
  );
}

List<MonthlyGenUsagePoint> build12MonthSeries({
  required double monthlyGenKwh,
  required double monthlyUsageKwh,
  List<MonthlyBillRecord> history = const [],
}) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const solarW = [0.92, 1.00, 1.12, 1.16, 1.15, 0.94, 0.84, 0.86, 0.96, 1.02, 0.99, 0.94];
  const usageW = [0.86, 0.90, 1.04, 1.16, 1.24, 1.14, 0.96, 0.94, 0.98, 0.96, 0.92, 0.90];

  if (history.isNotEmpty) {
    final slice = history.length > 12 ? history.sublist(history.length - 12) : history;
    return List.generate(slice.length, (i) {
      final h = slice[i];
      return MonthlyGenUsagePoint(
        label: h.shortLabel.isNotEmpty ? h.shortLabel : months[i % 12],
        usageKwh: max(10, h.unitsKwh.roundToDouble()),
        solarKwh: max(10, (monthlyGenKwh * solarW[i % 12]).roundToDouble()),
      );
    });
  }

  return List.generate(12, (i) {
    return MonthlyGenUsagePoint(
      label: months[i],
      usageKwh: max(10, (monthlyUsageKwh * usageW[i]).roundToDouble()),
      solarKwh: max(10, (monthlyGenKwh * solarW[i]).roundToDouble()),
    );
  });
}

List<YearlyGenUsagePoint> build25YearSeries({
  required double annualGenKwh,
  required double annualUsageKwh,
  required double tariffPerKwh,
}) {
  final out = <YearlyGenUsagePoint>[];
  double cumSav = 0;
  for (int y = 1; y <= 25; y++) {
    final deg = pow(0.9945, y - 1).toDouble();
    final esc = pow(1.04, y - 1).toDouble();
    final gen = (annualGenKwh * deg).roundToDouble();
    final use = (annualUsageKwh * pow(1.015, y - 1)).roundToDouble();
    cumSav += gen * tariffPerKwh * esc;
    out.add(YearlyGenUsagePoint(
      year: y,
      solarKwh: gen,
      usageKwh: use,
      cumulativeSavingsInr: cumSav.roundToDouble(),
    ));
  }
  return out;
}

/// Official 14-Item Gen Solar Bill of Materials (BOM) matching uploaded quotation reference
List<GenSolarBomItem> buildOfficialGenSolarBom({
  required double systemKw,
  required int panelCount,
  required int panelWattageWp,
  required String moduleStandard,
  required String phaseType,
}) {
  final kwStr = systemKw % 1 == 0 ? systemKw.toStringAsFixed(0) : systemKw.toStringAsFixed(1);
  return [
    GenSolarBomItem(
      slNo: 1,
      component: 'Solar PV Modules (${moduleStandard.toUpperCase()})',
      specification: '${panelWattageWp}Wp Mono PERC / N-Type TOPCon Bifacial Half-Cut ALMM',
      make: 'PREMIER / WAAREE',
      qty: '$panelCount Nos',
    ),
    GenSolarBomItem(
      slNo: 2,
      component: 'Grid-Tie Solar Inverter',
      specification: '$kwStr kW $phaseType Dual MPPT, IP65, Wi-Fi Remote Monitoring',
      make: 'Polycab / Solis / Growatt',
      qty: '1 No',
    ),
    const GenSolarBomItem(
      slNo: 3,
      component: 'Module Mounting Structure (MMS)',
      specification: 'Hot-Dip Galvanized GI Elevated / 6x8 South-Tilt Wind-Tested Structure',
      make: 'Gen Solar / Apollo GI',
      qty: '1 Set',
    ),
    const GenSolarBomItem(
      slNo: 4,
      component: 'AC Distribution Box (ACDB)',
      specification: 'IP65 Polycarbonate Enclosure with MCB, Type-II SPD & Isolator',
      make: 'L&T / Schneider / Havells',
      qty: '1 No',
    ),
    const GenSolarBomItem(
      slNo: 5,
      component: 'DC Distribution Box (DCDB)',
      specification: 'IP65 Box with 1000V DC Fuse, Type-II DC SPD & Isolator',
      make: 'Phoenix / Elmex / Sibass',
      qty: '1 No',
    ),
    const GenSolarBomItem(
      slNo: 6,
      component: 'DC Solar Cable (4 sq.mm)',
      specification: 'TUV Certified UV-Resistant Double Insulated Copper Cable (Red/Black)',
      make: 'Polycab / Finolex',
      qty: 'As Required',
    ),
    const GenSolarBomItem(
      slNo: 7,
      component: 'AC Armoured / Flexible Cable',
      specification: 'ISI Marked FRLS Copper/Aluminium Cable from Inverter to ACDB/Meter',
      make: 'Polycab / RR Kabel',
      qty: 'As Required',
    ),
    const GenSolarBomItem(
      slNo: 8,
      component: 'Earthing Kit (AC, DC & LA)',
      specification: '3 Nos Chemical Copper-Bonded Earthing Electrodes with Backfill Compound',
      make: 'True Power / Ashlok',
      qty: '3 Sets',
    ),
    const GenSolarBomItem(
      slNo: 9,
      component: 'Lightning Arrestor (LA)',
      specification: 'ESE / Conventional Copper Spike Lightning Protection System',
      make: 'JMV / True Power',
      qty: '1 Set',
    ),
    const GenSolarBomItem(
      slNo: 10,
      component: 'MC4 Connectors & Lugs',
      specification: 'IP68 Weatherproof Solar DC Connectors, Cable Ties & Ferrule Kit',
      make: 'Elmex / Multi-Contact',
      qty: '1 Lot',
    ),
    const GenSolarBomItem(
      slNo: 11,
      component: 'Conduit Pipes & Cable Trays',
      specification: 'UV-Stabilized PVC Conduits, Saddles, Flexible Pipes & Junction Boxes',
      make: 'Sudhakar / Precision',
      qty: '1 Lot',
    ),
    const GenSolarBomItem(
      slNo: 12,
      component: 'Fasteners & Anchoring Hardware',
      specification: 'SS-304 Stainless Steel Bolts, Anchor Fasteners & Waterproofing Sealant',
      make: 'Hilti / Fischer / SS-304',
      qty: '1 Lot',
    ),
    const GenSolarBomItem(
      slNo: 13,
      component: 'Bi-Directional Net Meter',
      specification: 'DISCOM Approved Smart Net Meter with Calibration & Testing Certificate',
      make: 'L&T / Genus / Secure',
      qty: '1 No',
    ),
    const GenSolarBomItem(
      slNo: 14,
      component: 'Installation, Liaison & Commissioning',
      specification: 'Complete EPC Execution, DISCOM Net-Metering, CEIG & PM Surya Ghar Portal',
      make: 'Gen Solar EPC Team',
      qty: '1 Job',
    ),
  ];
}

/// Haversine distance in meters between two GPS coordinates (for 50m Office Geofence)
double haversineDistanceMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final dLat = (lat2 - lat1) * pi / 180.0;
  final dLon = (lon2 - lon1) * pi / 180.0;
  final a = sin(dLat / 2) * sin(dLat / 2) +
      cos(lat1 * pi / 180.0) * cos(lat2 * pi / 180.0) * sin(dLon / 2) * sin(dLon / 2);
  return r * 2 * atan2(sqrt(a), sqrt(1 - a));
}
