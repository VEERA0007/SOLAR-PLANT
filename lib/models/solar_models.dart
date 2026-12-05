class WeatherCondition {
  final String city;
  final double latitude;
  final double longitude;
  final double temperatureC;
  final double cloudCoverPercent;
  final double uvIndex;
  final String weatherDescription;
  final double globalHorizontalIrradianceWpm2;
  final double peakSunHoursEstimated;
  final String sunrise;
  final String sunset;
  final bool isLive;
  final String lastUpdated;

  const WeatherCondition({
    this.city = 'Hyderabad, Telangana',
    this.latitude = 17.4126,
    this.longitude = 78.4482,
    this.temperatureC = 29.0,
    this.cloudCoverPercent = 18.0,
    this.uvIndex = 7.6,
    this.weatherDescription = 'Clear / Optimal Sun',
    this.globalHorizontalIrradianceWpm2 = 880.0,
    this.peakSunHoursEstimated = 5.5,
    this.sunrise = '06:15',
    this.sunset = '18:25',
    this.isLive = false,
    this.lastUpdated = 'Initialising...',
  });
}

class MonthlyBillRecord {
  final String month;
  final String shortLabel;
  final double unitsKwh;
  final double billAmountInr;

  const MonthlyBillRecord({
    required this.month,
    required this.shortLabel,
    required this.unitsKwh,
    required this.billAmountInr,
  });

  Map<String, dynamic> toJson() => {
        'month': month,
        'shortLabel': shortLabel,
        'unitsKwh': unitsKwh,
        'billAmountInr': billAmountInr,
      };

  factory MonthlyBillRecord.fromJson(Map<String, dynamic> j) => MonthlyBillRecord(
        month: (j['month'] as String?) ?? '',
        shortLabel: (j['shortLabel'] as String?) ?? '',
        unitsKwh: (j['unitsKwh'] as num?)?.toDouble() ?? 0,
        billAmountInr: (j['billAmountInr'] as num?)?.toDouble() ?? 0,
      );
}

class UscHistoryEntry {
  final String id;
  final String uscNumber;
  final String stateId;
  final String stateName;
  final String discomName;
  final String consumerName;
  final double avgMonthlyUnits;
  final double avgMonthlyBill;
  final double sanctionedLoadKw;
  final List<MonthlyBillRecord> months;
  final String timestampIso;

  const UscHistoryEntry({
    required this.id,
    required this.uscNumber,
    required this.stateId,
    required this.stateName,
    required this.discomName,
    required this.consumerName,
    required this.avgMonthlyUnits,
    required this.avgMonthlyBill,
    this.sanctionedLoadKw = 4.0,
    this.months = const [],
    required this.timestampIso,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'uscNumber': uscNumber,
        'stateId': stateId,
        'stateName': stateName,
        'discomName': discomName,
        'consumerName': consumerName,
        'avgMonthlyUnits': avgMonthlyUnits,
        'avgMonthlyBill': avgMonthlyBill,
        'sanctionedLoadKw': sanctionedLoadKw,
        'months': months.map((m) => m.toJson()).toList(),
        'timestampIso': timestampIso,
      };

  factory UscHistoryEntry.fromJson(Map<String, dynamic> j) => UscHistoryEntry(
        id: (j['id'] as String?) ?? '',
        uscNumber: (j['uscNumber'] as String?) ?? '',
        stateId: (j['stateId'] as String?) ?? 'telangana',
        stateName: (j['stateName'] as String?) ?? 'Telangana',
        discomName: (j['discomName'] as String?) ?? 'TGSPDCL',
        consumerName: (j['consumerName'] as String?) ?? 'Consumer',
        avgMonthlyUnits: (j['avgMonthlyUnits'] as num?)?.toDouble() ?? 350,
        avgMonthlyBill: (j['avgMonthlyBill'] as num?)?.toDouble() ?? 2800,
        sanctionedLoadKw: (j['sanctionedLoadKw'] as num?)?.toDouble() ?? 4.0,
        months: ((j['months'] as List?) ?? [])
            .map((e) => MonthlyBillRecord.fromJson(e as Map<String, dynamic>))
            .toList(),
        timestampIso: (j['timestampIso'] as String?) ?? '',
      );
}

class EstimatorInputs {
  final String locationName;
  final String state;
  final String discom;
  final String uscNumber;
  final String consumerCategory; // residential, commercial, agricultural
  final String phaseType; // single_phase, three_phase
  final String moduleStandard; // DCR, NON_DCR
  final String systemType; // on-grid, hybrid, off-grid
  final double monthlyUnits;
  final double monthlyBill;
  final double tariffPerKwh;
  final double feedInTariffPerKwh;
  final double peakSunHours;
  final int panelWattageWp;
  final double availableRoofSqft;
  final List<MonthlyBillRecord> monthlyHistory12;

  const EstimatorInputs({
    this.locationName = 'Hyderabad, Telangana',
    this.state = 'Telangana',
    this.discom = 'TGSPDCL',
    this.uscNumber = '',
    this.consumerCategory = 'residential',
    this.phaseType = 'single_phase',
    this.moduleStandard = 'DCR',
    this.systemType = 'on-grid',
    this.monthlyUnits = 360,
    this.monthlyBill = 2880,
    this.tariffPerKwh = 8.0,
    this.feedInTariffPerKwh = 3.1,
    this.peakSunHours = 5.5,
    this.panelWattageWp = 550,
    this.availableRoofSqft = 500,
    this.monthlyHistory12 = const [],
  });

