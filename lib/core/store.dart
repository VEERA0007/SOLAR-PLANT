import 'accounts.dart';
import 'emp_data.dart';
import 'phone_auth.dart';
import 'project.dart';
import 'photo_io.dart';
import 'server_client.dart';
import 'sync_service.dart';
import 'veera.dart';
import 'veera_chat.dart';
import 'fleet.dart';
import 'service_data.dart';
import 'appliance_data.dart';
import 'backend_service.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'calc.dart';
import 'sun.dart';
import 'i18n.dart';
import 'geo.dart';
import 'solar_data.dart';
import 'tariff.dart';
export 'store_consts.dart';
export 'accounts.dart' show UserRole, Account, OfficeInfo, HierarchyRow;

class Site {
  String city, label;
  double lat, lon, kwp, tariff;
  bool auto;
  Site({
    this.city = 'Hyderabad',
    this.label = 'Telangana, India',
    this.lat = 17.385,
    this.lon = 78.4867,
    this.kwp = 3.74,
    this.tariff = 7.2,
    this.auto = true,
  });

  Map<String, dynamic> toJson() =>
      {'city': city, 'label': label, 'lat': lat, 'lon': lon, 'kwp': kwp, 'tariff': tariff, 'auto': auto};

  factory Site.fromJson(Map<String, dynamic> j) {
    final d = Site();
    double n(String k, double def) => (j[k] is num) ? (j[k] as num).toDouble() : def;
    return Site(
      city: (j['city'] as String?) ?? d.city,
      label: (j['label'] as String?) ?? d.label,
      lat: n('lat', d.lat),
      lon: n('lon', d.lon),
      kwp: n('kwp', d.kwp),
      tariff: n('tariff', d.tariff),
      auto: (j['auto'] as bool?) ?? true,
    );
  }
}

/// Owner and plant details (Profile dialog). System capacity lives in [Site.kwp].
class Profile {
  String name, serviceNo, mobile, pin, email, address;
  String roofType, panel, inverter, commission, helpline;
  double roofSqft;
  int warranty;
  Profile({
    this.name = '',
    this.serviceNo = '',
    this.mobile = '',
    this.pin = '',
    this.email = '',
    this.address = '',
    this.roofType = 'rcc',
    this.panel = '',
    this.inverter = '',
    this.commission = '',
    this.helpline = '',
    this.roofSqft = 700,
    this.warranty = 25,
  });

  Map<String, dynamic> toJson() => {
        'name': name, 'serviceNo': serviceNo, 'mobile': mobile, 'pin': pin, 'email': email,
        'address': address, 'roofType': roofType, 'panel': panel, 'inverter': inverter,
        'commission': commission, 'helpline': helpline, 'roofSqft': roofSqft, 'warranty': warranty,
      };

  factory Profile.fromJson(Map<String, dynamic> j) {
    final d = Profile();
    String t(String k, String def) => (j[k] as String?) ?? def;
    return Profile(
      name: t('name', ''), serviceNo: t('serviceNo', ''), mobile: t('mobile', ''), pin: t('pin', ''),
      email: t('email', ''), address: t('address', ''), roofType: t('roofType', d.roofType),
      panel: t('panel', ''), inverter: t('inverter', ''), commission: t('commission', ''), helpline: t('helpline', ''),
      roofSqft: (j['roofSqft'] as num?)?.toDouble() ?? d.roofSqft,
      warranty: (j['warranty'] as num?)?.toInt() ?? d.warranty,
    );
  }

  /// Commission date parsed from dd/mm/yyyy, or null.
  DateTime? get commissionDate {
    final m = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4})$').firstMatch(commission.trim());
    if (m == null) return null;
    try {
      return DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    } catch (_) {
      return null;
    }
  }

  DateTime? get warrantyEnds {
    final c = commissionDate;
    return c == null ? null : DateTime(c.year + warranty, c.month, c.day);
  }
}

/// User preferences (Settings dialog).
class Prefs {
  String lang, stateId, discomId, category;
  bool? dark; // null = follow the device
  bool battery, autoSync, cloudAlerts, omAlerts;
  int dustDays;
  double textScale; // user text/screen size on top of the automatic fit (1.0 = auto)
  int cardStyle; // the welcome card look: 0 orange and blue (default), 1 flag colours, 2 flag colours with glow
  String backendUrl; // optional Render / Cloud Run proxy URL for live DISCOM & Inverter portal sync

  Prefs({
    this.lang = 'en',
    this.stateId = 'telangana',
    this.discomId = '',
    this.category = 'domestic',
    this.dark,
    this.battery = false,
    this.autoSync = true,
    this.cloudAlerts = true,
    this.omAlerts = true,
    this.dustDays = 30,
    this.textScale = 1.0,
    this.cardStyle = 0,
    this.backendUrl = '',
  });

  Map<String, dynamic> toJson() => {
        'lang': lang, 'stateId': stateId, 'discomId': discomId, 'category': category, 'dark': dark,
        'battery': battery, 'autoSync': autoSync, 'cloudAlerts': cloudAlerts, 'omAlerts': omAlerts, 'dustDays': dustDays,
        'textScale': textScale, 'cardStyle': cardStyle, 'backendUrl': backendUrl,
      };

  factory Prefs.fromJson(Map<String, dynamic> j) {
    final d = Prefs();
    return Prefs(
      lang: (j['lang'] as String?) ?? d.lang,
      stateId: (j['stateId'] as String?) ?? d.stateId,
      discomId: (j['discomId'] as String?) ?? '',
      category: (j['category'] as String?) ?? d.category,
      dark: j['dark'] as bool?,
      battery: (j['battery'] as bool?) ?? false,
      autoSync: (j['autoSync'] as bool?) ?? true,
      cloudAlerts: (j['cloudAlerts'] as bool?) ?? true,
      omAlerts: (j['omAlerts'] as bool?) ?? true,
      dustDays: (j['dustDays'] as num?)?.toInt() ?? 30,
      textScale: ((j['textScale'] as num?)?.toDouble() ?? 1.0).clamp(.8, 1.4),
      cardStyle: ((j['cardStyle'] as num?)?.toInt() ?? 0).clamp(0, 2),
      backendUrl: (j['backendUrl'] as String?) ?? '',
    );
  }
}

class Brand {
  String company, phone, note;
  Brand({
    this.company = 'Gensolar',
    this.phone = '',
    this.note = 'Estimate only. Final design, cost and subsidy subject to site survey and DISCOM approval.',
  });

  Map<String, dynamic> toJson() => {'company': company, 'phone': phone, 'note': note};

  factory Brand.fromJson(Map<String, dynamic> j) {
    final d = Brand();
    return Brand(
      company: (j['company'] as String?) ?? d.company,
      phone: (j['phone'] as String?) ?? d.phone,
      note: (j['note'] as String?) ?? d.note,
    );
  }
}

