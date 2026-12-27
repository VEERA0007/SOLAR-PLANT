import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

/// The four states covered by the USC lookup.
enum UscRegion {
  telangana('Telangana', 'TG'),
  andhra('Andhra Pradesh', 'AP'),
  odisha('Odisha', 'OD'),
  chhattisgarh('Chhattisgarh', 'CG');

  final String label;
  final String code;
  const UscRegion(this.label, this.code);

  static UscRegion? fromCode(String? c) {
    for (final r in values) {
      if (r.code == c) return r;
    }
    return null;
  }
}

/// How much bill history a DISCOM's public website gives without a personal login.
enum UscCoverage {
  /// The public lookup returns the last 12 months (TGSPDCL).
  twelveMonths,

  /// The public lookup returns the latest bill only. Older months are on the portal's history page.
  latestOnly,

  /// No public lookup. The bill history is behind the consumer login on the portal.
  loginOnly,
}

/// The supply class of a connection. Houses and shops are LT (low tension). Factories and big loads
/// are HT (high tension). The DISCOM portals keep a separate bill page for each.
enum UscConnection {
  lt('LT', 'Low Tension'),
  ht('HT', 'High Tension');

  final String code;
  final String label;
  const UscConnection(this.code, this.label);
}

/// LT or HT from the words a bill or portal uses ("LT-I Domestic", "HT-I Industry", "EHT").
/// Null when the text says neither.
UscConnection? connectionTypeFrom(String text) {
  final t = text.toUpperCase();
  if (RegExp(r'\bE?HT\b|HIGH\s*TENSION').hasMatch(t)) return UscConnection.ht;
  if (RegExp(r'\bLT\b|LOW\s*TENSION').hasMatch(t)) return UscConnection.lt;
  return null;
}

/// One distribution company (DISCOM) inside a state.
class UscDiscom {
  final String code;
  final String name;
  final UscRegion region;

  /// Confirmed USC number lengths for this DISCOM. Empty means not confirmed yet,
  /// so the number can't be matched to it automatically.
  final List<int> usclengths;

  /// What the public lookup can return for this DISCOM.
  final UscCoverage coverage;

  /// Official page where the consumer opens the bill history. Empty when not confirmed.
  final String portalUrl;

  /// Plain steps to copy the 12-month history from [portalUrl].
  final String historySteps;

  /// Official page for HT (high tension) bills. Empty when the DISCOM has no separate page we know of.
  final String htPortalUrl;

  /// Plain steps to copy the history of an HT connection.
  final String htSteps;

  /// A second official page that can show older bills, and the words for its button. Empty when none.
  final String altPortalUrl;
  final String altPortalLabel;

  const UscDiscom(
    this.code,
    this.name,
    this.region, {
    this.usclengths = const [],
    this.coverage = UscCoverage.loginOnly,
    this.portalUrl = '',
    this.historySteps = '',
    this.htPortalUrl = '',
    this.htSteps = '',
    this.altPortalUrl = '',
    this.altPortalLabel = '',
  });

  /// The page to open for [c]: the HT page for an HT connection when there is one, else the main page.
  String portalFor(UscConnection c) => c == UscConnection.ht && htPortalUrl.isNotEmpty ? htPortalUrl : portalUrl;

  /// The steps to copy the history of a connection of class [c].
  String stepsFor(UscConnection c) => c == UscConnection.ht && htSteps.isNotEmpty ? htSteps : historySteps;
}

