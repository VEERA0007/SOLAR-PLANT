// Documents of a lead: the checklist of papers a solar job needs (it depends on the customer's state)
// and the files an employee has uploaded for it.

/// The states and union territories a customer can be in.
const List<String> kIndianStates = [
  'Andaman and Nicobar Islands', 'Andhra Pradesh', 'Arunachal Pradesh', 'Assam', 'Bihar', 'Chandigarh', 'Chhattisgarh',
  'Dadra and Nagar Haveli and Daman and Diu', 'Delhi', 'Goa', 'Gujarat', 'Haryana', 'Himachal Pradesh', 'Jammu and Kashmir',
  'Jharkhand', 'Karnataka', 'Kerala', 'Ladakh', 'Lakshadweep', 'Madhya Pradesh', 'Maharashtra', 'Manipur', 'Meghalaya', 'Mizoram',
  'Nagaland', 'Odisha', 'Puducherry', 'Punjab', 'Rajasthan', 'Sikkim', 'Tamil Nadu', 'Telangana', 'Tripura', 'Uttar Pradesh',
  'Uttarakhand', 'West Bengal',
];

/// The state a new lead starts with (the office is in Hyderabad).
const String kDefaultLeadState = 'Telangana';

/// The steps of a job, from the first papers to the handover.
const List<String> kDocPhases = ['Customer papers', 'Quotation and order', 'Approvals', 'Installation', 'Commissioning and handover'];

/// One line of the checklist.
class DocItem {
  final String key, label, phase;
  final bool required, multi;
  const DocItem(this.key, this.label, this.phase, {this.required = true, this.multi = false});

  Map<String, dynamic> toJson() => {'key': key, 'label': label, 'phase': phase, 'required': required, 'multi': multi};
  factory DocItem.fromJson(Map<String, dynamic> j) => DocItem(
        (j['key'] as String?) ?? '',
        (j['label'] as String?) ?? '',
        kDocPhases.contains(j['phase']) ? j['phase'] as String : kDocPhases.first,
        required: j['required'] != false,
        multi: j['multi'] == true,
      );
}

const Map<String, String> _discom = {
  'Telangana': 'TGSPDCL / TGNPDCL',
  'Andhra Pradesh': 'APSPDCL / APEPDCL / APCPDCL',
  'Karnataka': 'BESCOM / MESCOM / HESCOM / GESCOM / CESC',
  'Tamil Nadu': 'TNPDCL (TANGEDCO)',
  'Kerala': 'KSEB',
  'Maharashtra': 'MSEDCL',
  'Gujarat': 'UGVCL / MGVCL / DGVCL / PGVCL',
  'Rajasthan': 'JVVNL / AVVNL / JdVVNL',
  'Odisha': 'TPCODL / TPNODL / TPSODL / TPWODL',
  'Madhya Pradesh': 'MP DISCOM',
  'Delhi': 'BSES / TPDDL',
  'Punjab': 'PSPCL',
  'Haryana': 'UHBVN / DHBVN',
  'West Bengal': 'WBSEDCL',
  'Uttar Pradesh': 'UPPCL DISCOM',
};