  EstimatorInputs copyWith({
    String? locationName,
    String? state,
    String? discom,
    String? uscNumber,
    String? consumerCategory,
    String? phaseType,
    String? moduleStandard,
    String? systemType,
    double? monthlyUnits,
    double? monthlyBill,
    double? tariffPerKwh,
    double? feedInTariffPerKwh,
    double? peakSunHours,
    int? panelWattageWp,
    double? availableRoofSqft,
    List<MonthlyBillRecord>? monthlyHistory12,
  }) =>
      EstimatorInputs(
        locationName: locationName ?? this.locationName,
        state: state ?? this.state,
        discom: discom ?? this.discom,
        uscNumber: uscNumber ?? this.uscNumber,
        consumerCategory: consumerCategory ?? this.consumerCategory,
        phaseType: phaseType ?? this.phaseType,
        moduleStandard: moduleStandard ?? this.moduleStandard,
        systemType: systemType ?? this.systemType,
        monthlyUnits: monthlyUnits ?? this.monthlyUnits,
        monthlyBill: monthlyBill ?? this.monthlyBill,
        tariffPerKwh: tariffPerKwh ?? this.tariffPerKwh,
        feedInTariffPerKwh: feedInTariffPerKwh ?? this.feedInTariffPerKwh,
        peakSunHours: peakSunHours ?? this.peakSunHours,
        panelWattageWp: panelWattageWp ?? this.panelWattageWp,
        availableRoofSqft: availableRoofSqft ?? this.availableRoofSqft,
        monthlyHistory12: monthlyHistory12 ?? this.monthlyHistory12,
      );
}

class ApplianceItem {
  final String id;
  final String name;
  final double watts;
  final int qty;
  final double hoursPerDay;
  final String category;

  const ApplianceItem({
    required this.id,
    required this.name,
    required this.watts,
    required this.qty,
    required this.hoursPerDay,
    this.category = 'General',
  });

  double get dailyKwh => (watts * qty * hoursPerDay) / 1000.0;
  double get connectedKw => (watts * qty) / 1000.0;

  ApplianceItem copyWith({int? qty, double? hoursPerDay, double? watts}) => ApplianceItem(
        id: id,
        name: name,
        watts: watts ?? this.watts,
        qty: qty ?? this.qty,
        hoursPerDay: hoursPerDay ?? this.hoursPerDay,
        category: category,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'watts': watts,
        'qty': qty,
        'hoursPerDay': hoursPerDay,
        'category': category,
      };

  factory ApplianceItem.fromJson(Map<String, dynamic> j) => ApplianceItem(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        watts: (j['watts'] as num?)?.toDouble() ?? 100,
        qty: (j['qty'] as num?)?.toInt() ?? 1,
        hoursPerDay: (j['hoursPerDay'] as num?)?.toDouble() ?? 4,
        category: (j['category'] as String?) ?? 'General',
      );
}

class MaintenanceRecord {
  final String id;
  final String date;
  final String type; // cleaning, inspection, repair
  final String notes;
  final double costInr;
  final String? plantId;

  const MaintenanceRecord({
    required this.id,
    required this.date,
    required this.type,
    required this.notes,
    this.costInr = 0,
    this.plantId,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'type': type,
        'notes': notes,
        'costInr': costInr,
        'plantId': plantId,
      };

  factory MaintenanceRecord.fromJson(Map<String, dynamic> j) => MaintenanceRecord(
        id: (j['id'] as String?) ?? '',
        date: (j['date'] as String?) ?? '',
        type: (j['type'] as String?) ?? 'cleaning',
        notes: (j['notes'] as String?) ?? '',
        costInr: (j['costInr'] as num?)?.toDouble() ?? 0,
        plantId: j['plantId'] as String?,
      );
}

class GenSolarBomItem {
  final int slNo;
  final String component;
  final String specification;
  final String make;
  final String qty;

  const GenSolarBomItem({
    required this.slNo,
    required this.component,
    required this.specification,
    required this.make,
    required this.qty,
  });
}

const List<ApplianceItem> kDefaultAppliances = [
  ApplianceItem(id: 'ac1', name: '1.5 Ton Inverter AC', watts: 1450, qty: 1, hoursPerDay: 5, category: 'Cooling'),
  ApplianceItem(id: 'fridge', name: 'Double-Door Refrigerator', watts: 180, qty: 1, hoursPerDay: 14, category: 'Kitchen'),
  ApplianceItem(id: 'fans', name: 'BLDC Ceiling Fans', watts: 35, qty: 4, hoursPerDay: 10, category: 'Cooling'),
  ApplianceItem(id: 'lights', name: 'LED Tube & Panel Lights', watts: 18, qty: 8, hoursPerDay: 6, category: 'Lighting'),
  ApplianceItem(id: 'tv', name: 'Smart LED TV + Wi-Fi', watts: 95, qty: 1, hoursPerDay: 6, category: 'Electronics'),
  ApplianceItem(id: 'wash', name: 'Washing Machine', watts: 500, qty: 1, hoursPerDay: 1, category: 'Utility'),
  ApplianceItem(id: 'geyser', name: 'Water Heater / Geyser', watts: 2000, qty: 1, hoursPerDay: 0.5, category: 'Heating'),
];