/// DISCOMs offered for the lookup.
const kDiscoms = <UscDiscom>[
  UscDiscom('TGSPDCL', 'Southern Power Distribution (Hyderabad area)', UscRegion.telangana,
      usclengths: [9, 10, 11, 12],
      coverage: UscCoverage.twelveMonths,
      portalUrl: 'https://webportal.tgsouthernpower.org/ConsumerInfo/',
      historySteps: 'Open the TGSPDCL consumer page, enter your USC and the captcha, and open Bill History.',
      htPortalUrl: 'https://webportal.tgsouthernpower.org/TGSPDCL/HTBILL/htconsumerht.jsp',
      htSteps:
          'Open the TGSPDCL HT bill enquiry page and enter your HT service number as printed on the bill: the area code, a space, then the service number (for example 1234 56789). Copy the bill rows and paste them here.'),
  UscDiscom('TGNPDCL', 'Northern Power Distribution (Warangal / Karimnagar area)', UscRegion.telangana,
      usclengths: [8],
      coverage: UscCoverage.latestOnly,
      portalUrl: 'https://tgnpdcl.com/Menu/KnowYourBillLT',
      historySteps:
          'Open TGNPDCL Know Your Bill, enter your USC and open Bill History. Copy the month, units and bill rows and paste them here. If that page shows one month only, open the EBS page and tap "To know Consumer Bills History".',
      htPortalUrl: 'https://tgnpdcl.com/Menu/KnowYourBillHT',
      htSteps:
          'Open TGNPDCL Know Your Bill, then HT Bill History. Enter your HT service number, copy the month, units and bill rows and paste them here.',
      altPortalUrl: 'https://services.tgnpdcl.com/EBS/',
      altPortalLabel: 'TGNPDCL EBS'),
  UscDiscom('APSPDCL', 'Southern Power Distribution (Andhra Pradesh)', UscRegion.andhra,
      coverage: UscCoverage.latestOnly,
      portalUrl: 'https://www.apspdcl.in/ConsumerDashboard/serviceDetails.jsp',
      historySteps:
          'Open the APSPDCL consumer dashboard, enter your service number, then open Bill History (receipts for up to 24 months). Copy the rows and paste them here.'),
  UscDiscom('APEPDCL', 'Eastern Power Distribution (Visakhapatnam)', UscRegion.andhra,
      coverage: UscCoverage.latestOnly,
      portalUrl: 'https://www.apeasternpower.com/viewBillDetailsMain',
      historySteps:
          'Open APEPDCL View Bill, enter your service number and the captcha, then open the payment history. Copy the rows and paste them here.'),
  UscDiscom('APCPDCL', 'Central Power Distribution (Vijayawada / Guntur)', UscRegion.andhra,
      usclengths: [13],
      portalUrl: 'https://www.apcpdcl.in',
      historySteps:
          'Open APCPDCL, enter your service number and the captcha, and open the bill history. Copy the rows and paste them here.'),
  UscDiscom('TPCODL', 'Central Odisha Distribution', UscRegion.odisha,
      portalUrl: 'https://www.tpcentralodisha.com/customerzone/consumer-portal',
      historySteps:
          'Log in to the TPCODL consumer portal and open Billing, then Current and Bill History. Copy the rows and paste them here.'),
  UscDiscom('TPNODL', 'Northern Odisha Distribution', UscRegion.odisha,
      portalUrl: 'https://www.tpnodl.com',
      historySteps:
          'Log in to the TPNODL consumer portal and open Billing, then Current and Bill History. Copy the rows and paste them here.'),
  UscDiscom('TPSODL', 'Southern Odisha Distribution', UscRegion.odisha,
      portalUrl: 'https://www.tpsouthernodisha.com',
      historySteps:
          'Log in to the TPSODL consumer portal and open Billing, then Current and Bill History. Copy the rows and paste them here.'),
  UscDiscom('TPWODL', 'Western Odisha Distribution', UscRegion.odisha,
      portalUrl: 'https://www.tpwesternodisha.com',
      historySteps:
          'Log in to the TPWODL consumer portal and open Billing, then Current and Bill History. Copy the rows and paste them here.'),
  UscDiscom('CSPDCL', 'Chhattisgarh State Power Distribution', UscRegion.chhattisgarh,
      portalUrl: 'https://www.cspdcl.co.in/cseb/frmConsumerEseva.aspx',
      historySteps:
          'Open CSPDCL e-Seva, log in with your BP number, and open Online Billing for the previous 24 months of bills. Copy the rows and paste them here.'),
];

List<UscDiscom> discomsFor(UscRegion r) => kDiscoms.where((d) => d.region == r).toList();

UscDiscom? discomByCode(String? code) {
  for (final d in kDiscoms) {
    if (d.code == code) return d;
  }
  return null;
}