class Appliance {
  String id, name;
  double watts, hours;
  int qty, start;
  bool backup; // keep running on battery during a power cut
  Appliance({
    required this.id,
    required this.name,
    required this.watts,
    required this.qty,
    required this.hours,
    required this.start,
    this.backup = false,
  });

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'watts': watts, 'qty': qty, 'hours': hours, 'start': start, 'backup': backup};

  factory Appliance.fromJson(Map<String, dynamic> j) => Appliance(
        id: (j['id'] as String?) ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: (j['name'] as String?) ?? 'Appliance',
        watts: (j['watts'] as num?)?.toDouble() ?? 0,
        qty: (j['qty'] as num?)?.toInt() ?? 1,
        hours: (j['hours'] as num?)?.toDouble() ?? 0,
        start: (j['start'] as num?)?.toInt() ?? 0,
        backup: (j['backup'] as bool?) ?? false,
      );
}

class Customer {
  String usc, name, phone, address;
  Customer({this.usc = '', this.name = '', this.phone = '', this.address = ''});
  Map<String, dynamic> toJson() => {'usc': usc, 'name': name, 'phone': phone, 'address': address};
  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
        usc: (j['usc'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        phone: (j['phone'] as String?) ?? '',
        address: (j['address'] as String?) ?? '',
      );
}

class SavedRecord {
  String id;
  int savedAt;
  Customer customer;
  EstimateInput input;
  SavedRecord({required this.id, required this.savedAt, required this.customer, required this.input});
  EstimateResult get result => calculate(input);
  Map<String, dynamic> toJson() =>
      {'id': id, 'savedAt': savedAt, 'customer': customer.toJson(), 'input': input.toJson()};
  factory SavedRecord.fromJson(Map<String, dynamic> j) => SavedRecord(
        id: (j['id'] as String?) ?? '',
        savedAt: (j['savedAt'] as num?)?.toInt() ?? 0,
        customer: Customer.fromJson((j['customer'] as Map?)?.cast<String, dynamic>() ?? {}),
        input: EstimateInput.fromJson((j['input'] as Map?)?.cast<String, dynamic>() ?? {}),
      );
}

/// App-wide state with simple persistence in SharedPreferences.
class AppState extends ChangeNotifier {
  SharedPreferences? _p;
  Site site = Site();
  Brand brand = Brand();
  List<Appliance> appliances = [];
  List<SavedRecord> records = [];
  Profile profile = Profile();
  Prefs prefs = Prefs();
  TariffBook? book;
  Place? place;
  MonthlyPsh? monthly;
  DateTime? lastCleaned;
  List<ServiceEntry> services = [];
  WeatherNow? weather;
  Irradiance? irr;
  DateTime? lastSync;
  bool syncing = false;
  int tab = 0;
  ApplCfg appl = ApplCfg();
  Rates rates = const Rates();
  List<ApplRecord> applHistory = [];
  InverterConfig inverterCfg = InverterConfig();
  InverterSnapshot? inverterSnap;
  List<UscHistoryItem> uscHistory = [];

  // ----- sign-in, employee workspace and inverter fleet -----
  UserRole? role; // null = signed out
  String loginMobile = '';
  final EmpData emp = EmpData();

  // ----- live mode: Firebase SMS sign-in + the laptop server (null / empty in the demo build) -----
  PhoneAuth? phoneAuth;
  bool liveConfigured = false; // this build carries Firebase keys
  String liveError = ''; // why live sign-in could not start
  String loginNotice = ''; // shown on the sign-in page (for example after being switched off)
  ServerClient? server;
  SyncService? syncSvc;
  Account? _serverAccount;
  String serverUrl = kServerUrlBaked;

  /// The laptop's office Wi-Fi address that only the admin types into the 5-tap popup. It is kept apart from
  /// [serverUrl] so that it can never change where staff and customers sign in.
  String adminServerUrl = '';

  /// Where the in-app Admin Portal connects. With a built-in internet address it must be the office Wi-Fi address
  /// (the laptop refuses admin requests that come through the internet address on purpose).
  String get adminAddress => adminServerUrl.isNotEmpty ? adminServerUrl : (kServerUrlBaked.isEmpty ? serverUrl : '');
  OfficeInfo office = kDefaultOffice;
  List<HierarchyRow> hierarchy = [for (final d in kHierarchy) HierarchyRow(d)];
  Timer? _syncTimer;

  bool get live => phoneAuth != null;

  List<FleetPlant> fleet = [];
  /// Shared plants removed on this phone that the server still has to be told about (their server ids).
  final List<String> plantDeletes = [];
  int _plantsRev = -1;
  bool _plantsBusy = false;
  Timer? _plantTimer;
  String activePlantId = '';
  bool refreshing = false;
  bool loaded = false;
  DateTime? lastInverterRefresh;

  /// Set by Appliance Analysis; the Estimator picks it up when it opens.
  EstimateInput? estimatePush;

  // estimator working state (kept when switching tabs)
  Customer customer = Customer();
  EstimateInput input = EstimateInput();
  EstimateResult? result;

