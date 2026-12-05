enum UserRole { customer, employee }

class AuthSession {
  final UserRole role;
  final String mobileNumber;
  final String? email;
  final String loggedInAtIso;

  const AuthSession({
    required this.role,
    required this.mobileNumber,
    this.email,
    required this.loggedInAtIso,
  });

  Map<String, dynamic> toJson() => {
        'role': role.name,
        'mobileNumber': mobileNumber,
        'email': email,
        'loggedInAtIso': loggedInAtIso,
      };

  factory AuthSession.fromJson(Map<String, dynamic> j) => AuthSession(
        role: j['role'] == 'employee' ? UserRole.employee : UserRole.customer,
        mobileNumber: (j['mobileNumber'] as String?) ?? '',
        email: j['email'] as String?,
        loggedInAtIso: (j['loggedInAtIso'] as String?) ?? DateTime.now().toIso8601String(),
      );
}

class HierarchyNode {
  final int level;
  final String designation;
  final String personName;
  final String department;
  final bool isCurrentUser;

  const HierarchyNode({
    required this.level,
    required this.designation,
    required this.personName,
    required this.department,
    this.isCurrentUser = false,
  });
}

class EmployeeProfile {
  final String employeeId;
  final String fullName;
  final String mobileNumber;
  final String email;
  final String designation;
  final String department;
  final String branch;
  final String reportingManager;
  final String joiningDate;
  final String? photoBase64;
  final List<HierarchyNode> hierarchy;

  const EmployeeProfile({
    this.employeeId = 'GS-EMP-1024',
    this.fullName = 'Veera Solar Manager',
    this.mobileNumber = '9533334645',
    this.email = 'testing@gmial.com',
    this.designation = 'Solar Manager',
    this.department = 'EPC Operations & Rooftop Sales',
    this.branch = 'Hyderabad HQ, Telangana',
    this.reportingManager = 'Regional Operations Director',
    this.joiningDate = '2024-04-01',
    this.photoBase64,
    this.hierarchy = const [
      HierarchyNode(level: 1, designation: 'Managing Director', personName: 'Gen Solar Leadership', department: 'Executive'),
      HierarchyNode(level: 2, designation: 'VP — Solar EPC & O&M', personName: 'Operations Head', department: 'EPC Division'),
      HierarchyNode(level: 3, designation: 'Regional Operations Director', personName: 'Telangana & AP Zone', department: 'Regional Ops'),
      HierarchyNode(level: 4, designation: 'Solar Manager', personName: 'Veera Solar Manager', department: 'EPC Operations & Rooftop Sales', isCurrentUser: true),
      HierarchyNode(level: 5, designation: 'Site Engineers & O&M Technicians', personName: 'Field Execution Team (6)', department: 'Installation & O&M'),
    ],
  });
}

class CustomerInstallationProfile {
  final String customerName;
  final String consumerNumber;
  final String mobileNumber;
  final String pinCode;
  final String email;
  final String address;
  final String city;
  final double systemCapacityKwp;
  final double roofAreaSqft;
  final String roofType;
  final String panelBrand;
  final String inverterModel;
  final String installationDate;
  final int warrantyYears;
  final String phaseType;
  final String installerContact;

  const CustomerInstallationProfile({
    this.customerName = 'Gen Solar Consumer',
    this.consumerNumber = 'TS-HYD-102948',
    this.mobileNumber = '9052840543',
    this.pinCode = '500034',
    this.email = 'customer@gensolar.in',
    this.address = 'Banjara Hills, Hyderabad, Telangana',
    this.city = 'Hyderabad, Telangana',
    this.systemCapacityKwp = 3.3,
    this.roofAreaSqft = 700,
    this.roofType = 'RCC Flat',
    this.panelBrand = 'PREMIER / WAAREE 550Wp Mono PERC Bifacial',
    this.inverterModel = '',
    this.installationDate = '2025-04-18',
    this.warrantyYears = 25,
    this.phaseType = 'Single Phase',
    this.installerContact = '+91 95333 34645',
  });