/// USC numbers are digits only. Spaces are ignored. The length rule is confirmed per DISCOM, else 8 to 16.
/// An HT service number can carry an area code and letters (for example "1234 56789"), so for [connection] HT
/// only the characters and a loose length are checked.
String? validateUsc(String raw, {UscDiscom? discom, UscConnection connection = UscConnection.lt}) {
  final v = cleanUscNumber(raw);
  if (v.isEmpty) return connection == UscConnection.ht ? 'Enter the HT service number' : 'Enter the USC number';
  if (connection == UscConnection.ht) {
    if (!RegExp(r'^[A-Za-z0-9/\-]+$').hasMatch(v)) return 'HT service number has letters, digits and "-" only';
    if (v.length < 4 || v.length > 20) return 'HT service number is 4 to 20 characters';
    return null;
  }
  if (!RegExp(r'^\d+$').hasMatch(v)) return 'USC number has digits only';
  if (discom != null && discom.usclengths.isNotEmpty) {
    if (!discom.usclengths.contains(v.length)) {
      return '${discom.code} USC numbers are ${discom.usclengths.join(' or ')} digits';
    }
    return null;
  }
  // Lengths are not confirmed for this DISCOM. Some Andhra and Odisha numbers are longer than 12 digits.
  if (v.length < 8 || v.length > 16) return 'USC number is 8 to 16 digits';
  return null;
}

/// DISCOMs whose confirmed length rule matches this number. More than one means the
/// user must choose; none means the number doesn't match any confirmed rule.
List<UscDiscom> detectDiscoms(String raw) {
  final len = cleanUscNumber(raw).length;
  return [for (final d in kDiscoms) if (d.usclengths.contains(len)) d];
}

String cleanUscNumber(String raw) => raw.replaceAll(RegExp(r'\s'), '');

/// The number as it is sent to the portal. An LT number has no spaces. An HT service number keeps one space
/// between its area code and number, as the bill prints it.
String cleanServiceNumber(String raw, UscConnection connection) =>
    connection == UscConnection.ht ? raw.trim().replaceAll(RegExp(r'\s+'), ' ') : cleanUscNumber(raw);

/// One billing month as returned by the portal.
class UscMonth {
  /// Label as shown on the bill, for example "Nov 2026".
  final String month;
  final double units;
  final double bill;
  final double arrears;
  final double paid;
  final double adjust;
  final double balance;

  /// False when the portal had no figure for this month. Units and bill are 0 then.
  final bool onPortal;

  /// True for the current, unpaid bill.
  final bool present;

  /// True when the user pasted this month from the portal instead of the app fetching it.
  final bool pasted;

  const UscMonth({
    required this.month,
    required this.units,
    required this.bill,
    this.arrears = 0,
    this.paid = 0,
    this.adjust = 0,
    this.balance = 0,
    this.onPortal = true,
    this.present = false,
    this.pasted = false,
  });

  Map<String, dynamic> toJson() => {
        'month': month,
        'units': units,
        'bill': bill,
        'arrears': arrears,
        'paid': paid,
        'adjust': adjust,
        'balance': balance,
        'onPortal': onPortal,
        'present': present,
        'pasted': pasted,
      };

  factory UscMonth.fromJson(Map<String, dynamic> j) => UscMonth(
        month: j['month'] as String,
        units: (j['units'] as num).toDouble(),
        bill: (j['bill'] as num).toDouble(),
        arrears: (j['arrears'] as num? ?? 0).toDouble(),
        paid: (j['paid'] as num? ?? 0).toDouble(),
        adjust: (j['adjust'] as num? ?? 0).toDouble(),
        balance: (j['balance'] as num? ?? 0).toDouble(),
        onPortal: j['onPortal'] as bool? ?? true,
        present: j['present'] as bool? ?? false,
        pasted: j['pasted'] as bool? ?? false,
      );
}

/// One line of the portal's charge breakup, for example "Energy Chg" = 431.20.
class ChargeLine {
  final String label;
  final double amount;
  const ChargeLine(this.label, this.amount);
}