  Future<void> load() async {
    try {
      _p = await SharedPreferences.getInstance();
      final p = _p!;
      Map<String, dynamic>? obj(String k) {
        final s = p.getString(k);
        if (s == null) return null;
        final v = jsonDecode(s);
        return v is Map ? v.cast<String, dynamic>() : null;
      }

      final vp = (p.getString('veera_pos') ?? '').split(',');
      if (vp.length == 2) {
        veeraLeft = vp[0] == 'L';
        veeraY = (double.tryParse(vp[1]) ?? veeraY).clamp(0.05, 0.95);
      }

      List<dynamic>? list(String k) {
        final s = p.getString(k);
        if (s == null) return null;
        final v = jsonDecode(s);
        return v is List ? v : null;
      }

      final s = obj('site');
      if (s != null) site = Site.fromJson(s);
      final b = obj('brand');
      if (b != null) brand = Brand.fromJson(b);
      final a = list('appliances');
      if (a != null) {
        appliances = a.whereType<Map>().map((e) => Appliance.fromJson(e.cast<String, dynamic>())).toList();
      }
      final r = list('records');
      if (r != null) {
        records = r.whereType<Map>().map((e) => SavedRecord.fromJson(e.cast<String, dynamic>())).toList();
      }
      final sv = list('services');
      if (sv != null) services = sv.whereType<Map>().map((e) => ServiceEntry.fromJson(e.cast<String, dynamic>())).toList();
      final ap = obj('appl');
      if (ap != null) appl = ApplCfg.fromJson(ap);
      final rt = obj('appl_rates');
      if (rt != null) rates = Rates.fromJson(rt);
      final ah = list('appl_hist');
      if (ah != null) applHistory = ah.whereType<Map>().map((e) => ApplRecord.fromJson(e.cast<String, dynamic>())).toList();
      final ic = obj('inverter_cfg');
      if (ic != null) inverterCfg = InverterConfig.fromJson(ic);
      final isnp = obj('inverter_snap');
      if (isnp != null) inverterSnap = InverterSnapshot.fromJson(isnp);
      final uh = list('usc_history');
      if (uh != null) uscHistory = uh.whereType<Map>().map((e) => UscHistoryItem.fromJson(e.cast<String, dynamic>())).toList();
      final pr = obj('profile');
      if (pr != null) profile = Profile.fromJson(pr);
      // with a built-in address, a saved one (typed into the admin popup in an older build) is ignored
      final su = p.getString('server_url');
      if (su != null && su.isNotEmpty && kServerUrlBaked.isEmpty) serverUrl = su;
      adminServerUrl = p.getString('admin_server_url') ?? '';
      final sess = obj('session');
      if (sess != null) {
        if (live) {
          // a live sign-in is kept only while Firebase still has the person signed in
          final aj = sess['account'];
          if (aj is Map && (phoneAuth?.signedIn ?? false)) {
            final a = Account.fromServer(aj.cast<String, dynamic>());
            if (a.mobile.length == 10) {
              _serverAccount = a;
              role = a.role;
              loginMobile = a.mobile;
            }
          }
          final oj = obj('office');
          if (oj != null) office = OfficeInfo.fromJson(oj);
          final hj = list('hierarchy');
          if (hj != null) {
            final rows = hj.whereType<Map>().map((e) => HierarchyRow.fromJson(e.cast<String, dynamic>())).where((r) => r.designation.isNotEmpty).toList();
            if (rows.isNotEmpty) hierarchy = rows;
          }
        } else {
          final a = accountFor((sess['mobile'] as String?) ?? '');
          if (a != null) {
            role = a.role;
            loginMobile = a.mobile;
          }
        }
      }
      final fl = list('fleet');
      if (fl != null) fleet = fl.whereType<Map>().map((e) => FleetPlant.fromJson(e.cast<String, dynamic>())).toList();
      activePlantId = p.getString('activePlant') ?? '';
      plantDeletes
        ..clear()
        ..addAll((list('plant_deletes') ?? const []).whereType<String>());
      emp.load(p);
      final pj = list('projects');
      if (pj != null) projects = pj.whereType<Map>().map((e) => ProjectInfo.fromJson(e.cast<String, dynamic>())).toList();
      projectsOwner = p.getString('projects_owner') ?? '';
      final pf = obj('prefs');
      if (pf != null) prefs = Prefs.fromJson(pf);
      final lc = p.getInt('lastCleaned');
      if (lc != null) lastCleaned = DateTime.fromMillisecondsSinceEpoch(lc);
      final ls = p.getInt('lastSync');
      if (ls != null) lastSync = DateTime.fromMillisecondsSinceEpoch(ls);
    } catch (_) {
      if (appliances.isEmpty) appliances = _defaultAppliances();
    }
    if (appliances.isEmpty && (_p?.getString('appliances') == null)) appliances = _defaultAppliances();
    site.auto = prefs.autoSync;
    emp.addListener(notifyListeners);
    await _loadTariffs();
    _syncDerived();
    loaded = true;
    if (live && role == UserRole.employee) emp.adoptOwner(loginMobile);
    notifyListeners();
    if (live && role != null) {
      unawaited(refreshSession());
      scheduleSync(seconds: 1);
    }
  }

  Future<void> _loadTariffs() async {
    book = await TariffBook.load(
      cached: _p?.getString('tariffs'),
      onFresh: (raw) => _p?.setString('tariffs', raw),
    );
    if (prefs.discomId.isEmpty || !st.discoms.any((d) => d.id == prefs.discomId)) {
      prefs.discomId = st.discoms.first.id;
    }
  }

  List<Appliance> _defaultAppliances() {
    var i = 0;
    Appliance a(String n, double w, int q, double h, int s) =>
        Appliance(id: 'd${i++}', name: n, watts: w, qty: q, hours: h, start: s);
    return [
      a('Refrigerator', 120, 1, 24, 0),
      a('Air conditioner', 1500, 1, 6, 22),
      a('Ceiling fans', 60, 4, 10, 18),
      a('LED lights', 9, 8, 6, 18),
      a('Television', 100, 1, 4, 19),
      a('Water pump', 750, 1, 1, 7),
    ];
  }

  void _save(String k, Object v) => _p?.setString(k, jsonEncode(v));
  void saveSite() { _save('site', site.toJson()); notifyListeners(); }
  void saveBrand() { _save('brand', brand.toJson()); notifyListeners(); }
  void saveAppl() { _save('appl', appl.toJson()); notifyListeners(); }
  void saveRates() { _save('appl_rates', rates.toJson()); notifyListeners(); }

