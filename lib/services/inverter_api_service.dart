import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/inverter_models.dart';
import '../models/solar_models.dart';

class InverterSyncResponse {
  final bool ok;
  final String? error;
  final InverterPlantProfile? plant;
  final List<InverterPlantProfile> allPlants;

  const InverterSyncResponse({
    required this.ok,
    this.error,
    this.plant,
    this.allPlants = const [],
  });
}

class UscLookupResponse {
  final bool ok;
  final String? error;
  final UscHistoryEntry? entry;

  const UscLookupResponse({required this.ok, this.error, this.entry});
}

class InverterApiService {
  /// Default backend proxy URL hosting live SolisCloud, Solarman, Growatt, Sungrow, GoodWe & DISCOM USC APIs.
  /// Users can override this in Settings if they self-host the backend.
  static const String defaultBackendBaseUrl =
      'https://ais-dev-ybq5tb4635xswakw3kx5n2-994341374433.asia-east1.run.app';

  static String _todayDateKey() => DateFormat('yyyy-MM-dd').format(DateTime.now());
  static String _istTimeLabel() => DateFormat('dd MMM, hh:mm a').format(DateTime.now());

  static InverterBrandId _parseBrand(String? raw, InverterBrandId fallback) {
    final norm = (raw ?? '').toLowerCase();
    for (final b in InverterBrandId.values) {
      if (b.name == norm) return b;
    }
    return fallback;
  }

  static InverterPlantProfile _mapTelemetryToPlant({
    required Map<String, dynamic> data,
    required InverterBrandId brand,
    required String fallbackName,
    required double fallbackCapacity,
    String? existingId,
  }) {
    final extMap = data['extendedTelemetry'] as Map<String, dynamic>?;
    final ext = InverterExtendedTelemetry(
      inverterStatus: (extMap?['inverterStatus'] ?? data['status'])?.toString(),
      inverterStatusText: (extMap?['inverterStatusText'] ?? data['statusNote'])?.toString(),
      inverterModel: (extMap?['inverterModel'] ?? data['inverterModel'])?.toString(),
      firmwareVersion: (extMap?['firmwareVersion'] ?? data['firmwareVersion'])?.toString(),
      loggerStatus: (extMap?['loggerStatus'] ?? data['loggerStatus'])?.toString(),
      inverterTempC: (extMap?['inverterTempC'] as num?)?.toDouble(),
      gridVoltageV: (extMap?['gridVoltageV'] as num?)?.toDouble(),
      gridVoltageS: (extMap?['gridVoltageS'] as num?)?.toDouble(),
      gridVoltageT: (extMap?['gridVoltageT'] as num?)?.toDouble(),
      acCurrentA: (extMap?['acCurrentA'] as num?)?.toDouble(),
      gridFrequencyHz: (extMap?['gridFrequencyHz'] as num?)?.toDouble(),
      batterySocPct: (extMap?['batterySocPct'] as num?)?.toDouble(),
      pvStringCount: (extMap?['pvStringCount'] as num?)?.toInt() ?? 0,
      faultCode: extMap?['faultCode']?.toString(),
      faultMessage: extMap?['faultMessage']?.toString(),
    );

    final stationId = data['stationId']?.toString();
    final plantId = existingId ??
        '${brand.name}_${(stationId ?? DateTime.now().millisecondsSinceEpoch.toString()).replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '')}';

    return InverterPlantProfile(
      id: plantId,
      brand: _parseBrand(data['brand']?.toString(), brand),
      plantName: (data['stationName'] ?? data['plantName'] ?? fallbackName).toString(),
      stationId: stationId,
      inverterSerial: data['inverterSerial']?.toString(),
      loggerSerial: data['loggerSerial']?.toString(),
      installedCapacityKwp: (data['installedCapacityKwp'] as num?)?.toDouble() ??
          (data['capacityKwp'] as num?)?.toDouble() ??
          fallbackCapacity,
      exportTariffInr: (data['exportTariffInr'] as num?)?.toDouble() ?? 3.1,
      hasSyncedData: true,
      todayDateKey: _todayDateKey(),
      todayGenKwh: (data['todayGenKwh'] as num?)?.toDouble() ?? 0,
      livePowerKw: (data['livePowerKw'] as num?)?.toDouble() ?? 0,
      todayUsageKwh: (data['todayUsageKwh'] as num?)?.toDouble(),
      todayExportKwh: (data['todayExportKwh'] as num?)?.toDouble(),
      todayImportKwh: (data['todayImportKwh'] as num?)?.toDouble(),
      lifetimeKwh: (data['lifetimeKwh'] as num?)?.toDouble(),
      hasSmartMeter: (data['hasSmartMeter'] as bool?) ?? (data['todayUsageKwh'] != null),
      lastSyncedAtIso: DateTime.now().toIso8601String(),
      lastSyncedAtIst: _istTimeLabel(),
      statusNote: data['statusNote']?.toString() ?? 'Live Portal Synced',
      extendedTelemetry: ext,
    );
  }

