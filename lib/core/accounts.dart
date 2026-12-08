/// Who can sign in, and what each person sees.
///
/// To add another customer or employee, add one entry to [kAccounts]. The OTPs here are
/// fixed test codes supplied by the owner: they are stored inside the app, so this is a
/// demo-grade login. A production login needs a server that sends and checks the SMS code.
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
  final bool canSetOffice;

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
    this.canSetOffice = false,
    this.usc = '',
    this.address = '',
    this.pin = '',
  });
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
    designation: 'Solar Manager',
    email: 'testing@gmail.com',
    department: 'Solar EPC & O&M',
    canSetOffice: true,
  ),
];

/// Designations from the top of the company down. The row whose title equals the signed-in
/// employee's designation is highlighted as "You".
const List<String> kHierarchy = [
  'Managing Director',
  'Director - Operations',
  'General Manager - Solar EPC & O&M',
  'Regional Manager',
  'Solar Manager',
  'Senior Engineer / Executive',
  'Site Engineer / O&M Technician',
];

/// Office centre used for "Office Check In" (50 m radius). Leave null until the real
/// office position is set: a signed-in manager can set it from the Attendance screen.
const double? kOfficeLat = null;
const double? kOfficeLng = null;
const double kOfficeRadiusM = 50;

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