/// The current bill and service details shown on the official bill card.
class BillDetail {
  final String billNo;
  final String ero;
  final String section;
  final String meterNo;
  final String category;
  final String loadPhase;
  final String meterReading;
  final String billDate;
  final String dueDate;
  final String lastPaid;
  final String disconnDate;
  final double billUnits;
  final double billAmount;
  final double totalPayable;
  final List<ChargeLine> charges;

  const BillDetail({
    this.billNo = '',
    this.ero = '',
    this.section = '',
    this.meterNo = '',
    this.category = '',
    this.loadPhase = '',
    this.meterReading = '',
    this.billDate = '',
    this.dueDate = '',
    this.lastPaid = '',
    this.disconnDate = '',
    this.billUnits = 0,
    this.billAmount = 0,
    this.totalPayable = 0,
    this.charges = const [],
  });

  Map<String, dynamic> toJson() => {
        'billNo': billNo,
        'ero': ero,
        'section': section,
        'meterNo': meterNo,
        'category': category,
        'loadPhase': loadPhase,
        'meterReading': meterReading,
        'billDate': billDate,
        'dueDate': dueDate,
        'lastPaid': lastPaid,
        'disconnDate': disconnDate,
        'billUnits': billUnits,
        'billAmount': billAmount,
        'totalPayable': totalPayable,
        'charges': [for (final c in charges) {'label': c.label, 'amount': c.amount}],
      };

  factory BillDetail.fromJson(Map<String, dynamic> j) => BillDetail(
        billNo: j['billNo'] as String? ?? '',
        ero: j['ero'] as String? ?? '',
        section: j['section'] as String? ?? '',
        meterNo: j['meterNo'] as String? ?? '',
        category: j['category'] as String? ?? '',
        loadPhase: j['loadPhase'] as String? ?? '',
        meterReading: j['meterReading'] as String? ?? '',
        billDate: j['billDate'] as String? ?? '',
        dueDate: j['dueDate'] as String? ?? '',
        lastPaid: j['lastPaid'] as String? ?? '',
        disconnDate: j['disconnDate'] as String? ?? '',
        billUnits: (j['billUnits'] as num? ?? 0).toDouble(),
        billAmount: (j['billAmount'] as num? ?? 0).toDouble(),
        totalPayable: (j['totalPayable'] as num? ?? 0).toDouble(),
        charges: [
          for (final c in (j['charges'] as List? ?? const []))
            ChargeLine((c as Map)['label'] as String, (c['amount'] as num).toDouble()),
        ],
      );
}

/// Everything the portal returned for one USC number, plus when it was fetched.
class UscRecord {
  final String usc;
  final UscDiscom discom;
  final String consumerName;
  final String address;
  final DateTime fetchedAt;

  /// Oldest first. Usually 13 months: the 12 used for averages plus one earlier month.
  final List<UscMonth> months;

  /// Current bill details. Null when the portal did not return them.
  final BillDetail? bill;

  /// Where the figures came from, for example "TGSPDCL Direct API". Empty for pasted rows.
  final String sourceLabel;

  /// True when the portal gave only a rupee amount and the units were worked out from it.
  final bool unitsEstimated;

  /// The connection category as the portal words it ("Domestic", "Commercial", ...). Empty when unknown.
  final String category;

  /// LT or HT. The portal's own category wins over what was chosen when it says which.
  final UscConnection connection;

  /// Contracted (sanctioned) load in kW. Null when the portal did not give it.
  final double? loadKw;

  /// 'single_phase', 'three_phase' or empty.
  final String phase;

  const UscRecord({
    required this.usc,
    required this.discom,
    required this.consumerName,
    required this.months,
    required this.fetchedAt,
    this.address = '',
    this.bill,
    this.sourceLabel = '',
    this.unitsEstimated = false,
    this.category = '',
    this.connection = UscConnection.lt,
    this.loadKw,
    this.phase = '',
  });