  /// Sync via Official Manufacturer Portal Website Login (Account Email/Username + Password)
  static Future<InverterSyncResponse> syncViaPortalLogin({
    required String backendBaseUrl,
    required InverterBrandId brand,
    required String account,
    required String password,
    String? stationId,
    String? plantName,
    double capacityKwp = 3.3,
    String? existingPlantId,
  }) async {
    final base = backendBaseUrl.trim().isEmpty
        ? defaultBackendBaseUrl
        : backendBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    try {
      final resp = await http
          .post(
            Uri.parse('$base/api/inverter/portal-sync'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'brand': brand.name,
              'account': account.trim(),
              'password': password,
              if (stationId != null && stationId.trim().isNotEmpty) 'stationId': stationId.trim(),
            }),
          )
          .timeout(const Duration(seconds: 25));

      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode != 200 || body['ok'] == false) {
        return InverterSyncResponse(
          ok: false,
          error: (body['error'] ?? body['message'] ?? 'Portal authentication failed (${resp.statusCode})').toString(),
        );
      }

      final primary = _mapTelemetryToPlant(
        data: body,
        brand: brand,
        fallbackName: plantName?.trim().isNotEmpty == true
            ? plantName!.trim()
            : '${kInverterBrandShort[brand]} Plant',
        fallbackCapacity: capacityKwp,
        existingId: existingPlantId,
      );

      final extraPlants = <InverterPlantProfile>[primary];
      if (body['stations'] is List) {
        for (final s in (body['stations'] as List)) {
          if (s is Map<String, dynamic>) {
            final sid = s['stationId']?.toString() ?? s['id']?.toString();
            if (sid != null && sid != primary.stationId) {
              extraPlants.add(_mapTelemetryToPlant(
                data: s,
                brand: brand,
                fallbackName: (s['stationName'] ?? s['name'] ?? 'Station $sid').toString(),
                fallbackCapacity: (s['capacityKwp'] as num?)?.toDouble() ?? capacityKwp,
              ));
            }
          }
        }
      }

