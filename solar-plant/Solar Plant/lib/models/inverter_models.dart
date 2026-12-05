enum InverterBrandId { soliscloud, solarman, growatt, sungrow, goodwe }

const Map<InverterBrandId, String> kInverterBrandShort = {
  InverterBrandId.soliscloud: 'SolisCloud',
  InverterBrandId.solarman: 'Solarman',
  InverterBrandId.growatt: 'Growatt',
  InverterBrandId.sungrow: 'Sungrow',
  InverterBrandId.goodwe: 'GoodWe',
};

const Map<InverterBrandId, String> kInverterBrandSub = {
  InverterBrandId.soliscloud: 'Ginlong Solis (www.soliscloud.com)',
  InverterBrandId.solarman: 'Deye, V-Sole, KSolare, Sofar, Polycab',
  InverterBrandId.growatt: 'ShineServer / ShinePhone',
  InverterBrandId.sungrow: 'iSolarCloud (isolarcloud.com)',
  InverterBrandId.goodwe: 'SEMS Portal (www.semsportal.com)',
};

class InverterExtendedTelemetry {
  final String? inverterStatus;
  final String? inverterStatusText;
  final String? inverterModel;
  final String? firmwareVersion;
  final String? loggerStatus;
  final double? inverterTempC;
  final double? gridVoltageV;
  final double? gridVoltageS;
  final double? gridVoltageT;
  final double? acCurrentA;
  final double? gridFrequencyHz;
  final double? batterySocPct;
  final int pvStringCount;
  final String? faultCode;
  final String? faultMessage;

  const InverterExtendedTelemetry({
    this.inverterStatus,
    this.inverterStatusText,
    this.inverterModel,
    this.firmwareVersion,
    this.loggerStatus,
    this.inverterTempC,
    this.gridVoltageV,
    this.gridVoltageS,
    this.gridVoltageT,
    this.acCurrentA,
    this.gridFrequencyHz,
    this.batterySocPct,
    this.pvStringCount = 0,
    this.faultCode,
    this.faultMessage,
  });

  Map<String, dynamic> toJson() => {
        'inverterStatus': inverterStatus,
        'inverterStatusText': inverterStatusText,
        'inverterModel': inverterModel,
        'firmwareVersion': firmwareVersion,
        'loggerStatus': loggerStatus,
        'inverterTempC': inverterTempC,
        'gridVoltageV': gridVoltageV,
        'gridVoltageS': gridVoltageS,
        'gridVoltageT': gridVoltageT,
        'acCurrentA': acCurrentA,
        'gridFrequencyHz': gridFrequencyHz,
        'batterySocPct': batterySocPct,
        'pvStringCount': pvStringCount,
        'faultCode': faultCode,
        'faultMessage': faultMessage,
      };

  factory InverterExtendedTelemetry.fromJson(Map<String, dynamic> j) => InverterExtendedTelemetry(
        inverterStatus: j['inverterStatus'] as String?,
        inverterStatusText: j['inverterStatusText'] as String?,
        inverterModel: j['inverterModel'] as String?,
        firmwareVersion: j['firmwareVersion'] as String?,
        loggerStatus: j['loggerStatus'] as String?,
        inverterTempC: (j['inverterTempC'] as num?)?.toDouble(),
        gridVoltageV: (j['gridVoltageV'] as num?)?.toDouble(),
        gridVoltageS: (j['gridVoltageS'] as num?)?.toDouble(),
        gridVoltageT: (j['gridVoltageT'] as num?)?.toDouble(),
        acCurrentA: (j['acCurrentA'] as num?)?.toDouble(),
        gridFrequencyHz: (j['gridFrequencyHz'] as num?)?.toDouble(),
        batterySocPct: (j['batterySocPct'] as num?)?.toDouble(),
        pvStringCount: (j['pvStringCount'] as num?)?.toInt() ?? 0,
        faultCode: j['faultCode'] as String?,
        faultMessage: j['faultMessage'] as String?,
      );
}

class InverterPlantProfile {
  final String id;
  final InverterBrandId brand;
  final String plantName;
  final String? stationId;
  final String? inverterSerial;
  final String? loggerSerial;
  final double installedCapacityKwp;
  final double exportTariffInr;
  final bool hasSyncedData;
  final String todayDateKey;
  final double todayGenKwh;
  final double livePowerKw;
  final double? todayUsageKwh;
  final double? todayExportKwh;
  final double? todayImportKwh;
  final double? lifetimeKwh;
  final bool hasSmartMeter;
  final String lastSyncedAtIso;
  final String lastSyncedAtIst;
  final String? statusNote;
  final InverterExtendedTelemetry? extendedTelemetry;

