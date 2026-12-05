import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/auth_models.dart';
import '../models/inverter_models.dart';
import '../models/solar_models.dart';
import '../services/inverter_api_service.dart';
import '../services/weather_service.dart';

class AppState extends ChangeNotifier {
  static const _kSessionKey = 'gs_auth_session_v2';
  static const _kCustomerPlantKey = 'gs_customer_single_inverter_v2';
  static const _kEmployeePlantsKey = 'gs_employee_fleet_inverters_v2';
  static const _kCustomerProfileKey = 'gs_customer_profile_v2';
  static const _kAttendanceKey = 'gs_attendance_v2';
  static const _kLeavesKey = 'gs_leaves_v2';
  static const _kTourBillsKey = 'gs_tour_bills_v2';
  static const _kLeadsKey = 'gs_leads_v2';
  static const _kQuotationsKey = 'gs_quotations_v2';
  static const _kUscHistoryKey = 'gs_usc_history_v2';
  static const _kAppliancesKey = 'gs_appliances_v2';
  static const _kMaintenanceKey = 'gs_maintenance_v2';
  static const _kThemeKey = 'gs_theme_mode_v2';
  static const _kLanguageKey = 'gs_language_v2';
  static const _kTextScaleKey = 'gs_text_scale_v2';
  static const _kBackendUrlKey = 'gs_backend_url_v2';
  static const _kPermissionsAskedKey = 'gs_permissions_asked_v2';

  SharedPreferences? _prefs;
  Timer? _liveSyncTimer;

  bool initialized = false;
  AuthSession? session;

  // Settings
  ThemeMode themeMode = ThemeMode.light;
  String languageCode = 'en'; // en, hi, te
  double textScale = 1.0; // 0.88, 1.0, 1.12, 1.24
  bool autoSyncInverter = true;
  String backendBaseUrl = InverterApiService.defaultBackendBaseUrl;
  bool permissionsOnboardingDone = false;

  // Weather & Location
  WeatherCondition weather = const WeatherCondition();
  bool isRefreshingWeather = false;

  // Profiles (strictly read-only in UI)
  final EmployeeProfile employeeProfile = const EmployeeProfile();
  CustomerInstallationProfile customerProfile = const CustomerInstallationProfile();

  // STRICT ROLE ISOLATION FOR INVERTERS:
  // Customer has strictly ONE inverter slot (never multiple).
  // Employee has multi-inverter fleet list + selected active plant.
  InverterPlantProfile? customerInverterPlant;
  List<InverterPlantProfile> employeeInverterPlants = [];
  String? selectedEmployeePlantId;
  bool isSyncingInverter = false;
  String? lastSyncError;

  // Saved credentials in memory for auto-refresh polling (never exposed in UI)
  final Map<String, Map<String, String>> _sessionSyncCredentials = {};

  // Estimator & USC History (shown ONLY in Estimator tab when selected)
  EstimatorInputs estimatorInputs = const EstimatorInputs();
  List<UscHistoryEntry> uscHistory = [];
  String? selectedUscHistoryId;

  // Employee Operations
  List<AttendanceRecord> attendanceRecords = [];
  List<LeaveRequest> leaveRequests = [];
  List<TourBillRecord> tourBills = [];
  List<SolarLead> leads = [];
  List<SolarQuotation> quotations = [];

  // Load & Service
  List<ApplianceItem> appliances = List<ApplianceItem>.from(kDefaultAppliances);
  List<MaintenanceRecord> maintenanceRecords = [];

  // O&M Alerts Acknowledged Set
  final Set<String> acknowledgedAlertIds = {};

  bool get isLoggedIn => session != null;
  bool get isEmployee => session?.role == UserRole.employee;
  bool get isCustomer => session?.role == UserRole.customer;

  /// Role-scoped inverter list:
  /// - Customer sees strictly [customerInverterPlant] (0 or 1 item).
  /// - Employee sees full [employeeInverterPlants] fleet.
  List<InverterPlantProfile> get visibleInverterPlants {
    if (isEmployee) return List.unmodifiable(employeeInverterPlants);
    return customerInverterPlant != null ? [customerInverterPlant!] : const [];
  }

  /// Active selected plant for current role
  InverterPlantProfile? get activePlant {
    if (isCustomer) return customerInverterPlant;
    if (employeeInverterPlants.isEmpty) return null;
    if (selectedEmployeePlantId != null) {
      for (final p in employeeInverterPlants) {
        if (p.id == selectedEmployeePlantId) return p;
      }
    }
    return employeeInverterPlants.first;
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _loadPersistedState();
    initialized = true;
    notifyListeners();

    // Start live weather fetch + 60s inverter auto-refresh
    unawaited(refreshWeather());
    _startAutoSyncTimer();
  }