  /// This record with other [months] and, when given, another fetch time. Everything else is kept.
  UscRecord copyWith({List<UscMonth>? months, DateTime? fetchedAt}) => UscRecord(
        usc: usc,
        discom: discom,
        consumerName: consumerName,
        address: address,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        months: months ?? this.months,
        bill: bill,
        sourceLabel: sourceLabel,
        unitsEstimated: unitsEstimated,
        category: category,
        connection: connection,
        loadKw: loadKw,
        phase: phase,
      );

  /// Months the app fetched from the portal itself (not pasted).
  int get fetchedMonths => months.where((m) => m.onPortal && !m.pasted).length;

  /// Months the user pasted from the portal.
  int get pastedMonths => months.where((m) => m.pasted).length;

  /// How many of the last 12 months have no bill figures. The averages use only the months found.
  int get monthsShort => 12 - billedCount;

  /// This record with [pasted] months added. A month the app already fetched keeps its own figures.
  UscRecord withPastedMonths(List<UscMonth> pasted) {
    final byKey = <int, UscMonth>{};
    final others = <UscMonth>[];
    for (final m in pasted) {
      final k = uscMonthKey(m.month);
      if (k != null) byKey[k] = m;
    }
    for (final m in months) {
      final k = uscMonthKey(m.month);
      if (k == null) {
        others.add(m);
      } else if (m.units > 0 || m.bill > 0 || !byKey.containsKey(k)) {
        byKey[k] = m;
      }
    }
    final keys = byKey.keys.toList()..sort();
    return copyWith(months: [for (final k in keys) byKey[k]!, ...others]);
  }

  /// This record plus the months of [older] that it does not have. Used when the same USC is looked up again,
  /// so months fetched or pasted earlier are not lost. This lookup's figures win for a month both have.
  /// Keeps the newest 24 months.
  UscRecord withEarlierMonthsFrom(UscRecord older) {
    final byKey = <int, UscMonth>{};
    final unnamed = <UscMonth>[];
    for (final m in older.months) {
      final k = uscMonthKey(m.month);
      if (k != null && m.onPortal) byKey[k] = m;
    }
    for (final m in months) {
      final k = uscMonthKey(m.month);
      if (k == null) {
        unnamed.add(m);
      } else if ((m.onPortal && (m.units > 0 || m.bill > 0)) || !byKey.containsKey(k)) {
        byKey[k] = m;
      }
    }
    final keys = byKey.keys.toList()..sort();
    final kept = keys.length > 24 ? keys.sublist(keys.length - 24) : keys;
    return copyWith(months: [for (final k in kept) byKey[k]!, ...unnamed]);
  }

  /// The past year: the 12 calendar months that end with the latest month on the record, oldest first.
  /// A month with no figures is still a slot (onPortal false), so a gap shows up as a gap. When the month
  /// names can't be read, the last 12 rows are used as they are.
  List<UscMonth> get pastYear {
    final named = <int, UscMonth>{};
    final unnamed = <UscMonth>[];
    for (final m in months) {
      final k = uscMonthKey(m.month);
      if (k == null) {
        unnamed.add(m);
      } else {
        named[k] = m;
      }
    }
    if (named.isEmpty) return unnamed.length <= 12 ? unnamed : unnamed.sublist(unnamed.length - 12);
    var end = named.keys.first;
    for (final k in named.keys) {
      if (k > end) end = k;
    }
    return [
      for (var k = end - 11; k <= end; k++) named[k] ?? UscMonth(month: uscKeyLabel(k), units: 0, bill: 0, onPortal: false),
    ];
  }

  /// This record limited to the months [from] to [to] of the [pastYear] (0 is the oldest), for the averages
  /// of a picked range. Months with no bill are left out.
  UscRecord onlyRange(int from, int to) {
    final year = pastYear;
    if (year.isEmpty) return this;
    final a = _clampInt(from, 0, year.length - 1);
    final b = _clampInt(to, a, year.length - 1);
    return copyWith(months: [for (var i = a; i <= b; i++) if (year[i].onPortal) year[i]]);
  }

  /// The months used for the averages: the [pastYear].
  List<UscMonth> get last12 => pastYear;

  int get missingMonths => last12.where((m) => !m.onPortal).length;

  /// Months that came from the portal, out of the months in the list. Pasted months are counted apart.
  int get verifiedMonths => months.where((m) => m.onPortal && !m.pasted).length;