  const InverterPlantProfile({
    required this.id,
    required this.brand,
    required this.plantName,
    this.stationId,
    this.inverterSerial,
    this.loggerSerial,
    required this.installedCapacityKwp,
    this.exportTariffInr = 3.1,
    this.hasSyncedData = true,
    required this.todayDateKey,
    this.todayGenKwh = 0,
    this.livePowerKw = 0,
    this.todayUsageKwh,
    this.todayExportKwh,
    this.todayImportKwh,
    this.lifetimeKwh,
    this.hasSmartMeter = false,
    required this.lastSyncedAtIso,
    required this.lastSyncedAtIst,
    this.statusNote,
    this.extendedTelemetry,
  });

  String get brandLabel => kInverterBrandShort[brand] ?? brand.name.toUpperCase();

  Map<String, dynamic> toJson() => {
        'id': id,
        'brand': brand.name,
        'plantName': plantName,
        'stationId': stationId,
        'inverterSerial': inverterSerial,
        'loggerSerial': loggerSerial,
        'installedCapacityKwp': installedCapacityKwp,
        'exportTariffInr': exportTariffInr,
        'hasSyncedData': hasSyncedData,
        'todayDateKey': todayDateKey,
        'todayGenKwh': todayGenKwh,
        'livePowerKw': livePowerKw,
        'todayUsageKwh': todayUsageKwh,
        'todayExportKwh': todayExportKwh,
        'todayImportKwh': todayImportKwh,
        'lifetimeKwh': lifetimeKwh,
        'hasSmartMeter': hasSmartMeter,
        'lastSyncedAtIso': lastSyncedAtIso,
        'lastSyncedAtIst': lastSyncedAtIst,
        'statusNote': statusNote,
        'extendedTelemetry': extendedTelemetry?.toJson(),
      };

  factory InverterPlantProfile.fromJson(Map<String, dynamic> j) => InverterPlantProfile(
        id: (j['id'] as String?) ?? '',
        brand: InverterBrandId.values.firstWhere(
          (b) => b.name == j['brand'],
          orElse: () => InverterBrandId.soliscloud,
        ),
        plantName: (j['plantName'] as String?) ?? 'Solar Plant',
        stationId: j['stationId'] as String?,
        inverterSerial: j['inverterSerial'] as String?,
        loggerSerial: j['loggerSerial'] as String?,
        installedCapacityKwp: (j['installedCapacityKwp'] as num?)?.toDouble() ?? 3.3,
        exportTariffInr: (j['exportTariffInr'] as num?)?.toDouble() ?? 3.1,
        hasSyncedData: (j['hasSyncedData'] as bool?) ?? true,
        todayDateKey: (j['todayDateKey'] as String?) ?? '',
        todayGenKwh: (j['todayGenKwh'] as num?)?.toDouble() ?? 0,
        livePowerKw: (j['livePowerKw'] as num?)?.toDouble() ?? 0,
        todayUsageKwh: (j['todayUsageKwh'] as num?)?.toDouble(),
        todayExportKwh: (j['todayExportKwh'] as num?)?.toDouble(),
        todayImportKwh: (j['todayImportKwh'] as num?)?.toDouble(),
        lifetimeKwh: (j['lifetimeKwh'] as num?)?.toDouble(),
        hasSmartMeter: (j['hasSmartMeter'] as bool?) ?? false,
        lastSyncedAtIso: (j['lastSyncedAtIso'] as String?) ?? '',
        lastSyncedAtIst: (j['lastSyncedAtIst'] as String?) ?? '',
        statusNote: j['statusNote'] as String?,
        extendedTelemetry: j['extendedTelemetry'] is Map<String, dynamic>
            ? InverterExtendedTelemetry.fromJson(j['extendedTelemetry'] as Map<String, dynamic>)
            : null,
      );
}

class InverterDailyLog {
  final String dateKey;
  final String plantId;
  final double generationKwh;
  final double? consumptionKwh;
  final double? peakPowerKw;