  CustomerInstallationProfile copyWith({
    String? customerName,
    String? consumerNumber,
    String? mobileNumber,
    String? pinCode,
    String? email,
    String? address,
    String? city,
    double? systemCapacityKwp,
    double? roofAreaSqft,
    String? roofType,
    String? panelBrand,
    String? inverterModel,
    String? installationDate,
    int? warrantyYears,
    String? phaseType,
    String? installerContact,
  }) =>
      CustomerInstallationProfile(
        customerName: customerName ?? this.customerName,
        consumerNumber: consumerNumber ?? this.consumerNumber,
        mobileNumber: mobileNumber ?? this.mobileNumber,
        pinCode: pinCode ?? this.pinCode,
        email: email ?? this.email,
        address: address ?? this.address,
        city: city ?? this.city,
        systemCapacityKwp: systemCapacityKwp ?? this.systemCapacityKwp,
        roofAreaSqft: roofAreaSqft ?? this.roofAreaSqft,
        roofType: roofType ?? this.roofType,
        panelBrand: panelBrand ?? this.panelBrand,
        inverterModel: inverterModel ?? this.inverterModel,
        installationDate: installationDate ?? this.installationDate,
        warrantyYears: warrantyYears ?? this.warrantyYears,
        phaseType: phaseType ?? this.phaseType,
        installerContact: installerContact ?? this.installerContact,
      );

  Map<String, dynamic> toJson() => {
        'customerName': customerName,
        'consumerNumber': consumerNumber,
        'mobileNumber': mobileNumber,
        'pinCode': pinCode,
        'email': email,
        'address': address,
        'city': city,
        'systemCapacityKwp': systemCapacityKwp,
        'roofAreaSqft': roofAreaSqft,
        'roofType': roofType,
        'panelBrand': panelBrand,
        'inverterModel': inverterModel,
        'installationDate': installationDate,
        'warrantyYears': warrantyYears,
        'phaseType': phaseType,
        'installerContact': installerContact,
      };

  factory CustomerInstallationProfile.fromJson(Map<String, dynamic> j) => CustomerInstallationProfile(
        customerName: (j['customerName'] as String?) ?? 'Gen Solar Consumer',
        consumerNumber: (j['consumerNumber'] as String?) ?? 'TS-HYD-102948',
        mobileNumber: (j['mobileNumber'] as String?) ?? '9052840543',
        pinCode: (j['pinCode'] as String?) ?? '500034',
        email: (j['email'] as String?) ?? 'customer@gensolar.in',
        address: (j['address'] as String?) ?? 'Banjara Hills, Hyderabad, Telangana',
        city: (j['city'] as String?) ?? 'Hyderabad, Telangana',
        systemCapacityKwp: (j['systemCapacityKwp'] as num?)?.toDouble() ?? 3.3,
        roofAreaSqft: (j['roofAreaSqft'] as num?)?.toDouble() ?? 700,
        roofType: (j['roofType'] as String?) ?? 'RCC Flat',
        panelBrand: (j['panelBrand'] as String?) ?? 'PREMIER / WAAREE 550Wp Mono PERC Bifacial',
        inverterModel: (j['inverterModel'] as String?) ?? '',
        installationDate: (j['installationDate'] as String?) ?? '2025-04-18',
        warrantyYears: (j['warrantyYears'] as num?)?.toInt() ?? 25,
        phaseType: (j['phaseType'] as String?) ?? 'Single Phase',
        installerContact: (j['installerContact'] as String?) ?? '+91 95333 34645',
      );
}

class AttendanceRecord {
  final String id;
  final String dateKey;
  final String checkInTime;
  final String? checkOutTime;
  final bool inOffice;
  final double distanceMeters;
  final double? latitude;
  final double? longitude;
  final String locationLabel;
  final String? facePhotoPath; // Saved locally from LIVE front camera only

  const AttendanceRecord({
    required this.id,
    required this.dateKey,
    required this.checkInTime,
    this.checkOutTime,
    required this.inOffice,
    required this.distanceMeters,
    this.latitude,
    this.longitude,
    required this.locationLabel,
    this.facePhotoPath,
  });

  AttendanceRecord copyWith({String? checkOutTime}) => AttendanceRecord(
        id: id,
        dateKey: dateKey,
        checkInTime: checkInTime,
        checkOutTime: checkOutTime ?? this.checkOutTime,
        inOffice: inOffice,
        distanceMeters: distanceMeters,
        latitude: latitude,
        longitude: longitude,
        locationLabel: locationLabel,
        facePhotoPath: facePhotoPath,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateKey': dateKey,
        'checkInTime': checkInTime,
        'checkOutTime': checkOutTime,
        'inOffice': inOffice,
        'distanceMeters': distanceMeters,
        'latitude': latitude,
        'longitude': longitude,
        'locationLabel': locationLabel,
        'facePhotoPath': facePhotoPath,
      };