  /// Billed months among the last 12: on the portal, with units or a bill.
  List<UscMonth> get billed => last12.where((m) => m.onPortal && (m.units > 0 || m.bill > 0)).toList();

  /// Number of billed months used for the averages (up to 12).
  int get billedCount => billed.length;

  /// Average units per month over the billed months that are available.
  double get avgUnits => billed.isEmpty ? 0 : totalUnits12 / billed.length;

  /// Average bill per month over the billed months that are available.
  double get avgBill => billed.isEmpty ? 0 : totalBill12 / billed.length;

  double get totalUnits12 => billed.fold<double>(0, (a, m) => a + m.units);
  double get totalBill12 => billed.fold<double>(0, (a, m) => a + m.bill);

  /// Rupees per unit over the billed months.
  double get blendedRate => totalUnits12 > 0 ? totalBill12 / totalUnits12 : 0;

  Map<String, dynamic> toJson() => {
        'usc': usc,
        'discom': discom.code,
        'name': consumerName,
        'address': address,
        'fetchedAt': fetchedAt.toIso8601String(),
        'months': months.map((m) => m.toJson()).toList(),
        'bill': bill?.toJson(),
        'source': sourceLabel,
        'unitsEstimated': unitsEstimated,
        'category': category,
        'connection': connection.name,
        if (loadKw != null) 'loadKw': loadKw,
        'phase': phase,
      };

  /// Returns null when the saved data is damaged or its DISCOM is no longer known.
  static UscRecord? fromJson(Map<String, dynamic> j) {
    try {
      final d = discomByCode(j['discom'] as String?);
      if (d == null) return null;
      final b = j['bill'];
      return UscRecord(
        usc: j['usc'] as String,
        discom: d,
        consumerName: j['name'] as String? ?? '',
        address: j['address'] as String? ?? '',
        fetchedAt: DateTime.parse(j['fetchedAt'] as String),
        months: (j['months'] as List).map((e) => UscMonth.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        bill: b is Map ? BillDetail.fromJson(Map<String, dynamic>.from(b)) : null,
        sourceLabel: j['source'] as String? ?? '',
        unitsEstimated: j['unitsEstimated'] as bool? ?? false,
        category: j['category'] as String? ?? '',
        connection: UscConnection.values.firstWhere((c) => c.name == j['connection'], orElse: () => UscConnection.lt),
        loadKw: (j['loadKw'] as num?)?.toDouble(),
        phase: j['phase'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}

/// Error the UI shows as a message. [message] is safe to display.
class UscException implements Exception {
  final String message;
  const UscException(this.message);
  @override
  String toString() => message;
}

/// The portal wants the security code shown in [image] before it returns a bill.
/// Type the code and fetch again with the same [captchaId].
class UscCaptchaRequired extends UscException {
  final String captchaId;
  final String image;
  const UscCaptchaRequired(String message, {required this.captchaId, required this.image}) : super(message);
}

/// The portal needs the mobile number linked to the USC. Type it and fetch again.
class UscMobileRequired extends UscException {
  const UscMobileRequired(String message) : super(message);
}

/// Where the data comes from. The live portal connector implements this per DISCOM.
abstract class UscSource {
  /// Throws [UscException] with a readable message when data can't be fetched.
  /// [captchaId] comes back from a captcha challenge; send it with the typed [captcha].
  /// [mobile] is the 10-digit number linked to the USC, for portals that ask for it.
  /// [connection] says whether the number is an LT or an HT service.
  Future<UscRecord> fetch({
    required String usc,
    required UscDiscom discom,
    String? captcha,
    String? captchaId,
    String? mobile,
    UscConnection connection = UscConnection.lt,
  });

  /// True when this DISCOM needs the user to type the captcha shown by the portal.
  bool needsCaptcha(UscDiscom discom);

  /// True when this DISCOM can use the mobile number linked to the USC.
  bool offersMobile(UscDiscom discom);
}

/// Used until a portal connector is configured for a DISCOM. It never invents data.
class UnconfiguredUscSource implements UscSource {
  const UnconfiguredUscSource();

  @override
  bool needsCaptcha(UscDiscom discom) => true;

  @override
  bool offersMobile(UscDiscom discom) => false;

  @override
  Future<UscRecord> fetch({
    required String usc,
    required UscDiscom discom,
    String? captcha,
    String? captchaId,
    String? mobile,
    UscConnection connection = UscConnection.lt,
  }) async {
    throw UscException('${discom.code} lookup is not connected yet. No bill data was shown.');
  }
}

/// Saved USC lookups on this device.
class UscStore {
  static const _key = 'usc_records';

  static Future<List<UscRecord>> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw == null) return [];
      final list = jsonDecode(raw) as List;
      return list.map((e) => UscRecord.fromJson(Map<String, dynamic>.from(e as Map))).whereType<UscRecord>().toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<UscRecord> records) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(records.map((r) => r.toJson()).toList()));
    } catch (_) {
      // Saving is a convenience. The screen still works without it.
    }
  }
}