  void _loadPersistedState() {
    final p = _prefs;
    if (p == null) return;

    final themeStr = p.getString(_kThemeKey);
    if (themeStr == 'dark') themeMode = ThemeMode.dark;
    languageCode = p.getString(_kLanguageKey) ?? 'en';
    textScale = (p.getDouble(_kTextScaleKey) ?? 1.0).clamp(0.88, 1.24);
    backendBaseUrl = p.getString(_kBackendUrlKey) ?? InverterApiService.defaultBackendBaseUrl;
    permissionsOnboardingDone = p.getBool(_kPermissionsAskedKey) ?? false;

    final sessStr = p.getString(_kSessionKey);
    if (sessStr != null) {
      try {
        session = AuthSession.fromJson(jsonDecode(sessStr) as Map<String, dynamic>);
      } catch (_) {}
    }

    final custProfStr = p.getString(_kCustomerProfileKey);
    if (custProfStr != null) {
      try {
        customerProfile = CustomerInstallationProfile.fromJson(jsonDecode(custProfStr) as Map<String, dynamic>);
      } catch (_) {}
    }

    final custPlantStr = p.getString(_kCustomerPlantKey);
    if (custPlantStr != null) {
      try {
        customerInverterPlant = InverterPlantProfile.fromJson(jsonDecode(custPlantStr) as Map<String, dynamic>);
        _syncCustomerProfileFromPlant(customerInverterPlant);
      } catch (_) {}
    }

    final empPlantsStr = p.getString(_kEmployeePlantsKey);
    if (empPlantsStr != null) {
      try {
        final list = jsonDecode(empPlantsStr) as List;
        employeeInverterPlants = list
            .whereType<Map<String, dynamic>>()
            .map(InverterPlantProfile.fromJson)
            .toList();
        if (employeeInverterPlants.isNotEmpty) {
          selectedEmployeePlantId = employeeInverterPlants.first.id;
        }
      } catch (_) {}
    }

    attendanceRecords = _decodeList(_kAttendanceKey, AttendanceRecord.fromJson);
    leaveRequests = _decodeList(_kLeavesKey, LeaveRequest.fromJson);
    tourBills = _decodeList(_kTourBillsKey, TourBillRecord.fromJson);
    leads = _decodeList(_kLeadsKey, SolarLead.fromJson);
    quotations = _decodeList(_kQuotationsKey, SolarQuotation.fromJson);
    uscHistory = _decodeList(_kUscHistoryKey, UscHistoryEntry.fromJson);
    maintenanceRecords = _decodeList(_kMaintenanceKey, MaintenanceRecord.fromJson);

    final loadedAppliances = _decodeList(_kAppliancesKey, ApplianceItem.fromJson);
    if (loadedAppliances.isNotEmpty) {
      appliances = loadedAppliances;
    }
  }