  void saveApplHistory() {
    if (applHistory.length > 100) applHistory = applHistory.sublist(0, 100);
    _save('appl_hist', applHistory.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  void saveInverter() {
    _save('inverter_cfg', inverterCfg.toJson());
    if (inverterSnap != null) {
      _save('inverter_snap', inverterSnap!.toJson());
    } else {
      _p?.remove('inverter_snap');
    }
    notifyListeners();
  }

  void clearInverter() {
    inverterSnap = null;
    inverterCfg = InverterConfig();
    customerSyncError = '';
    _p?.remove('inverter_snap');
    _p?.remove('inverter_cfg');
    CredStore.delete('pw_customer');
    CredStore.delete('sec_customer');
    notifyListeners();
  }

  void addUscHistory(UscHistoryItem item) {
    uscHistory.removeWhere((x) => x.usc == item.usc && x.stateId == item.stateId);
    uscHistory.insert(0, item);
    if (uscHistory.length > 20) uscHistory = uscHistory.sublist(0, 20);
    _save('usc_history', uscHistory.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  void saveAppliances() { _save('appliances', appliances.map((e) => e.toJson()).toList()); notifyListeners(); }

  /// Service records are kept per inverter. A customer has one inverter (scope ''), an employee
  /// sees the records of the plant selected in the Inverter tab.
  String get serviceScopeId => isEmployee ? (activePlant?.id ?? 'emp-none') : '';
  List<ServiceEntry> get scopedServices => services.where((e) => e.plantId == serviceScopeId).toList();

  void saveServices() {
    services.sort((a, b) => b.date.compareTo(a.date));
    _save('services', services.map((e) => e.toJson()).toList());
    final cleans = services.where((e) => e.type == ServiceType.cleaning && e.plantId.isEmpty);
    if (cleans.isNotEmpty) {
      lastCleaned = cleans.first.date;
      _p?.setInt('lastCleaned', lastCleaned!.millisecondsSinceEpoch);
    }
    notifyListeners();
  }

  void saveRecords() { _save('records', records.map((e) => e.toJson()).toList()); notifyListeners(); }
  // Tabs keep fixed numbers: 0 Home, 1 Estimator, 2 Appliance, 3 Inverter, 4 Service, 5 Project.
  // A customer never sees Estimator or Inverter. An employee sees all five, in bar order:
  // Home, Inverter, Estimator, Appliance, Service.
  // Tab 5 is the customer's Project status (an employee follows projects from the Leads page instead).
  List<int> get visibleTabs => isEmployee ? const [0, 3, 1, 2, 4] : const [0, 5, 2, 4];
  void setTab(int i) {
    tab = visibleTabs.contains(i) ? i : 0;
    notifyListeners();
  }

  bool get isEmployee => role == UserRole.employee;
  bool get isCustomer => role == UserRole.customer;
  Account? get account => live ? _serverAccount : accountFor(loginMobile);

  /// Signs in. Customer and employee keep separate data, so nothing is mixed on a shared phone.
  void login(Account a) {
    role = a.role;
    loginMobile = a.mobile;
    tab = 0;
    if (live) {
      _serverAccount = a;
      _save('session', {'mobile': a.mobile, 'account': a.toServerJson()});
      if (a.role == UserRole.employee) emp.adoptOwner(a.mobile);
    } else {
      _save('session', {'mobile': a.mobile});
    }
    if (a.role == UserRole.customer) {
      // The profile is read-only, so the company record is the source for these fields.
      profile.mobile = a.mobile;
      if (a.name.isNotEmpty) profile.name = a.name;
      if (a.usc.isNotEmpty) profile.serviceNo = a.usc;
      if (a.address.isNotEmpty) profile.address = a.address;
      if (a.pin.isNotEmpty) profile.pin = a.pin;
      if (a.email.isNotEmpty) profile.email = a.email;
      _save('profile', profile.toJson());
    }
    notifyListeners();
    // an employee signing in gets all the plants (managers: the shared ones) read at once
    refreshInverters(force: a.role == UserRole.employee);
    if (live && a.role == UserRole.employee) scheduleSync(seconds: 1);
    if (live && a.role == UserRole.customer) unawaited(refreshProjects());
  }

  /// Signs out. In live mode the waiting changes are sent first (when the network allows), because
  /// they cannot be sent once the Firebase sign-in is gone.
  Future<void> logout() async {
    final svc = syncSvc;
    if (live && role == UserRole.employee && svc != null && emp.pendingCount > 0) {
      try {
        await svc.run().timeout(const Duration(seconds: 10));
      } catch (_) {}
    }
    await _signOutNow();
  }

  /// Signs out at once, with a message for the sign-in page.
  Future<void> forceLogout(String message) async {
    loginNotice = message;
    await _signOutNow();
  }

  Future<void> _signOutNow() async {
    _syncTimer?.cancel();
    _plantTimer?.cancel();
    await _purgeSharedPlants(); // the managers' plant logins do not stay on a phone nobody is signed in on
    _veeraChat?.dispose();
    _veeraChat = null;
    veeraAi = false;
    await VeeraChat.wipeSaved(_p); // the next person on this phone never sees this conversation
    projects = [];
    projectsOwner = '';
    projectsError = '';
    _p?.remove('projects');
    _p?.remove('projects_owner');
    role = null;
    loginMobile = '';
    _serverAccount = null;
    tab = 0;
    _p?.remove('session');
    final a = phoneAuth;
    if (a != null) {
      try {
        await a.signOut();
      } catch (_) {}
    }
    notifyListeners();
  }

  // ----- the customer's project status -----
  /// The customer's own projects as the server last sent them. Kept on the phone, so the screen also opens offline.
  List<ProjectInfo> projects = [];
  /// Whose projects these are (10-digit mobile), so another customer on the same phone never sees them.
  String projectsOwner = '';
  bool projectsLoading = false;
  String projectsError = '';
  int projectsCheckedMs = 0;

  /// The projects of the person signed in now (empty when the saved ones belong to someone else).
  List<ProjectInfo> get myProjects => projectsOwner == loginMobile ? projects : const [];

  Future<void> refreshProjects() async {
    final srv = server;
    if (!live || srv == null || role != UserRole.customer || projectsLoading) return;
    projectsLoading = true;
    projectsError = '';
    notifyListeners();
    try {
      final list = await srv.myProjects();
      projects = list;
      projectsOwner = loginMobile;
      projectsCheckedMs = DateTime.now().millisecondsSinceEpoch;
      _save('projects', list.map((e) => e.toJson()).toList());
      _p?.setString('projects_owner', loginMobile);
    } on ServerException catch (e) {
      if (e.notAllowed) {
        projectsLoading = false;
        await forceLogout(e.message);
        return;
      }
      projectsError = e.message;
    } catch (_) {
      projectsError = 'Could not load your project status. Check your internet connection.';
    }
    projectsLoading = false;
    notifyListeners();
  }

  // ----- Veera, the assistant -----
  /// The laptop server has an AI key, so Veera may ask it. Without it Veera answers from the app alone.
  bool veeraAi = false;
  VeeraChat? _veeraChat;

  /// Where the person left the floating ball: on the left or right edge, and how far down (0 to 1).
  bool veeraLeft = false;
  double veeraY = 0.62;

  void moveVeera({required bool left, required double y}) {
    veeraLeft = left;
    veeraY = y.clamp(0.05, 0.95);
    _p?.setString('veera_pos', '${left ? 'L' : 'R'},${veeraY.toStringAsFixed(3)}');
  }

  /// The signed-in person's own conversation: staff and customers have separate ones.
  VeeraChat get veera {
    final r = isEmployee ? VeeraRole.employee : VeeraRole.customer;
    var c = _veeraChat;
    if (c == null || c.role != r) {
      c?.dispose();
      c = VeeraChat(
        role: r,
        prefs: _p,
        isManager: () => account?.isManager == true,
        facts: () => veeraFactsOf(this),
        aiServer: () => live && veeraAi ? server : null,
      );
      _veeraChat = c;
    }
    return c;
  }

  // ----- live mode (Firebase + laptop server) -----
  /// Connects the live sign-in. Called once by main() before [load].
  void attachLive(PhoneAuth auth, {http.Client? httpClient}) {
    phoneAuth = auth;
    final srv = ServerClient(baseUrl: () => serverUrl, token: ({bool force = false}) => auth.idToken(forceRefresh: force), client: httpClient);
    server = srv;
    emp.track = true;
    final svc = SyncService(
      emp: emp,
      server: srv,
      readPhoto: readPhotoBytes,
      onOffice: _setOffice,
      onNotAllowed: (m) => unawaited(forceLogout(m)),
      onPlantsRev: _onPlantsRev,
    );
    syncSvc = svc;
    svc.addListener(notifyListeners);
    emp.onLocalChange = () => scheduleSync();
  }

  Future<void> setServerUrl(String v) async {
    serverUrl = normalizeServerUrl(v);
    _p?.setString('server_url', serverUrl);
    notifyListeners();
  }

  /// The address typed in the admin popup. Builds without a built-in address use it for everything (nothing else
  /// would tell the app where the server is); builds with one keep it for the Admin Portal only.
  Future<void> setAdminServerUrl(String v) async {
    adminServerUrl = normalizeServerUrl(v);
    _p?.setString('admin_server_url', adminServerUrl);
    if (kServerUrlBaked.isEmpty) {
      serverUrl = adminServerUrl;
      _p?.setString('server_url', serverUrl);
    }
    notifyListeners();
  }

  void _setOffice(OfficeInfo o) {
    if (o.lat == office.lat && o.lng == office.lng && o.radiusM == office.radiusM && o.label == office.label) return;
    office = o;
    _save('office', o.toJson());
    notifyListeners();
  }

  /// Sign-in step 1: send the SMS code.
  Future<void> liveSendCode(
    String mobile, {
    required void Function() onSent,
    required void Function() onAuto,
    required void Function(String message) onFailed,
  }) async {
    final a = phoneAuth;
    if (a == null) {
      onFailed(liveError.isEmpty ? 'Sign-in is not available in this build.' : liveError);
      return;
    }
    await a.sendCode('+91${normalizeMobile(mobile)}', onCodeSent: onSent, onAutoSignedIn: onAuto, onFailed: onFailed);
  }

  /// Sign-in step 2: check the typed code. Returns an error message, or null when signed in.
  Future<String?> liveConfirm(String code, UserRole want) async {
    final a = phoneAuth;
    if (a == null) return 'Sign-in is not available in this build.';
    try {
      await a.confirmCode(code);
    } on PhoneAuthException catch (e) {
      return e.message;
    }
    return completeLiveLogin(want);
  }

  /// After Firebase has accepted the code: ask the laptop server who this number is.
  /// Returns an error message, or null when the person is now signed in.
  Future<String?> completeLiveLogin(UserRole want) async {
    final srv = server;
    final auth = phoneAuth;
    if (srv == null || auth == null) return 'Sign-in is not available in this build.';
    try {
      final j = await srv.session();
      final u = j['user'];
      if (u is! Map) return 'The server did not send your record. Is the server address right?';
      final acc = Account.fromServer(u.cast<String, dynamic>());
      if (acc.role != want) {
        await auth.signOut();
        final isA = acc.role == UserRole.customer ? 'a Customer' : 'an Employee';
        return 'This number is registered as $isA. Choose ${acc.role == UserRole.customer ? 'Customer' : 'Employee'} above.';
      }
      final oj = j['office'];
      if (oj is Map) {
        office = OfficeInfo.fromJson(oj.cast<String, dynamic>());
        _save('office', office.toJson());
      }
      _readHierarchy(j['hierarchy']);
      veeraAi = j['veeraAi'] == true;
      loginNotice = '';
      login(acc);
      return null;
    } on ServerException catch (e) {
      try {
        await auth.signOut();
      } catch (_) {}
      return e.message;
    }
  }

  void _readHierarchy(Object? h) {
    if (h is! List) return;
    final rows = h.whereType<Map>().map((e) => HierarchyRow.fromJson(e.cast<String, dynamic>())).where((r) => r.designation.isNotEmpty).toList();
    if (rows.isEmpty) return;
    hierarchy = rows;
    _save('hierarchy', rows.map((e) => e.toJson()).toList());
  }

  /// Refreshes the person's record, the office position and the hierarchy from the server.
  Future<void> refreshSession() async {
    final srv = server;
    if (srv == null || role == null) return;
    try {
      final j = await srv.session();
      final u = j['user'];
      if (u is Map) {
        final a = Account.fromServer(u.cast<String, dynamic>());
        if (a.role != role) {
          await forceLogout('Your account type was changed. Please sign in again.');
          return;
        }
        _serverAccount = a;
        _save('session', {'mobile': a.mobile, 'account': a.toServerJson()});
        if (!a.isManager) await _purgeSharedPlants();
      }
      final oj = j['office'];
      if (oj is Map) _setOffice(OfficeInfo.fromJson(oj.cast<String, dynamic>()));
      _readHierarchy(j['hierarchy']);
      veeraAi = j['veeraAi'] == true;
      notifyListeners();
      if (role == UserRole.customer) unawaited(refreshProjects());
    } on ServerException catch (e) {
      if (e.notAllowed) await forceLogout(e.message);
      // offline or server down: the app keeps working from what is saved on the phone
    }
  }

  /// Sends and fetches the employee's records a few seconds from now (changes made together go in one trip).
  void scheduleSync({int seconds = 3}) {
    if (!live || role != UserRole.employee) return;
    _syncTimer?.cancel();
    _syncTimer = Timer(Duration(seconds: seconds), () => unawaited(syncNow()));
  }

  Future<bool> syncNow() async {
    final svc = syncSvc;
    if (svc == null || !live || role != UserRole.employee) return false;
    return svc.run();
  }

  /// A quotation number that is the same on every phone: issued by the server, or a phone-made
  /// number (marked with the last 4 digits of the mobile) when the server cannot be reached.
  Future<String> issueQuoteNumber() async {
    final srv = server;
    if (live && srv != null) {
      try {
        return await srv.quoteNumber();
      } on ServerException catch (_) {
        // offline: fall through to a number made on this phone
      }
    }
    final tag = live && loginMobile.length >= 4 ? loginMobile.substring(loginMobile.length - 4) : '';
    return emp.nextQuoteNumber(tag: tag);
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _syncTimer?.cancel();
    _plantTimer?.cancel();
    syncSvc?.dispose();
    super.dispose();
  }

  /// Work that was still running (a background read of the inverters, say) can finish after the screen is gone.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  // ----- the inverter shown on screen: the customer's own, or the employee's selection -----
  FleetPlant? get activePlant {
    if (fleet.isEmpty) return null;
    for (final f in fleet) {
      if (f.id == activePlantId) return f;
    }
    return fleet.first;
  }

  InverterSnapshot? get activeSnap => isEmployee ? activePlant?.snap : inverterSnap;

  /// Plant size from the connected inverter when known, otherwise the configured size.
  double get plantKwp {
    final r = activeSnap?.ratedKw ?? 0;
    if (r > 0) return r;
    return isEmployee ? 0 : site.kwp;
  }

  /// Plants whose alerts are relevant to this sign-in.
  List<FleetPlant> get alertPlants {
    if (isEmployee) return fleet;
    if (inverterSnap == null && inverterCfg.username.isEmpty && inverterCfg.apiKey.isEmpty) return const [];
    return [FleetPlant(id: 'customer', label: profile.name, cfg: inverterCfg, snap: inverterSnap, error: customerSyncError, checkedMs: customerCheckedMs)];
  }

  List<OmAlert> get omAlerts => buildOmAlerts(alertPlants, lat: site.lat, lon: site.lon);

  String customerSyncError = '';
  int customerCheckedMs = 0;

  /// Fills the customer's profile from what the inverter portal reported.
  void applyCustomerSnapshot(InverterSnapshot snap) {
    inverterSnap = snap;
    if (snap.ratedKw > 0) site.kwp = snap.ratedKw;
    final brand = kInverterBrands.where((b) => b.$1 == snap.brand).map((b) => b.$2).firstOrNull ?? snap.brand;
    profile.inverter = snap.model.isNotEmpty ? '$brand ${snap.model}' : brand;
    if (profile.name.isEmpty && snap.plantName.isNotEmpty) profile.name = snap.plantName;
    final installed = snap.specs['Installed on'];
    if (installed != null && profile.commission.isEmpty) {
      final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(installed);
      if (m != null) profile.commission = '${m[3]}/${m[2]}/${m[1]}';
    }
    final addr = snap.specs['Plant address'];
    if (addr != null && profile.address.isEmpty) profile.address = addr;
    _save('profile', profile.toJson());
    saveSite();
    saveInverter();
  }

  /// A customer whose login holds several plants: makes the chosen plant the connected one and reads it.
  Future<bool> switchCustomerStation(StationRef st) async {
    if (refreshing) return false;
    final prevStations = inverterSnap?.stations ?? const <StationRef>[];
    inverterCfg = InverterConfig(
      authMode: inverterCfg.authMode,
      brand: inverterCfg.brand,
      username: inverterCfg.username,
      apiKey: inverterCfg.apiKey,
      stationId: st.id,
      customEndpoint: inverterCfg.customEndpoint,
    );
    saveInverter();
    refreshing = true;
    notifyListeners();
    try {
      final pw = await CredStore.read('pw_customer');
      final sec = await CredStore.read('sec_customer');
      final res = await BackendService.syncInverter(rawBaseUrl: prefs.backendUrl, config: inverterCfg, password: pw, apiSecret: sec);
      customerCheckedMs = DateTime.now().millisecondsSinceEpoch;
      final got = res.snapshot;
      if (res.ok && got != null) {
        // the plant list and name stay if this read did not bring them
        final j = got.toJson();
        if (got.stations.isEmpty && prevStations.isNotEmpty) j['stations'] = prevStations.map((e) => e.toJson()).toList();
        if (got.plantName.isEmpty) j['plantName'] = st.name;
        customerSyncError = '';
        applyCustomerSnapshot(InverterSnapshot.fromJson(j));
        return true;
      }
      customerSyncError = res.error ?? 'Could not read ${st.name.isEmpty ? 'this plant' : st.name}.';
      return false;
    } catch (_) {
      return false;
    } finally {
      refreshing = false;
      notifyListeners();
    }
  }

  // ----- employee fleet -----
  void saveFleet() {
    _save('fleet', fleet.map((e) => e.toJson()).toList());
    _p?.setString('activePlant', activePlantId);
    notifyListeners();
  }

  FleetPlant addPlant(InverterConfig cfg, InverterSnapshot snap, {String label = ''}) {
    // the same portal login + station is one plant, so a second sync updates it
    for (final f in fleet) {
      if (f.cfg.brand == cfg.brand && f.cfg.username == cfg.username && f.cfg.apiKey == cfg.apiKey &&
          f.cfg.stationId == cfg.stationId && f.snap?.plantName == snap.plantName) {
        f.cfg = cfg;
        f.snap = snap;
        f.error = '';
        f.checkedMs = DateTime.now().millisecondsSinceEpoch;
        f.dirty = true;
        saveFleet();
        sharePlantsSoon();
        return f;
      }
    }
    final p = FleetPlant(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      label: label,
      cfg: cfg,
      snap: snap,
      checkedMs: DateTime.now().millisecondsSinceEpoch,
      dirty: true,
    );
    fleet.add(p);
    if (activePlantId.isEmpty) activePlantId = p.id;
    saveFleet();
    sharePlantsSoon();
    return p;
  }

  Future<void> removePlant(String id) async {
    final gone = fleet.where((f) => f.id == id).toList();
    fleet.removeWhere((f) => f.id == id);
    if (activePlantId == id) activePlantId = fleet.isEmpty ? '' : fleet.first.id;
    await CredStore.delete('pw_$id');
    await CredStore.delete('sec_$id');
    // a shared plant goes for every manager: the server is told now, or at the next sync when offline
    final shared = gone.where((f) => f.sharedId.isNotEmpty).map((f) => f.sharedId);
    if (sharesPlants && shared.isNotEmpty) {
      plantDeletes.addAll(shared);
      _save('plant_deletes', plantDeletes);
      sharePlantsSoon();
    }
    saveFleet();
  }

  // ----- inverter plants shared by the managers -----
  /// Managers (and above) share their inverter plants through the laptop server.
  bool get sharesPlants => live && isEmployee && (account?.isManager ?? false);

  /// Sends what was added or changed here a moment later (so a login that is still being saved is included).
  void sharePlantsSoon() {
    if (!sharesPlants) return;
    _plantTimer?.cancel();
    _plantTimer = Timer(const Duration(seconds: 2), () => unawaited(syncSharedPlants()));
  }

  bool _needsPush(FleetPlant f) => f.canShare && (f.sharedId.isEmpty || f.dirty);

  void _onPlantsRev(int rev) {
    if (!sharesPlants) return;
    if (rev != _plantsRev || fleet.any(_needsPush) || plantDeletes.isNotEmpty) unawaited(syncSharedPlants());
  }

  /// Makes this phone's plants and the managers' shared list the same: sends plants added or changed here,
  /// takes plants added by other managers (with their portal logins) and drops plants removed by anyone.
  /// New plants are then read from their portals by [refreshInverters].
  Future<void> syncSharedPlants() async {
    final srv = server;
    if (!sharesPlants || srv == null || _plantsBusy) return;
    _plantsBusy = true;
    var arrived = false;
    try {
      for (final sid in plantDeletes.toList()) {
        try {
          await srv.deletePlant(sid);
        } on ServerException catch (e) {
          if (e.offline) rethrow;
        }
        plantDeletes.remove(sid);
        _save('plant_deletes', plantDeletes);
      }
      for (final f in List<FleetPlant>.from(fleet)) {
        if (!_needsPush(f)) continue;
        final pw = await CredStore.read('pw_${f.id}');
        final sec = await CredStore.read('sec_${f.id}');
        try {
          final sp = await srv.savePlant(id: f.sharedId, label: f.label, cfg: f.cfg.toJson(), password: pw, apiSecret: sec);
          f.sharedId = (sp['id'] as String?) ?? f.sharedId;
          f.dirty = false;
        } on ServerException catch (e) {
          if (e.offline) rethrow;
          if (e.code == 'no_plant') {
            // somebody removed it for everyone while it was changed here
            fleet.removeWhere((x) => x.id == f.id);
            await CredStore.delete('pw_${f.id}');
            await CredStore.delete('sec_${f.id}');
          }
        }
      }
      final j = await srv.plants();
      final rows = j['plants'];
      final seen = <String>{};
      if (rows is List) {
        var n = 0;
        for (final raw in rows.whereType<Map>()) {
          final sp = raw.cast<String, dynamic>();
          final sid = (sp['id'] as String?) ?? '';
          if (sid.isEmpty || !seen.add(sid)) continue;
          final cfg = InverterConfig.fromJson(((sp['cfg'] as Map?) ?? const {}).cast<String, dynamic>());
          final mine = FleetPlant(id: '', cfg: cfg).shareKey;
          FleetPlant? f = fleet.where((x) => x.sharedId == sid).firstOrNull;
          f ??= fleet.where((x) => x.sharedId.isEmpty && x.shareKey == mine).firstOrNull;
          if (f == null) {
            f = FleetPlant(id: '${DateTime.now().microsecondsSinceEpoch}${n++}', label: (sp['label'] as String?) ?? '', cfg: cfg, sharedId: sid);
            fleet.add(f);
            if (activePlantId.isEmpty) activePlantId = f.id;
            arrived = true;
          } else if (!f.dirty) {
            f.sharedId = sid;
            f.label = (sp['label'] as String?) ?? f.label;
            f.cfg = cfg;
          } else {
            f.sharedId = sid;
          }
          if (!f.dirty) {
            final pw = (sp['password'] as String?) ?? '';
            final sec = (sp['apiSecret'] as String?) ?? '';
            if (pw.isNotEmpty && await CredStore.read('pw_${f.id}') != pw) await CredStore.save('pw_${f.id}', pw);
            if (sec.isNotEmpty && await CredStore.read('sec_${f.id}') != sec) await CredStore.save('sec_${f.id}', sec);
          }
        }
        // plants another manager (or the admin) removed
        for (final f in List<FleetPlant>.from(fleet)) {
          if (f.sharedId.isNotEmpty && !seen.contains(f.sharedId) && !plantDeletes.contains(f.sharedId)) {
            fleet.remove(f);
            await CredStore.delete('pw_${f.id}');
            await CredStore.delete('sec_${f.id}');
          }
        }
        if (activePlantId.isNotEmpty && !fleet.any((f) => f.id == activePlantId)) activePlantId = fleet.isEmpty ? '' : fleet.first.id;
      }
      _plantsRev = (j['rev'] as num?)?.toInt() ?? _plantsRev;
    } on ServerException catch (e) {
      if (e.status == 403 && e.code == 'managers_only') await _purgeSharedPlants();
    } catch (_) {
      // the next sync tries again
    } finally {
      _plantsBusy = false;
    }
    saveFleet();
    if (arrived) unawaited(refreshInverters(force: true));
  }

  /// Takes the shared plants (and their logins) off this phone.
  Future<void> _purgeSharedPlants() async {
    final shared = fleet.where((f) => f.sharedId.isNotEmpty).toList();
    plantDeletes.clear();
    _save('plant_deletes', plantDeletes);
    if (shared.isEmpty) return;
    for (final f in shared) {
      fleet.remove(f);
      await CredStore.delete('pw_${f.id}');
      await CredStore.delete('sec_${f.id}');
    }
    if (activePlantId.isNotEmpty && !fleet.any((f) => f.id == activePlantId)) activePlantId = fleet.isEmpty ? '' : fleet.first.id;
    _plantsRev = -1;
    saveFleet();
  }

  void selectPlant(String id) {
    activePlantId = id;
    saveFleet();
  }

  /// Logs in to each saved portal again and updates the values on screen. Needs the saved
  /// (encrypted) password, so a plant that was synced without saving it is left as it is.
  Future<void> refreshInverters({bool force = false}) async {
    if (refreshing || role == null) return;
    final last = lastInverterRefresh;
    if (!force && last != null && DateTime.now().difference(last).inMinutes < 10) return;
    refreshing = true;
    notifyListeners();
    try {
      if (isCustomer) {
        final pw = await CredStore.read('pw_customer');
        final sec = await CredStore.read('sec_customer');
        final has = inverterCfg.authMode == 'api' ? (inverterCfg.apiKey.isNotEmpty || inverterCfg.customEndpoint.isNotEmpty) : inverterCfg.username.isNotEmpty;
        if (has && (pw.isNotEmpty || sec.isNotEmpty || inverterCfg.customEndpoint.isNotEmpty)) {
          final res = await BackendService.syncInverter(rawBaseUrl: prefs.backendUrl, config: inverterCfg, password: pw, apiSecret: sec);
          customerCheckedMs = DateTime.now().millisecondsSinceEpoch;
          if (res.ok && res.snapshot != null) {
            customerSyncError = '';
            applyCustomerSnapshot(res.snapshot!);
          } else {
            customerSyncError = res.error ?? 'Could not sync the inverter.';
          }
        }
      } else if (isEmployee) {
        if (sharesPlants) await syncSharedPlants();
        for (final f in List<FleetPlant>.from(fleet)) {
          final pw = await CredStore.read('pw_${f.id}');
          final sec = await CredStore.read('sec_${f.id}');
          final has = f.cfg.authMode == 'api' ? (f.cfg.apiKey.isNotEmpty || f.cfg.customEndpoint.isNotEmpty) : f.cfg.username.isNotEmpty;
          if (!has || (pw.isEmpty && sec.isEmpty && f.cfg.customEndpoint.isEmpty)) continue;
          final res = await BackendService.syncInverter(rawBaseUrl: prefs.backendUrl, config: f.cfg, password: pw, apiSecret: sec);
          f.checkedMs = DateTime.now().millisecondsSinceEpoch;
          if (res.ok && res.snapshot != null) {
            f.snap = res.snapshot;
            f.error = '';
          } else {
            f.error = res.error ?? 'Could not sync the inverter.';
          }
          saveFleet();
        }
      }
      lastInverterRefresh = DateTime.now();
    } catch (_) {
      // a failed refresh keeps the last values on screen
    }
    refreshing = false;
    notifyListeners();
  }

  /// Estimator result feeds the Home dashboard (plant size and tariff).
  void publishEstimate(double kw, double tariff) {
    site.kwp = (kw * 100).round() / 100;
    saveSite();
  }

  Future<void> sync() async {
    if (syncing) return;
    syncing = true;
    notifyListeners();
    irr = await fetchIrradiance(site.lat, site.lon);
    monthly ??= await loadMonthlyPsh(site.lat, site.lon);
    weather = await fetchWeatherNow(site.lat, site.lon) ?? weather;
    lastSync = DateTime.now();
    _p?.setInt('lastSync', lastSync!.millisecondsSinceEpoch);
    syncing = false;
    notifyListeners();
  }

  // ----- derived energy numbers -----
  List<double> loadHourly() {
    final out = List<double>.filled(24, 0);
    for (final a in appliances) {
      final kw = a.watts * a.qty / 1000;
      final hrs = a.hours.clamp(0, 24).toDouble();
      for (var k = 0; k < 24; k++) {
        final h = (a.start + k) % 24;
        final on = (hrs - k).clamp(0.0, 1.0).toDouble();
        out[h] += kw * on;
      }
    }
    return out;
  }

  double get dailyLoad => loadHourly().fold(0.0, (s, v) => s + v);

  ({double kw, int n}) activeNow([DateTime? at]) {
    final now = at ?? DateTime.now();
    var kw = 0.0;
    var n = 0;
    for (final a in appliances) {
      final off = (now.hour - a.start + 24) % 24;
      if (off < a.hours.clamp(0, 24).ceil()) {
        kw += a.watts * a.qty / 1000;
        n++;
      }
    }
    return (kw: kw, n: n);
  }

  // ----- tariffs & derived links between Settings, Profile and Home -----
  String get lang => prefs.lang;
  String t(String key) => tr(prefs.lang, key);
  StateTariff get st => book!.byId(prefs.stateId);
  Discom get discom => st.discoms.firstWhere((d) => d.id == prefs.discomId, orElse: () => st.discoms.first);
  CategoryTariff get tariffCat => st.cat(prefs.category);

  /// The company details printed on proposals. An employee's company number is the number they sign in
  /// with, so it is not typed anywhere in the settings.
  Brand get proposalBrand => isEmployee && loginMobile.isNotEmpty ? Brand(company: brand.company, phone: '+91 $loginMobile', note: brand.note) : brand;

  /// Monthly consumption used to pick the slab (appliance load x 30 days).
  double get monthlyUnits => dailyLoad * 30;

  /// Price of the next unit at the current consumption.
  double get unitPrice => book == null ? site.tariff : tariffCat.marginal(monthlyUnits);
  String get slabText => book == null ? '' : '${tariffCat.label} (${tariffCat.slabLabel(monthlyUnits)})';

  /// Daily kWh per kWp from the location's long-term sun hours.
  double get locationYield => (monthly?.annual ?? (fallbackPsh(site.lat).reduce((a, b) => a + b) / 12)) * pr;
  double get pr => (book == null ? 79.2 : st.pr) / 100;
  double? get exportRate => book == null ? null : st.exportRate;
  int get year0 => DateTime.now().year;

  void _syncDerived() {
    if (book != null) site.tariff = double.parse(unitPrice.toStringAsFixed(2));
  }

  void savePrefs() {
    _save('prefs', prefs.toJson());
    site.auto = prefs.autoSync;
    _syncDerived();
    saveSite();
  }

  void saveProfile() {
    _save('profile', profile.toJson());
    _syncDerived();
    saveSite();
  }

  /// Picks the state and its first DISCOM.
  void chooseState(String id) {
    prefs.stateId = id;
    prefs.discomId = st.discoms.first.id;
  }

  /// Day/night: the toggle wins; otherwise auto from the real sun position.
  bool isDark(DateTime now) {
    if (prefs.dark != null) return prefs.dark!;
    return solarPosition(now, site.lat, site.lon).alt <= 0; // auto: night when the sun is down
  }

  void setDark(bool v) {
    prefs.dark = v;
    savePrefs();
  }

  /// The welcome card look (0 orange and blue, 1 flag colours, 2 flag colours with glow).
  void setCardStyle(int v) {
    prefs.cardStyle = v.clamp(0, 2);
    savePrefs();
  }

  /// Moves the app to a new place: refetches sun data, picks the state when
  /// it is one of the supported ones, and updates the Home header.
  Future<void> setPlace(Place pl, {bool user = false}) async {
    place = pl;
    site.lat = pl.lat;
    site.lon = pl.lng;
    if (pl.city.isNotEmpty) site.city = pl.city;
    site.label = pl.subtitle;
    final detected = book?.detect(pl.region);
    if (detected != null && detected.id != prefs.stateId) {
      chooseState(detected.id);
      _save('prefs', prefs.toJson());
    }
    _syncDerived();
    saveSite();
    monthly = await loadMonthlyPsh(pl.lat, pl.lng);
    await sync();
  }

  Future<void> locate() async {
    final pl = await currentPlace();
    if (pl != null) await setPlace(pl);
  }

  void markCleaned() {
    lastCleaned = DateTime.now();
    _p?.setInt('lastCleaned', lastCleaned!.millisecondsSinceEpoch);
    notifyListeners();
  }

  int? get cleanDueInDays {
    final base = lastCleaned ?? profile.commissionDate;
    if (base == null) return null;
    return prefs.dustDays - DateTime.now().difference(base).inDays;
  }

  Future<void> resetAll() async {
    await _p?.clear();
    site = Site();
    brand = Brand();
    profile = Profile();
    prefs = Prefs();
    records = [];
    appliances = _defaultAppliances();
    appl = ApplCfg();
    rates = const Rates();
    applHistory = [];
    inverterCfg = InverterConfig();
    inverterSnap = null;
    uscHistory = [];
    fleet = [];
    activePlantId = '';
    role = null;
    loginMobile = '';
    _serverAccount = null;
    office = kDefaultOffice;
    hierarchy = [for (final d in kHierarchy) HierarchyRow(d)];
    serverUrl = kServerUrlBaked;
    _syncTimer?.cancel();
    try {
      await phoneAuth?.signOut();
    } catch (_) {}
    tab = 0;
    customerSyncError = '';
    await CredStore.delete('pw_customer');
    await CredStore.delete('sec_customer');
    await emp.clearAll();
    estimatePush = null;
    lastCleaned = null;
    services = [];
    weather = null;
    input = EstimateInput();
    customer = Customer();
    result = null;
    await _loadTariffs();
    _syncDerived();
    notifyListeners();
  }

  List<double> solarHourlyKw() {
    final g = irr?.hourly ?? List<double>.filled(24, 0);
    return g.map((v) => site.kwp * v / 1000 * pr).toList();
  }
}