  factory AttendanceRecord.fromJson(Map<String, dynamic> j) => AttendanceRecord(
        id: (j['id'] as String?) ?? '',
        dateKey: (j['dateKey'] as String?) ?? '',
        checkInTime: (j['checkInTime'] as String?) ?? '',
        checkOutTime: j['checkOutTime'] as String?,
        inOffice: (j['inOffice'] as bool?) ?? false,
        distanceMeters: (j['distanceMeters'] as num?)?.toDouble() ?? 0,
        latitude: (j['latitude'] as num?)?.toDouble(),
        longitude: (j['longitude'] as num?)?.toDouble(),
        locationLabel: (j['locationLabel'] as String?) ?? '',
        facePhotoPath: j['facePhotoPath'] as String?,
      );
}

class LeaveRequest {
  final String id;
  final String leaveType;
  final String fromDate;
  final String toDate;
  final String reason;
  final String status;

  const LeaveRequest({
    required this.id,
    required this.leaveType,
    required this.fromDate,
    required this.toDate,
    required this.reason,
    this.status = 'Pending Approval',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'leaveType': leaveType,
        'fromDate': fromDate,
        'toDate': toDate,
        'reason': reason,
        'status': status,
      };

  factory LeaveRequest.fromJson(Map<String, dynamic> j) => LeaveRequest(
        id: (j['id'] as String?) ?? '',
        leaveType: (j['leaveType'] as String?) ?? 'Casual Leave',
        fromDate: (j['fromDate'] as String?) ?? '',
        toDate: (j['toDate'] as String?) ?? '',
        reason: (j['reason'] as String?) ?? '',
        status: (j['status'] as String?) ?? 'Pending Approval',
      );
}

class TourBillRecord {
  final String id;
  final String date;
  final String siteName;
  final String expenseCategory;
  final double distanceKm;
  final double amountInr;
  final String notes;
  final String status;

  const TourBillRecord({
    required this.id,
    required this.date,
    required this.siteName,
    required this.expenseCategory,
    required this.distanceKm,
    required this.amountInr,
    required this.notes,
    this.status = 'Submitted',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'siteName': siteName,
        'expenseCategory': expenseCategory,
        'distanceKm': distanceKm,
        'amountInr': amountInr,
        'notes': notes,
        'status': status,
      };

  factory TourBillRecord.fromJson(Map<String, dynamic> j) => TourBillRecord(
        id: (j['id'] as String?) ?? '',
        date: (j['date'] as String?) ?? '',
        siteName: (j['siteName'] as String?) ?? '',
        expenseCategory: (j['expenseCategory'] as String?) ?? 'Travel / Fuel',
        distanceKm: (j['distanceKm'] as num?)?.toDouble() ?? 0,
        amountInr: (j['amountInr'] as num?)?.toDouble() ?? 0,
        notes: (j['notes'] as String?) ?? '',
        status: (j['status'] as String?) ?? 'Submitted',
      );
}

class SolarLead {
  final String id;
  final String customerName;
  final String mobileNumber;
  final String siteAddress;
  final double estCapacityKwp;
  final String stage; // New, Site Survey, Quotation Sent, Negotiation, Won
  final String notes;
  final String createdAt;

  const SolarLead({
    required this.id,
    required this.customerName,
    required this.mobileNumber,
    required this.siteAddress,
    required this.estCapacityKwp,
    this.stage = 'New',
    this.notes = '',
    required this.createdAt,
  });

  SolarLead copyWith({String? stage, String? notes}) => SolarLead(
        id: id,
        customerName: customerName,
        mobileNumber: mobileNumber,
        siteAddress: siteAddress,
        estCapacityKwp: estCapacityKwp,
        stage: stage ?? this.stage,
        notes: notes ?? this.notes,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'customerName': customerName,
        'mobileNumber': mobileNumber,
        'siteAddress': siteAddress,
        'estCapacityKwp': estCapacityKwp,
        'stage': stage,
        'notes': notes,
        'createdAt': createdAt,
      };