  List<T> _decodeList<T>(String key, T Function(Map<String, dynamic>) fromJson) {
    final raw = _prefs?.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.whereType<Map<String, dynamic>>().map(fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveJson(String key, Object value) async {
    await _prefs?.setString(key, jsonEncode(value));
  }

  void _syncCustomerProfileFromPlant(InverterPlantProfile? plant) {
    if (plant == null) return;
    final modelSpec = formatInverterModelAndSpec(plant);
    final hasThree = (plant.extendedTelemetry?.gridVoltageS ?? 0) > 0 &&
        (plant.extendedTelemetry?.gridVoltageT ?? 0) > 0;
    customerProfile = customerProfile.copyWith(
      inverterModel: modelSpec,
      systemCapacityKwp: plant.installedCapacityKwp > 0 ? plant.installedCapacityKwp : customerProfile.systemCapacityKwp,
      phaseType: hasThree ? 'Three Phase' : customerProfile.phaseType,
    );
    unawaited(_saveJson(_kCustomerProfileKey, customerProfile.toJson()));
  }

  // AUTH
  Future<void> login({
    required UserRole role,
    required String mobileNumber,
    String? email,
  }) async {
    session = AuthSession(
      role: role,
      mobileNumber: mobileNumber,
      email: email,
      loggedInAtIso: DateTime.now().toIso8601String(),
    );
    if (role == UserRole.customer) {
      customerProfile = customerProfile.copyWith(mobileNumber: mobileNumber);
      await _saveJson(_kCustomerProfileKey, customerProfile.toJson());
    }
    await _saveJson(_kSessionKey, session!.toJson());
    notifyListeners();
  }

  Future<void> logout() async {
    session = null;
    await _prefs?.remove(_kSessionKey);
    notifyListeners();
  }

  // SETTINGS
  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    await _prefs?.setString(_kThemeKey, mode == ThemeMode.dark ? 'dark' : 'light');
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    languageCode = code;
    await _prefs?.setString(_kLanguageKey, code);
    notifyListeners();
  }

  Future<void> setTextScale(double scale) async {
    textScale = scale.clamp(0.88, 1.24);
    await _prefs?.setDouble(_kTextScaleKey, textScale);
    notifyListeners();
  }

  Future<void> setAutoSyncInverter(bool v) async {
    autoSyncInverter = v;
    notifyListeners();
  }

  Future<void> setBackendBaseUrl(String url) async {
    backendBaseUrl = url.trim().isEmpty ? InverterApiService.defaultBackendBaseUrl : url.trim();
    await _prefs?.setString(_kBackendUrlKey, backendBaseUrl);
    notifyListeners();
  }

  Future<void> markPermissionsOnboardingDone() async {
    permissionsOnboardingDone = true;
    await _prefs?.setBool(_kPermissionsAskedKey, true);
    notifyListeners();
  }

  // WEATHER & GPS
  Future<void> refreshWeather({bool useGps = false}) async {
    isRefreshingWeather = true;
    notifyListeners();
    double lat = weather.latitude;
    double lng = weather.longitude;
    if (useGps) {
      final pos = await WeatherService.detectCurrentGpsPosition();
      if (pos != null) {
        lat = pos.latitude;
        lng = pos.longitude;
      }
    }
    weather = await WeatherService.fetchLiveWeather(
      latitude: lat,
      longitude: lng,
      fallbackCity: weather.city,
    );
    estimatorInputs = estimatorInputs.copyWith(
      locationName: weather.city,
      peakSunHours: weather.peakSunHoursEstimated,
    );
    isRefreshingWeather = false;
    notifyListeners();
  }

  // INVERTER SYNC (Strict Single for Customer, Multi-Fleet for Employee)
  Future<String?> connectInverterPortal({
    required InverterBrandId brand,
    required String account,
    required String password,
    String? stationId,
    String? plantName,
    double capacityKwp = 3.3,
  }) async {
    isSyncingInverter = true;
    lastSyncError = null;
    notifyListeners();

    final res = await InverterApiService.syncViaPortalLogin(
      backendBaseUrl: backendBaseUrl,
      brand: brand,
      account: account,
      password: password,
      stationId: stationId,
      plantName: plantName,
      capacityKwp: capacityKwp,
      existingPlantId: isCustomer ? 'customer_primary_${brand.name}' : null,
    );

    isSyncingInverter = false;
    if (!res.ok || res.plant == null) {
      lastSyncError = res.error ?? 'Portal sync failed';
      notifyListeners();
      return lastSyncError;
    }

    _sessionSyncCredentials[res.plant!.id] = {
      'mode': 'portal',
      'brand': brand.name,
      'account': account,
      'password': password,
      if (stationId != null) 'stationId': stationId,
    };

    await _applySyncedPlants(res.plant!, res.allPlants);
    return null;
  }

  Future<String?> connectInverterApi({
    required InverterBrandId brand,
    required String keyId,
    required String keySecret,
    String? stationId,
    String? plantName,
    double capacityKwp = 3.3,
  }) async {
    isSyncingInverter = true;
    lastSyncError = null;
    notifyListeners();

    final res = await InverterApiService.syncViaApiCredentials(
      backendBaseUrl: backendBaseUrl,
      brand: brand,
      keyId: keyId,
      keySecret: keySecret,
      stationId: stationId,
      plantName: plantName,
      capacityKwp: capacityKwp,
      existingPlantId: isCustomer ? 'customer_primary_${brand.name}' : null,
    );

    isSyncingInverter = false;
    if (!res.ok || res.plant == null) {
      lastSyncError = res.error ?? 'API sync failed';
      notifyListeners();
      return lastSyncError;
    }

    _sessionSyncCredentials[res.plant!.id] = {
      'mode': 'api',
      'brand': brand.name,
      'keyId': keyId,
      'keySecret': keySecret,
      if (stationId != null) 'stationId': stationId,
    };

    await _applySyncedPlants(res.plant!, res.allPlants);
    return null;
  }

  Future<void> _applySyncedPlants(InverterPlantProfile primary, List<InverterPlantProfile> all) async {
    if (isCustomer) {
      // STRICT CUSTOMER RULE: Single inverter only. New login replaces previous linked inverter.
      customerInverterPlant = primary;
      _syncCustomerProfileFromPlant(primary);
      await _saveJson(_kCustomerPlantKey, primary.toJson());
    } else {
      // EMPLOYEE RULE: Multi-inverter fleet; upsert all returned stations
      for (final plant in all) {
        final idx = employeeInverterPlants.indexWhere((e) => e.id == plant.id);
        if (idx >= 0) {
          employeeInverterPlants[idx] = plant;
        } else {
          employeeInverterPlants.add(plant);
        }
      }
      selectedEmployeePlantId = primary.id;
      await _saveJson(
        _kEmployeePlantsKey,
        employeeInverterPlants.map((e) => e.toJson()).toList(),
      );
    }
    notifyListeners();
  }

  void selectEmployeePlant(String plantId) {
    if (!isEmployee) return;
    selectedEmployeePlantId = plantId;
    notifyListeners();
  }

  Future<void> disconnectInverter(String plantId) async {
    _sessionSyncCredentials.remove(plantId);
    if (isCustomer) {
      customerInverterPlant = null;
      customerProfile = customerProfile.copyWith(inverterModel: '');
      await _prefs?.remove(_kCustomerPlantKey);
      await _saveJson(_kCustomerProfileKey, customerProfile.toJson());
    } else {
      employeeInverterPlants.removeWhere((p) => p.id == plantId);
      if (selectedEmployeePlantId == plantId) {
        selectedEmployeePlantId = employeeInverterPlants.isNotEmpty ? employeeInverterPlants.first.id : null;
      }
      await _saveJson(
        _kEmployeePlantsKey,
        employeeInverterPlants.map((e) => e.toJson()).toList(),
      );
    }
    notifyListeners();
  }

  Future<void> refreshActiveInverterNow() async {
    final plant = activePlant;
    if (plant == null) return;
    final creds = _sessionSyncCredentials[plant.id];
    if (creds == null) return;
    if (creds['mode'] == 'portal') {
      await connectInverterPortal(
        brand: plant.brand,
        account: creds['account'] ?? '',
        password: creds['password'] ?? '',
        stationId: creds['stationId'] ?? plant.stationId,
        plantName: plant.plantName,
        capacityKwp: plant.installedCapacityKwp,
      );
    } else if (creds['mode'] == 'api') {
      await connectInverterApi(
        brand: plant.brand,
        keyId: creds['keyId'] ?? '',
        keySecret: creds['keySecret'] ?? '',
        stationId: creds['stationId'] ?? plant.stationId,
        plantName: plant.plantName,
        capacityKwp: plant.installedCapacityKwp,
      );
    }
  }

  void _startAutoSyncTimer() {
    _liveSyncTimer?.cancel();
    _liveSyncTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (autoSyncInverter && isLoggedIn && activePlant != null) {
        unawaited(refreshActiveInverterNow());
      }
    });
  }

  /// Live Role-Scoped O&M Alerts Generator (Identical in Settings -> Alerts AND Employee Home O&M Popup)
  /// Customer ONLY gets alerts for their single connected inverter.
  /// Employee gets alerts across all connected fleet inverters.
  List<FleetOmAlert> buildLiveOmAlerts() {
    final plants = visibleInverterPlants;
    final alerts = <FleetOmAlert>[];
    final nowHour = DateTime.now().hour;
    final isDaylight = nowHour >= 8 && nowHour <= 16;

    for (final plant in plants) {
      final ext = plant.extendedTelemetry;
      final statusLower = (ext?.inverterStatus ?? ext?.inverterStatusText ?? '').toLowerCase();

      // 1. Hardware Fault / Alarm Code
      if ((ext?.faultCode != null && ext!.faultCode!.isNotEmpty) ||
          (ext?.faultMessage != null && ext!.faultMessage!.isNotEmpty) ||
          statusLower.contains('fault') ||
          statusLower.contains('alarm')) {
        alerts.add(FleetOmAlert(
          id: 'fault_${plant.id}',
          plantId: plant.id,
          plantName: plant.plantName,
          brandLabel: plant.brandLabel,
          capacityKwp: plant.installedCapacityKwp,
          severity: OmAlertSeverity.critical,
          category: 'fault',
          title: 'Inverter Hardware Fault${ext?.faultCode != null ? ' (${ext!.faultCode})' : ''}',
          detail: ext?.faultMessage ?? 'Inverter reported an active fault state on live cloud telemetry.',
          metricValue: ext?.faultCode ?? 'FAULT',
          detectedAtLabel: plant.lastSyncedAtIst,
          recommendedAction: 'Inspect ACDB/DCDB breakers, verify DC string polarity, and dispatch O&M engineer.',
        ));
      }

      // 2. Offline / Logger Disconnected
      if (statusLower.contains('offline') || (ext?.loggerStatus?.toLowerCase().contains('off') ?? false)) {
        alerts.add(FleetOmAlert(
          id: 'offline_${plant.id}',
          plantId: plant.id,
          plantName: plant.plantName,
          brandLabel: plant.brandLabel,
          capacityKwp: plant.installedCapacityKwp,
          severity: OmAlertSeverity.critical,
          category: 'offline',
          title: 'Inverter / Wi-Fi Logger Offline',
          detail: '${plant.plantName} is currently offline or Wi-Fi datalogger lost connectivity.',
          metricValue: 'OFFLINE',
          detectedAtLabel: plant.lastSyncedAtIst,
          recommendedAction: 'Check site Wi-Fi router, verify logger LED blink status, and reboot stick if needed.',
        ));
      }

      // 3. High Inverter Internal Temperature (> 55C)
      if ((ext?.inverterTempC ?? 0) >= 55.0) {
        alerts.add(FleetOmAlert(
          id: 'temp_${plant.id}',
          plantId: plant.id,
          plantName: plant.plantName,
          brandLabel: plant.brandLabel,
          capacityKwp: plant.installedCapacityKwp,
          severity: (ext!.inverterTempC! >= 65.0) ? OmAlertSeverity.critical : OmAlertSeverity.warning,
          category: 'temperature',
          title: 'High Inverter Temperature',
          detail: 'Internal heatsink temperature reached ${ext.inverterTempC!.toStringAsFixed(1)}°C (threshold 55°C).',
          metricValue: '${ext.inverterTempC!.toStringAsFixed(1)}°C',
          detectedAtLabel: plant.lastSyncedAtIst,
          recommendedAction: 'Ensure unobstructed ventilation around inverter fins and verify cooling fan operation.',
        ));
      }

      // 4. Grid Voltage Out of Range (< 195V or > 258V)
      final gv = ext?.gridVoltageV;
      if (gv != null && gv > 0 && (gv < 195 || gv > 258)) {
        alerts.add(FleetOmAlert(
          id: 'gridv_${plant.id}',
          plantId: plant.id,
          plantName: plant.plantName,
          brandLabel: plant.brandLabel,
          capacityKwp: plant.installedCapacityKwp,
          severity: OmAlertSeverity.warning,
          category: 'grid_voltage',
          title: gv > 258 ? 'Grid Over-Voltage Trip Risk' : 'Grid Under-Voltage Detected',
          detail: 'Live AC grid voltage measured at ${gv.toStringAsFixed(1)}V (safe band 195V–258V).',
          metricValue: '${gv.toStringAsFixed(0)} V',
          detectedAtLabel: plant.lastSyncedAtIst,
          recommendedAction: 'Verify utility transformer tap / neutral earthing resistance (< 2 Ohms).',
        ));
      }

      // 5. Daylight Zero/Low Generation Performance Drop
      if (isDaylight && plant.installedCapacityKwp > 0 && plant.livePowerKw < (plant.installedCapacityKwp * 0.08) && weather.cloudCoverPercent < 65) {
        alerts.add(FleetOmAlert(
          id: 'perf_${plant.id}',
          plantId: plant.id,
          plantName: plant.plantName,
          brandLabel: plant.brandLabel,
          capacityKwp: plant.installedCapacityKwp,
          severity: OmAlertSeverity.warning,
          category: 'performance',
          title: 'Low Daylight Generation Output',
          detail: 'Live output is ${plant.livePowerKw.toStringAsFixed(2)} kW against ${plant.installedCapacityKwp.toStringAsFixed(1)} kWp capacity under clear sky.',
          metricValue: '${plant.livePowerKw.toStringAsFixed(2)} kW',
          detectedAtLabel: plant.lastSyncedAtIst,
          recommendedAction: 'Check DC isolator switch, shading obstructions, or schedule panel cleaning.',
        ));
      }
    }

    alerts.sort((a, b) => a.severity.index.compareTo(b.severity.index));
    return alerts;
  }

  void acknowledgeAlert(String alertId) {
    acknowledgedAlertIds.add(alertId);
    notifyListeners();
  }

  // ESTIMATOR & USC
  void updateEstimatorInputs(EstimatorInputs next) {
    estimatorInputs = next;
    notifyListeners();
  }

  Future<String?> lookupAndSaveUsc({
    required String uscNumber,
    required String stateName,
    required String discomName,
  }) async {
    final res = await InverterApiService.lookupUscNumber(
      backendBaseUrl: backendBaseUrl,
      uscNumber: uscNumber,
      stateName: stateName,
      discomName: discomName,
    );
    if (!res.ok || res.entry == null) return res.error ?? 'USC lookup failed';
    final entry = res.entry!;
    uscHistory.removeWhere((e) => e.uscNumber == entry.uscNumber);
    uscHistory.insert(0, entry);
    selectedUscHistoryId = entry.id;
    estimatorInputs = estimatorInputs.copyWith(
      uscNumber: entry.uscNumber,
      state: entry.stateName,
      discom: entry.discomName,
      monthlyUnits: entry.avgMonthlyUnits,
      monthlyBill: entry.avgMonthlyBill,
      monthlyHistory12: entry.months,
    );
    await _saveJson(_kUscHistoryKey, uscHistory.map((e) => e.toJson()).toList());
    notifyListeners();
    return null;
  }

  void selectUscHistoryEntry(UscHistoryEntry entry) {
    selectedUscHistoryId = entry.id;
    estimatorInputs = estimatorInputs.copyWith(
      uscNumber: entry.uscNumber,
      state: entry.stateName,
      discom: entry.discomName,
      monthlyUnits: entry.avgMonthlyUnits,
      monthlyBill: entry.avgMonthlyBill,
      monthlyHistory12: entry.months,
    );
    notifyListeners();
  }

  // ATTENDANCE (with clean Check-Out -> Re-Check-In support)
  AttendanceRecord? get activeOpenAttendance {
    final todayKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
    for (final rec in attendanceRecords) {
      if (rec.dateKey == todayKey && rec.checkOutTime == null) return rec;
    }
    return null;
  }

  Future<void> addAttendanceCheckIn(AttendanceRecord rec) async {
    attendanceRecords.insert(0, rec);
    await _saveJson(_kAttendanceKey, attendanceRecords.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  Future<void> checkOutActiveAttendance() async {
    final open = activeOpenAttendance;
    if (open == null) return;
    final idx = attendanceRecords.indexWhere((r) => r.id == open.id);
    if (idx >= 0) {
      attendanceRecords[idx] = open.copyWith(
        checkOutTime: DateFormat('hh:mm a').format(DateTime.now()),
      );
      await _saveJson(_kAttendanceKey, attendanceRecords.map((e) => e.toJson()).toList());
      notifyListeners();
    }
  }

  Future<void> addLeaveRequest(LeaveRequest req) async {
    leaveRequests.insert(0, req);
    await _saveJson(_kLeavesKey, leaveRequests.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  Future<void> addTourBill(TourBillRecord bill) async {
    tourBills.insert(0, bill);
    await _saveJson(_kTourBillsKey, tourBills.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  // LEADS & QUOTATIONS
  Future<void> addLead(SolarLead lead) async {
    leads.insert(0, lead);
    await _saveJson(_kLeadsKey, leads.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  Future<void> updateLeadStage(String id, String stage) async {
    final idx = leads.indexWhere((l) => l.id == id);
    if (idx >= 0) {
      leads[idx] = leads[idx].copyWith(stage: stage);
      await _saveJson(_kLeadsKey, leads.map((e) => e.toJson()).toList());
      notifyListeners();
    }
  }

  Future<void> saveQuotation(SolarQuotation q) async {
    quotations.insert(0, q);
    await _saveJson(_kQuotationsKey, quotations.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  // APPLIANCES & MAINTENANCE
  Future<void> updateAppliances(List<ApplianceItem> next) async {
    appliances = next;
    await _saveJson(_kAppliancesKey, appliances.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  Future<void> addMaintenanceRecord(MaintenanceRecord rec) async {
    maintenanceRecords.insert(0, rec);
    await _saveJson(_kMaintenanceKey, maintenanceRecords.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  @override
  void dispose() {
    _liveSyncTimer?.cancel();
    super.dispose();
  }
}