/// The built-in list for a state. It is the same list the server starts with, so a phone that has never
/// reached the server (or is offline) still shows the checklist. The office's own list replaces it after a sync.
List<DocItem> builtInDocs(String state) {
  final d = _discom[state] ?? 'DISCOM';
  final p = kDocPhases;
  return [
    DocItem('aadhaar', 'Aadhaar card (front and back)', p[0]),
    DocItem('pan', 'PAN card', p[0]),
    DocItem('photo', 'Customer passport-size photo', p[0], required: false),
    DocItem('elec_bill', 'Latest electricity bill', p[0]),
    DocItem('ownership', 'Property ownership proof (sale deed / house tax receipt)', p[0]),
    DocItem('bank', 'Bank passbook or cancelled cheque (for subsidy)', p[0]),
    DocItem('site_photos', 'Roof and site photos', p[0], multi: true),
    DocItem('quotation', 'Quotation given to the customer (PDF)', p[1], multi: true),
    DocItem('signed_order', 'Signed quotation / work order', p[1]),
    DocItem('advance', 'Advance payment receipt', p[1]),
    DocItem('survey', 'Site survey report', p[1], required: false),
    DocItem('layout', 'Roof layout / single-line diagram', p[1], required: false),
    DocItem('discom_app', '$d application and acknowledgement', p[2]),
    DocItem('discom_feasibility', '$d technical feasibility approval', p[2]),
    DocItem('subsidy_app', 'PM Surya Ghar portal application', p[2]),
    DocItem('net_meter_agreement', 'Net-metering agreement', p[2]),
    DocItem('noc', 'NOC from owner / society (if needed)', p[2], required: false),
    DocItem('install_photos', 'Installation photos (panels, inverter, earthing)', p[3], multi: true),
    DocItem('serials', 'Panel and inverter serial numbers / warranty cards', p[3]),
    DocItem('invoice', 'Tax invoice', p[3]),
    DocItem('inspection', 'Inspection / test report', p[4], required: false),
    DocItem('net_meter_report', 'Net meter installation and commissioning report', p[4]),
    DocItem('commission_cert', 'Commissioning certificate', p[4]),
    DocItem('subsidy_claim', 'Subsidy claim / receipt', p[4]),
    DocItem('final_receipt', 'Final payment receipt', p[4]),
    DocItem('handover', 'Handover, O&M and warranty papers', p[4], required: false),
  ];
}

/// A file kept inside a lead. [sent] is false until the laptop server has the file; [ref] is the copy on this phone.
class LeadDoc {
  final String id, key;
  String name, mime, ref;
  int size, ms;
  bool sent;
  LeadDoc({required this.id, required this.key, required this.name, this.mime = '', this.size = 0, required this.ms, this.sent = false, this.ref = ''});

  Map<String, dynamic> toJson() => {'id': id, 'key': key, 'name': name, 'mime': mime, 'size': size, 'ms': ms, 'sent': sent, 'ref': ref};
  factory LeadDoc.fromJson(Map<String, dynamic> j) => LeadDoc(
        id: (j['id'] as String?) ?? '',
        key: (j['key'] as String?) ?? 'other',
        name: (j['name'] as String?) ?? '',
        mime: (j['mime'] as String?) ?? '',
        size: (j['size'] as num?)?.toInt() ?? 0,
        ms: (j['ms'] as num?)?.toInt() ?? 0,
        // a file the server lists is on the server; the phone's own records say it themselves
        sent: j['sent'] is bool ? j['sent'] as bool : true,
        ref: (j['ref'] as String?) ?? '',
      );

  bool get isImage => mime.startsWith('image/');
}

/// How many of the needed documents of a lead are in.
class DocProgress {
  final int done, total;
  const DocProgress(this.done, this.total);
  double get fraction => total == 0 ? 1 : done / total;
  bool get complete => done >= total;
}

DocProgress docProgress(List<DocItem> items, List<LeadDoc> docs) {
  final have = {for (final d in docs) d.key};
  final need = items.where((i) => i.required).toList();
  return DocProgress(need.where((i) => have.contains(i.key)).length, need.length);
}

/// The kind of file from its name, for files picked on this phone.
String mimeFromName(String name) {
  final n = name.toLowerCase();
  if (n.endsWith('.pdf')) return 'application/pdf';
  if (n.endsWith('.jpg') || n.endsWith('.jpeg')) return 'image/jpeg';
  if (n.endsWith('.png')) return 'image/png';
  if (n.endsWith('.webp')) return 'image/webp';
  if (n.endsWith('.docx')) return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
  if (n.endsWith('.xlsx')) return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  if (n.endsWith('.doc')) return 'application/msword';
  if (n.endsWith('.xls')) return 'application/vnd.ms-excel';
  return '';
}

/// Names that are safe in a file path.
String safeFileName(String name) {
  final n = name.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
  return n.length > 80 ? n.substring(n.length - 80) : n;
}