  const InverterDailyLog({
    required this.dateKey,
    required this.plantId,
    required this.generationKwh,
    this.consumptionKwh,
    this.peakPowerKw,
  });

  Map<String, dynamic> toJson() => {
        'dateKey': dateKey,
        'plantId': plantId,
        'generationKwh': generationKwh,
        'consumptionKwh': consumptionKwh,
        'peakPowerKw': peakPowerKw,
      };

  factory InverterDailyLog.fromJson(Map<String, dynamic> j) => InverterDailyLog(
        dateKey: (j['dateKey'] as String?) ?? '',
        plantId: (j['plantId'] as String?) ?? '',
        generationKwh: (j['generationKwh'] as num?)?.toDouble() ?? 0,
        consumptionKwh: (j['consumptionKwh'] as num?)?.toDouble(),
        peakPowerKw: (j['peakPowerKw'] as num?)?.toDouble(),
      );
}

enum OmAlertSeverity { critical, warning, info }

class FleetOmAlert {
  final String id;
  final String plantId;
  final String plantName;
  final String brandLabel;
  final double capacityKwp;
  final OmAlertSeverity severity;
  final String category; // fault, offline, temperature, grid_voltage, performance, maintenance
  final String title;
  final String detail;
  final String? metricValue;
  final String detectedAtLabel;
  final String recommendedAction;

  const FleetOmAlert({
    required this.id,
    required this.plantId,
    required this.plantName,
    required this.brandLabel,
    required this.capacityKwp,
    required this.severity,
    required this.category,
    required this.title,
    required this.detail,
    this.metricValue,
    required this.detectedAtLabel,
    required this.recommendedAction,
  });
}

/// Synchronized Inverter Model & Specification formatter (matches web app exactly)
String formatInverterModelAndSpec(InverterPlantProfile? plant) {
  if (plant == null) return 'Not Connected';
  final brandShort = plant.brandLabel;
  final ext = plant.extendedTelemetry;
  final rawModel = ext?.inverterModel?.trim() ?? '';
  final capText = plant.installedCapacityKwp > 0
      ? '${plant.installedCapacityKwp.toStringAsFixed(plant.installedCapacityKwp % 1 == 0 ? 0 : 2)} kW'
      : '';
  final hasThreePhase = (ext?.gridVoltageS ?? 0) > 0 && (ext?.gridVoltageT ?? 0) > 0;
  final phaseLabel = hasThreePhase
      ? '3-Phase'
      : (ext?.gridVoltageV ?? 0) > 0
          ? '1-Phase'
          : '';
  final modeLabel = ext?.batterySocPct != null ? 'Hybrid' : 'On-Grid';

  final parts = <String>[];
  if (rawModel.isNotEmpty) {
    final hasBrand = rawModel.toLowerCase().contains(brandShort.toLowerCase());
    parts.add(hasBrand ? rawModel : '$brandShort $rawModel');
  } else {
    parts.add('$brandShort ${capText.isNotEmpty ? '$capText ' : ''}$modeLabel Inverter'.trim());
  }
  if (capText.isNotEmpty && !parts.first.toLowerCase().contains('kw')) {
    parts.add(capText);
  }
  if (phaseLabel.isNotEmpty) parts.add(phaseLabel);
  if ((ext?.pvStringCount ?? 0) > 0) {
    parts.add('${ext!.pvStringCount} MPPT/PV String${ext.pvStringCount > 1 ? 's' : ''}');
  }
  if (ext?.firmwareVersion != null && ext!.firmwareVersion!.isNotEmpty) {
    parts.add('FW ${ext.firmwareVersion}');
  }
  return parts.join(' · ');
}

String formatInverterModelShort(InverterPlantProfile? plant) {
  if (plant == null) return 'Not Connected';
  final brandShort = plant.brandLabel;
  final rawModel = plant.extendedTelemetry?.inverterModel?.trim() ?? '';
  if (rawModel.isNotEmpty) {
    return rawModel.toLowerCase().contains(brandShort.toLowerCase())
        ? rawModel
        : '$brandShort $rawModel';
  }
  final cap = plant.installedCapacityKwp > 0
      ? ' ${plant.installedCapacityKwp.toStringAsFixed(plant.installedCapacityKwp % 1 == 0 ? 0 : 1)}kW'
      : '';
  return '$brandShort$cap Inverter';
}
