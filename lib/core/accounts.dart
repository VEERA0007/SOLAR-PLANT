/// Who can sign in, and what each person sees.
///
/// Live build (Firebase + laptop server): the company directory on the laptop decides who can
/// sign in and what they see, and Firebase checks the SMS code. [kAccounts] is not used.
/// Demo build (no server address / Firebase keys baked in): the two entries in [kAccounts]
/// with their fixed test OTPs are used, so the app can be shown without any server.
enum UserRole { customer, employee }

class Account {
  final UserRole role;
  final String mobile;
  final String otp;
  final String name;
  final String designation;
  final String email;
  final String employeeId;
  final String department;
  final String branch;
  final String reportingTo;
  final String joined;
  final String emergencyContact;
  final String territory;
  final String shift;
  final bool isManager; // can approve leaves and tour bills and see the team

  // customer record (shown read-only in the customer profile)
  final String usc;
  final String address;
  final String pin;

  const Account({
    required this.role,
    required this.mobile,
    required this.otp,
    this.name = '',
    this.designation = '',
    this.email = '',
    this.employeeId = '',
    this.department = '',
    this.branch = '',
    this.reportingTo = '',
    this.joined = '',
    this.emergencyContact = '',
    this.territory = '',
    this.shift = '',
    this.isManager = false,
    this.usc = '',
    this.address = '',
    this.pin = '',
  });

  /// A person as the laptop server describes them (GET /api/session).
  factory Account.fromServer(Map<String, dynamic> j) {
    String t(String k) => (j[k] as String?) ?? '';
    return Account(
      role: j['role'] == 'employee' ? UserRole.employee : UserRole.customer,
      mobile: normalizeMobile(t('mobile')),
      otp: '',
      name: t('name'),
      designation: t('designation'),
      email: t('email'),
      employeeId: t('employeeId'),
      department: t('department'),
      branch: t('branch'),
      reportingTo: t('reportingTo'),
      joined: t('joined'),
      emergencyContact: t('emergencyContact'),
      territory: t('territory'),
      shift: t('shift'),
      isManager: j['role'] == 'employee' && j['isManager'] == true,
      usc: t('usc'),
      address: t('address'),
    );
  }

  Map<String, dynamic> toServerJson() => {
        'role': role == UserRole.employee ? 'employee' : 'customer',
        'mobile': mobile,
        'name': name,
        'designation': designation,
        'email': email,
        'employeeId': employeeId,
        'department': department,
        'branch': branch,
        'reportingTo': reportingTo,
        'joined': joined,
        'emergencyContact': emergencyContact,
        'territory': territory,
        'shift': shift,
        'isManager': isManager,
        'usc': usc,
        'address': address,
      };
}

/// The one office position everybody checks in against. Only the admin console on the laptop
/// can change it; phones receive it from the server.
class OfficeInfo {
  final String label;
  final double lat;
  final double lng;
  final double radiusM;
  const OfficeInfo({required this.label, required this.lat, required this.lng, required this.radiusM});

  factory OfficeInfo.fromJson(Map<String, dynamic> j) => OfficeInfo(
        label: ((j['label'] as String?) ?? '').isEmpty ? 'Office' : (j['label'] as String),
        lat: (j['lat'] as num?)?.toDouble() ?? kOfficeLat,
        lng: (j['lng'] as num?)?.toDouble() ?? kOfficeLng,
        radiusM: (j['radiusM'] as num?)?.toDouble() ?? kOfficeRadiusM,
      );

  Map<String, dynamic> toJson() => {'label': label, 'lat': lat, 'lng': lng, 'radiusM': radiusM};
}

/// One level of the company hierarchy (top first).
class HierarchyRow {
  final String designation;
  final String name;
  const HierarchyRow(this.designation, [this.name = '']);
  factory HierarchyRow.fromJson(Map<String, dynamic> j) => HierarchyRow((j['designation'] as String?) ?? '', (j['name'] as String?) ?? '');
  Map<String, dynamic> toJson() => {'designation': designation, 'name': name};
}

const List<Account> kAccounts = [
  Account(
    role: UserRole.customer,
    mobile: '9052840543',
    otp: '121026',
  ),
  Account(
    role: UserRole.employee,
    mobile: '9533334645',
    otp: '012027',
    designation: 'Sales Manager',
    email: 'testing@gmail.com',
    department: 'Sales',
    isManager: true,
  ),
];

/// Designations from the top of the company down: the CEO / MD, the Vice President, the Sales Manager
/// and the BDE (business development executive) at the bottom. A BDE reports to the Sales Manager, who
/// reports to the Vice President, who reports to the CEO / MD. The row whose title equals the
/// signed-in employee's designation is highlighted as "You".
const List<String> kHierarchy = [
  'CEO / MD',
  'Vice President',
  'Sales Manager',
  'BDE',
];

/// Built-in office position, used until the laptop server sends the real one (and in the demo
/// build). It is the Hyderabad regional office from the company's earlier TypeScript app.
/// Employees cannot change it: it is set in the admin console on the laptop.
const double kOfficeLat = 17.4126;
const double kOfficeLng = 78.4398;
const double kOfficeRadiusM = 50;
const OfficeInfo kDefaultOffice = OfficeInfo(label: 'Hyderabad Regional Office', lat: kOfficeLat, lng: kOfficeLng, radiusM: kOfficeRadiusM);

String onlyDigits(String v) => v.replaceAll(RegExp(r'\D'), '');

/// The 10-digit mobile number, whether typed with +91 / 0 or not.
String normalizeMobile(String v) {
  var d = onlyDigits(v);
  if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
  if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
  return d;
}

Account? accountFor(String mobile) {
  final m = normalizeMobile(mobile);
  for (final a in kAccounts) {
    if (a.mobile == m) return a;
  }
  return null;
}

/// Returns the account when the mobile + OTP pair is valid, otherwise null.
Account? verifyLogin(String mobile, String otp) {
  final a = accountFor(mobile);
  if (a == null) return null;
  return a.otp == onlyDigits(otp) ? a : null;
}