  factory SolarLead.fromJson(Map<String, dynamic> j) => SolarLead(
        id: (j['id'] as String?) ?? '',
        customerName: (j['customerName'] as String?) ?? '',
        mobileNumber: (j['mobileNumber'] as String?) ?? '',
        siteAddress: (j['siteAddress'] as String?) ?? '',
        estCapacityKwp: (j['estCapacityKwp'] as num?)?.toDouble() ?? 3.0,
        stage: (j['stage'] as String?) ?? 'New',
        notes: (j['notes'] as String?) ?? '',
        createdAt: (j['createdAt'] as String?) ?? '',
      );
}

class SolarQuotation {
  final String id;
  final String quoteNumber;
  final String plantTitle;
  final String customerName;
  final String customerMobile;
  final String siteAddress;
  final String consumerCategory; // Residential, Commercial, Industrial, Agricultural
  final String moduleStandard; // DCR, Non-DCR
  final String systemType; // On-Grid, Hybrid, Off-Grid
  final String phaseType; // 1-Phase, 3-Phase
  final double capacityKwp;
  final double ratePerKwInr;
  final double gstPercent;
  final double subsidyInr;
  final double tariffPerKwh;
  final String createdAt;

  const SolarQuotation({
    required this.id,
    required this.quoteNumber,
    required this.plantTitle,
    required this.customerName,
    required this.customerMobile,
    required this.siteAddress,
    this.consumerCategory = 'Residential',
    this.moduleStandard = 'DCR',
    this.systemType = 'On-Grid',
    this.phaseType = '1-Phase',
    required this.capacityKwp,
    this.ratePerKwInr = 62000,
    this.gstPercent = 8.9,
    this.subsidyInr = 78000,
    this.tariffPerKwh = 8.0,
    required this.createdAt,
  });

  double get basicCostInr => capacityKwp * ratePerKwInr;
  double get gstAmountInr => basicCostInr * (gstPercent / 100.0);
  double get grossTurnkeyInr => basicCostInr + gstAmountInr;
  double get netPayableInr => (grossTurnkeyInr - subsidyInr).clamp(0, double.infinity);

  Map<String, dynamic> toJson() => {
        'id': id,
        'quoteNumber': quoteNumber,
        'plantTitle': plantTitle,
        'customerName': customerName,
        'customerMobile': customerMobile,
        'siteAddress': siteAddress,
        'consumerCategory': consumerCategory,
        'moduleStandard': moduleStandard,
        'systemType': systemType,
        'phaseType': phaseType,
        'capacityKwp': capacityKwp,
        'ratePerKwInr': ratePerKwInr,
        'gstPercent': gstPercent,
        'subsidyInr': subsidyInr,
        'tariffPerKwh': tariffPerKwh,
        'createdAt': createdAt,
      };

  factory SolarQuotation.fromJson(Map<String, dynamic> j) => SolarQuotation(
        id: (j['id'] as String?) ?? '',
        quoteNumber: (j['quoteNumber'] as String?) ?? '',
        plantTitle: (j['plantTitle'] as String?) ?? '',
        customerName: (j['customerName'] as String?) ?? '',
        customerMobile: (j['customerMobile'] as String?) ?? '',
        siteAddress: (j['siteAddress'] as String?) ?? '',
        consumerCategory: (j['consumerCategory'] as String?) ?? 'Residential',
        moduleStandard: (j['moduleStandard'] as String?) ?? 'DCR',
        systemType: (j['systemType'] as String?) ?? 'On-Grid',
        phaseType: (j['phaseType'] as String?) ?? '1-Phase',
        capacityKwp: (j['capacityKwp'] as num?)?.toDouble() ?? 3.0,
        ratePerKwInr: (j['ratePerKwInr'] as num?)?.toDouble() ?? 62000,
        gstPercent: (j['gstPercent'] as num?)?.toDouble() ?? 8.9,
        subsidyInr: (j['subsidyInr'] as num?)?.toDouble() ?? 78000,
        tariffPerKwh: (j['tariffPerKwh'] as num?)?.toDouble() ?? 8.0,
        createdAt: (j['createdAt'] as String?) ?? '',
      );
}

// Official Demo Login Credentials (exact match with web app)
const String kCustomerDemoMobile = '9052840543';
const String kCustomerDemoOtp = '121026';
const String kEmployeeDemoMobile = '9533334645';
const String kEmployeeDemoOtp = '012027';

// Office Premises Coordinates (Hyderabad HQ) & 50m Geofence Radius
const double kOfficeLat = 17.4126;
const double kOfficeLng = 78.4482;
const double kOfficeGeofenceRadiusMeters = 50.0;