/// Result of pasting bill rows copied from a portal.
class PastedBills {
  final List<UscMonth> months;

  /// Lines that could not be read.
  final int skipped;
  const PastedBills(this.months, this.skipped);
}

const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

int? _monthIndex(String name) {
  if (name.length < 3) return null;
  final i = _monthShort.indexWhere((x) => x.toLowerCase() == name.substring(0, 3).toLowerCase());
  return i < 0 ? null : i;
}

int? _yearOf(String y) {
  final v = int.tryParse(y);
  if (v == null) return null;
  final full = y.length == 2 ? 2000 + v : v;
  return full >= 2000 && full <= 2100 ? full : null;
}

/// One month token found at the start of a text, and where the text after it begins.
class _MonthHit {
  final int year;
  final int month; // 0-11
  final int end;
  const _MonthHit(this.year, this.month, this.end);
}

/// Reads a month from the ways the portals write it: "Nov 2025", "NOV-25", "November, 2025",
/// "01-Nov-2025", "11/2025", "2025-11", "2025-11-09", "09-11-2025" and "202511".
/// With [anchored] the month has to start the text. Otherwise it may sit anywhere in it.
_MonthHit? _findMonth(String text, {required bool anchored}) {
  final pre = anchored ? r'^\s*' : '';
  // Day, month name and year: 01-Nov-2025
  var m = RegExp('$pre(\\d{1,2})[\\s\\-/.]([A-Za-z]{3})[A-Za-z]*[\\s\\-/.,\']*(\\d{4}|\\d{2})(?!\\d)').firstMatch(text);
  if (m != null) {
    final mi = _monthIndex(m.group(2)!);
    final y = _yearOf(m.group(3)!);
    if (mi != null && y != null) return _MonthHit(y, mi, m.end);
  }
  // Month name and year: Nov 2025, NOV-25, November, 2025
  final nameYear = RegExp('$pre([A-Za-z]{3})[A-Za-z]*\\.?[\\s\\-/,\']*(\\d{4}|\\d{2})(?!\\d)');
  for (final hit in nameYear.allMatches(text)) {
    final mi = _monthIndex(hit.group(1)!);
    final y = _yearOf(hit.group(2)!);
    if (mi != null && y != null) return _MonthHit(y, mi, hit.end);
    if (anchored) break;
  }
  // Year first: 2025-11 or 2025-11-09
  m = RegExp('$pre(\\d{4})[\\-/.](\\d{1,2})(?:[\\-/.](\\d{1,2})(?:[T ]\\d{1,2}:\\d{2}(?::\\d{2}(?:\\.\\d+)?)?(?:Z|[+\\-]\\d{2}:?\\d{2})?)?)?(?!\\d)').firstMatch(text);
  if (m != null) {
    final y = _yearOf(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    if (y != null && mo >= 1 && mo <= 12) return _MonthHit(y, mo - 1, m.end);
  }
  // Day first: 09-11-2025
  m = RegExp('$pre(\\d{1,2})[\\-/.](\\d{1,2})[\\-/.](\\d{4})(?!\\d)').firstMatch(text);
  if (m != null) {
    final y = _yearOf(m.group(3)!);
    final mo = int.parse(m.group(2)!);
    if (y != null && mo >= 1 && mo <= 12) return _MonthHit(y, mo - 1, m.end);
  }
  // Month and year: 11/2025
  m = RegExp('$pre(\\d{1,2})[\\-/.](\\d{4})(?!\\d)').firstMatch(text);
  if (m != null) {
    final y = _yearOf(m.group(2)!);
    final mo = int.parse(m.group(1)!);
    if (y != null && mo >= 1 && mo <= 12) return _MonthHit(y, mo - 1, m.end);
  }
  // Six digits: 202511
  m = RegExp('$pre(\\d{4})(\\d{2})(?!\\d)').firstMatch(text);
  if (m != null) {
    final y = _yearOf(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    if (y != null && mo >= 1 && mo <= 12) return _MonthHit(y, mo - 1, m.end);
  }
  return null;
}

/// "Nov 2025" for any month label the portals use, or null when it is not a month.
String? uscMonthLabel(String raw) {
  final h = _findMonth(raw.trim(), anchored: false);
  return h == null ? null : '${_monthShort[h.month]} ${h.year}';
}

/// A number that grows month by month (year * 12 + month), or null when [raw] is not a month.
int? uscMonthKey(String raw) {
  final h = _findMonth(raw.trim(), anchored: false);
  return h == null ? null : h.year * 12 + h.month;
}

/// "Nov 2025" for a month key made by [uscMonthKey].
String uscKeyLabel(int key) => '${_monthShort[key % 12]} ${key ~/ 12}';

int _clampInt(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);

/// Reads one pasted line: a month first, then units and bill as the first two numbers after it.
UscMonth? _readBillLine(String line) {
  // A serial number such as "1." or "3)" in front of the month is ignored.
  final body = line.replaceFirst(RegExp(r'^\s*\d{1,2}[.)]\s+'), '');
  final hit = _findMonth(body, anchored: true);
  if (hit == null) return null;
  final rest = body.substring(hit.end);
  final nums = <double>[];
  for (final n in RegExp(r'\d[\d,]*(?:\.\d+)?').allMatches(rest)) {
    final v = double.tryParse(n.group(0)!.replaceAll(',', ''));
    if (v != null) nums.add(v);
    if (nums.length == 2) break;
  }
  if (nums.length < 2) return null;
  if (nums[0] < 0 || nums[0] >= 1000000 || nums[1] < 0 || nums[1] >= 100000000) return null;
  return UscMonth(
    month: '${_monthShort[hit.month]} ${hit.year}',
    units: nums[0],
    bill: nums[1],
    pasted: true,
  );
}

/// Reads rows copied from a portal's bill history, one month per line, for example
/// "Nov 2025 360 2580", "NOV-2025 | 360 | 2,580.00" or "11/2025 360 Rs. 2580".
/// The first two numbers after the month are the units and the bill. Returns rows oldest first.
/// A repeated month keeps the last line. Lines without any digit (column headings) are ignored.
PastedBills parsePastedBills(String text) {
  final byKey = <int, UscMonth>{};
  var skipped = 0;
  for (final raw in text.split(RegExp(r'[\r\n]+'))) {
    final line = raw.trim();
    if (line.isEmpty || !RegExp(r'\d').hasMatch(line)) continue;
    final row = _readBillLine(line);
    if (row == null) {
      skipped++;
      continue;
    }
    byKey[uscMonthKey(row.month)!] = row;
  }
  final keys = byKey.keys.toList()..sort();
  return PastedBills([for (final k in keys) byKey[k]!], skipped);
}

/// Turns the captcha image from the portal into bytes. Accepts a data URL or plain base64.
/// Returns null when the text can't be decoded, so the form shows no image instead of failing.
Uint8List? decodeCaptchaImage(String image) {
  if (image.isEmpty) return null;
  final comma = image.indexOf(',');
  final raw = image.startsWith('data:') && comma >= 0 ? image.substring(comma + 1) : image;
  try {
    return base64Decode(raw);
  } catch (_) {
    return null;
  }
}