      return InverterSyncResponse(ok: true, plant: primary, allPlants: extraPlants);
    } catch (e) {
      return InverterSyncResponse(
        ok: false,
        error: 'Could not reach inverter sync gateway ($e). Verify backend URL in Settings.',
      );
    }
  }

  /// Sync via Official OpenAPI / API Key Credentials (Key ID + Key Secret / App ID)
  static Future<InverterSyncResponse> syncViaApiCredentials({
    required String backendBaseUrl,
    required InverterBrandId brand,
    required String keyId,
    required String keySecret,
    String? stationId,
    String? plantName,
    double capacityKwp = 3.3,
    String? existingPlantId,
  }) async {
    final base = backendBaseUrl.trim().isEmpty
        ? defaultBackendBaseUrl
        : backendBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    try {
      final resp = await http
          .post(
            Uri.parse('$base/api/inverter/cloud-sync'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'brand': brand.name,
              'keyId': keyId.trim(),
              'keySecret': keySecret.trim(),
              if (stationId != null && stationId.trim().isNotEmpty) 'stationId': stationId.trim(),
            }),
          )
          .timeout(const Duration(seconds: 25));

      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode != 200 || body['ok'] == false) {
        return InverterSyncResponse(
          ok: false,
          error: (body['error'] ?? body['message'] ?? 'API authentication failed (${resp.statusCode})').toString(),
        );
      }

      final primary = _mapTelemetryToPlant(
        data: body,
        brand: brand,
        fallbackName: plantName?.trim().isNotEmpty == true
            ? plantName!.trim()
            : '${kInverterBrandShort[brand]} Plant',
        fallbackCapacity: capacityKwp,
        existingId: existingPlantId,
      );

      return InverterSyncResponse(ok: true, plant: primary, allPlants: [primary]);
    } catch (e) {
      return InverterSyncResponse(
        ok: false,
        error: 'Could not reach inverter API gateway ($e). Verify backend URL in Settings.',
      );
    }
  }

  /// Lookup Indian DISCOM USC / Consumer Number via backend gateway
  static Future<UscLookupResponse> lookupUscNumber({
    required String backendBaseUrl,
    required String uscNumber,
    required String stateName,
    required String discomName,
  }) async {
    final base = backendBaseUrl.trim().isEmpty
        ? defaultBackendBaseUrl
        : backendBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    final cleanUsc = uscNumber.trim();
    if (cleanUsc.length < 5) {
      return const UscLookupResponse(ok: false, error: 'Enter a valid USC / Consumer number (min 5 digits).');
    }
    try {
      final resp = await http
          .post(
            Uri.parse('$base/api/usc/lookup'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'uscNumber': cleanUsc,
              'state': stateName,
              'discom': discomName,
            }),
          )
          .timeout(const Duration(seconds: 18));

      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode == 200 && body['ok'] != false) {
        final rawMonths = (body['months'] as List?) ?? [];
        final months = rawMonths
            .whereType<Map<String, dynamic>>()
            .map((m) => MonthlyBillRecord(
                  month: (m['month'] ?? '').toString(),
                  shortLabel: (m['shortLabel'] ?? m['month'] ?? '').toString(),
                  unitsKwh: (m['unitsKwh'] as num?)?.toDouble() ?? 320,
                  billAmountInr: (m['billAmountInr'] as num?)?.toDouble() ?? 2560,
                ))
            .toList();

        final avgUnits = (body['avgMonthlyUnits'] as num?)?.toDouble() ??
            (months.isNotEmpty
                ? months.map((e) => e.unitsKwh).reduce((a, b) => a + b) / months.length
                : 360.0);
        final avgBill = (body['avgMonthlyBill'] as num?)?.toDouble() ?? (avgUnits * 8.0);

        return UscLookupResponse(
          ok: true,
          entry: UscHistoryEntry(
            id: 'usc_${cleanUsc}_${DateTime.now().millisecondsSinceEpoch}',
            uscNumber: cleanUsc,
            stateId: stateName.toLowerCase().replaceAll(' ', '_'),
            stateName: stateName,
            discomName: discomName,
            consumerName: (body['consumerName'] ?? 'DISCOM Consumer $cleanUsc').toString(),
            avgMonthlyUnits: avgUnits.roundToDouble(),
            avgMonthlyBill: avgBill.roundToDouble(),
            sanctionedLoadKw: (body['sanctionedLoadKw'] as num?)?.toDouble() ?? 4.0,
            months: months,
            timestampIso: DateTime.now().toIso8601String(),
          ),
        );
      }
      return UscLookupResponse(
        ok: false,
        error: (body['error'] ?? 'USC record unavailable from DISCOM portal right now.').toString(),
      );
    } catch (e) {
      return UscLookupResponse(
        ok: false,
        error: 'Unable to contact DISCOM USC gateway ($e). Enter your average units manually.',
      );
    }
  }
}
