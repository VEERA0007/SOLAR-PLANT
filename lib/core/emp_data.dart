import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'lead_docs.dart';
import 'project.dart';

String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String clockText(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${h.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// "06:03:45 AM": the time with seconds, for the clock that runs on the welcome card.
String clockSecText(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${h.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

String dateText(DateTime d) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day.toString().padLeft(2, '0')} ${m[d.month - 1]} ${d.year}';
}

/// One check-in / check-out session. A day can hold several sessions, so after a
/// check-out the employee can check in again.
///
/// With the laptop server, [inOffice] and [distanceM] are judged again by the server against
/// the one office position, and the server's answer replaces the phone's guess.
class Attendance {
  final String id;
  final String day;
  final int inMs;
  int? outMs;
  bool inOffice;
  double distanceM; // distance to the office at check-in, -1 when no office is set
  final double lat, lng;
  String photo; // live camera photo on this phone (empty for Office Check In)
  bool hasPhoto; // the photo is stored on the laptop server
  double? outLat, outLng;

  Attendance({
    required this.id,
    required this.day,
    required this.inMs,
    this.outMs,
    required this.inOffice,
    required this.distanceM,
    required this.lat,
    required this.lng,
    this.photo = '',
    this.hasPhoto = false,
    this.outLat,
    this.outLng,
  });

  Duration get worked => Duration(milliseconds: (outMs ?? DateTime.now().millisecondsSinceEpoch) - inMs);

  Map<String, dynamic> toJson() => {
        'id': id, 'day': day, 'inMs': inMs, 'outMs': outMs, 'inOffice': inOffice, 'distanceM': distanceM,
        'lat': lat, 'lng': lng, 'photo': photo, 'hasPhoto': hasPhoto, 'outLat': outLat, 'outLng': outLng,
      };

  /// What the server gets (the picture travels separately).
  Map<String, dynamic> pushJson() => {
        'id': id, 'day': day, 'inMs': inMs, 'outMs': outMs, 'inOffice': inOffice, 'distanceM': distanceM,
        'lat': lat, 'lng': lng, 'outLat': outLat, 'outLng': outLng,
      };

  factory Attendance.fromJson(Map<String, dynamic> j) => Attendance(
        id: (j['id'] as String?) ?? '',
        day: (j['day'] as String?) ?? '',
        inMs: (j['inMs'] as num?)?.toInt() ?? 0,
        outMs: (j['outMs'] as num?)?.toInt(),
        inOffice: (j['inOffice'] as bool?) ?? false,
        distanceM: (j['distanceM'] as num?)?.toDouble() ?? -1,
        lat: (j['lat'] as num?)?.toDouble() ?? 0,
        lng: (j['lng'] as num?)?.toDouble() ?? 0,
        photo: (j['photo'] as String?) ?? '',
        hasPhoto: (j['hasPhoto'] as bool?) ?? false,
        outLat: (j['outLat'] as num?)?.toDouble(),
        outLng: (j['outLng'] as num?)?.toDouble(),
      );
}

class LeaveReq {
  final String id, type, from, to, reason;
  String status;
  final int createdMs;
  String decidedBy, decisionNote;
  LeaveReq({
    required this.id,
    required this.type,
    required this.from,
    required this.to,
    required this.reason,
    this.status = 'Pending',
    required this.createdMs,
    this.decidedBy = '',
    this.decisionNote = '',
  });

  int get days {
    final a = DateTime.tryParse(from), b = DateTime.tryParse(to);
    if (a == null || b == null) return 1;
    return b.difference(a).inDays.abs() + 1;
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'type': type, 'from': from, 'to': to, 'reason': reason, 'status': status, 'createdMs': createdMs,
        'decidedBy': decidedBy, 'decisionNote': decisionNote,
      };
  Map<String, dynamic> pushJson() => {'id': id, 'type': type, 'from': from, 'to': to, 'reason': reason, 'status': status, 'createdMs': createdMs};
  factory LeaveReq.fromJson(Map<String, dynamic> j) => LeaveReq(
        id: (j['id'] as String?) ?? '',
        type: (j['type'] as String?) ?? 'Casual leave',
        from: (j['from'] as String?) ?? '',
        to: (j['to'] as String?) ?? '',
        reason: (j['reason'] as String?) ?? '',
        status: (j['status'] as String?) ?? 'Pending',
        createdMs: (j['createdMs'] as num?)?.toInt() ?? 0,
        decidedBy: (j['decidedBy'] as String?) ?? '',
        decisionNote: (j['decisionNote'] as String?) ?? '',
      );
}

class TourBill {
  final String id, date, site, category, notes;
  final double km, amount;

  /// Rupees per kilometre this bill was worked out at.
  final double rate;

  /// Proof pictures kept on this phone (file paths, or data: URLs on the web).
  List<String> proofs;

  /// How many proof pictures the office has seen for this bill (set by the server).
  int proofCount;

  /// How many of [proofs] have already been sent to the laptop server (this phone only).
  int proofsSent;
  String status;
  String decidedBy, decisionNote;
  TourBill({
    required this.id,
    required this.date,
    required this.site,
    required this.category,
    required this.km,
    required this.amount,
    this.rate = 3,
    List<String>? proofs,
    this.proofCount = 0,
    this.proofsSent = 0,
    this.notes = '',
    this.status = 'Submitted',
    this.decidedBy = '',
    this.decisionNote = '',
  }) : proofs = proofs ?? [];

  /// Proof pictures this bill has, here or on the server.
  int get proofTotal => proofs.length > proofCount ? proofs.length : proofCount;

  Map<String, dynamic> toJson() => {
        'id': id, 'date': date, 'site': site, 'category': category, 'km': km, 'amount': amount, 'notes': notes, 'status': status,
        'decidedBy': decidedBy, 'decisionNote': decisionNote, 'rate': rate, 'proofs': proofs, 'proofCount': proofTotal, 'proofsSent': proofsSent,
      };

  /// What the server gets (the pictures travel separately; only how many there are is sent).
  Map<String, dynamic> pushJson() => {
        'id': id, 'date': date, 'site': site, 'category': category, 'km': km, 'amount': amount, 'notes': notes, 'status': status,
        'rate': rate, 'proofs': proofs.length,
      };
  factory TourBill.fromJson(Map<String, dynamic> j) {
    final p = j['proofs'];
    final list = p is List ? p.whereType<String>().toList() : <String>[];
    final n = (j['proofCount'] as num?)?.toInt() ?? (p is num ? p.toInt() : list.length);
    return TourBill(
      id: (j['id'] as String?) ?? '',
      date: (j['date'] as String?) ?? '',
      site: (j['site'] as String?) ?? '',
      category: (j['category'] as String?) ?? 'Travel / fuel',
      km: (j['km'] as num?)?.toDouble() ?? 0,
      amount: (j['amount'] as num?)?.toDouble() ?? 0,
      rate: (j['rate'] as num?)?.toDouble() ?? 3,
      proofs: list,
      proofCount: n,
      proofsSent: (j['proofsSent'] as num?)?.toInt() ?? 0,
      notes: (j['notes'] as String?) ?? '',
      status: (j['status'] as String?) ?? 'Submitted',
      decidedBy: (j['decidedBy'] as String?) ?? '',
      decisionNote: (j['decisionNote'] as String?) ?? '',
    );
  }
}

const List<String> kLeadStages = ['New', 'Site survey', 'Quotation sent', 'Negotiation', 'Won', 'Lost'];

class Lead {
  final String id;
  String name, mobile, address, state, source, stage, notes;
  double kwp;
  final int createdMs;
  int updatedMs;
  /// Papers kept in this lead (the checklist depends on [state]). The server keeps the master list.
  List<LeadDoc> docs;

  /// Follow-up reminder: when to contact this customer next (epoch ms, 0 = no reminder) and what for.
  int followUpMs;
  String followUpNote;

  /// Project status the customer sees: how many of [kProjectSteps] are finished, a note for the customer, when it last
  /// changed, and the log of changes (so each step shows the day it was done).
  int projectDone;
  String projectNote;
  int projectUpdatedMs;
  List<ProjectLogEntry> projectLog;
  Lead({
    required this.id,
    required this.name,
    required this.mobile,
    this.address = '',
    this.state = '',
    this.source = 'Walk-in',
    this.stage = 'New',
    this.notes = '',
    this.kwp = 0,
    required this.createdMs,
    int? updatedMs,
    List<LeadDoc>? docs,
    this.followUpMs = 0,
    this.followUpNote = '',
    this.projectDone = 0,
    this.projectNote = '',
    this.projectUpdatedMs = 0,
    List<ProjectLogEntry>? projectLog,
  })  : updatedMs = updatedMs ?? createdMs,
        docs = docs ?? [],
        projectLog = projectLog ?? [];

  /// Moves the project to [done] finished steps and records it, with a note for the customer.
  void setProject(int done, String note, int nowMs) {
    projectDone = done.clamp(0, kProjectSteps.length);
    projectNote = note.trim();
    projectUpdatedMs = nowMs;
    projectLog.add(ProjectLogEntry(projectDone, nowMs, projectNote));
    if (projectLog.length > 40) projectLog = projectLog.sublist(projectLog.length - 40);
  }

  /// A project that has been started (at least one step done, or the lead is Won) is listed for the customer.
  bool get hasProject => projectUpdatedMs > 0;

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'mobile': mobile, 'address': address, 'state': state, 'source': source, 'stage': stage,
        'notes': notes, 'kwp': kwp, 'createdMs': createdMs, 'updatedMs': updatedMs,
        'docs': docs.map((d) => d.toJson()).toList(),
        'followUpMs': followUpMs, 'followUpNote': followUpNote,
        'projectDone': projectDone, 'projectNote': projectNote, 'projectUpdatedMs': projectUpdatedMs,
        'projectLog': projectLog.map((e) => e.toJson()).toList(),
      };

  /// What is sent to the server: the papers have their own calls, so they are left out.
  Map<String, dynamic> pushJson() => {...toJson()}..remove('docs');

  factory Lead.fromJson(Map<String, dynamic> j) {
    final raw = j['docs'];
    final rawLog = j['projectLog'];
    final log = rawLog is List ? rawLog.whereType<Map>().map((e) => ProjectLogEntry.fromJson(e.cast<String, dynamic>())).toList() : <ProjectLogEntry>[];
    return Lead(
      id: (j['id'] as String?) ?? '',
      name: (j['name'] as String?) ?? '',
      mobile: (j['mobile'] as String?) ?? '',
      address: (j['address'] as String?) ?? '',
      state: (j['state'] as String?) ?? '',
      source: (j['source'] as String?) ?? 'Walk-in',
      stage: (j['stage'] as String?) ?? 'New',
      notes: (j['notes'] as String?) ?? '',
      kwp: (j['kwp'] as num?)?.toDouble() ?? 0,
      createdMs: (j['createdMs'] as num?)?.toInt() ?? 0,
      updatedMs: (j['updatedMs'] as num?)?.toInt(),
      docs: raw is List ? raw.whereType<Map>().map((e) => LeadDoc.fromJson(e.cast<String, dynamic>())).where((d) => d.id.isNotEmpty).toList() : null,
      followUpMs: (j['followUpMs'] as num?)?.toInt() ?? 0,
      followUpNote: (j['followUpNote'] as String?) ?? '',
      projectDone: ((j['projectDone'] as num?)?.toInt() ?? 0).clamp(0, kProjectSteps.length),
      projectNote: (j['projectNote'] as String?) ?? '',
      projectUpdatedMs: (j['projectUpdatedMs'] as num?)?.toInt() ?? 0,
      projectLog: log,
    );
  }
}

/// A quotation that was generated, kept so it can be downloaded again.
class QuoteRec {
  final String id, number, title, customer, mobile, place;
  final double kwp, net;
  final int createdMs;
  final Map<String, dynamic> data; // the full quotation input

  QuoteRec({required this.id, required this.number, required this.title, required this.customer, required this.mobile, required this.place, required this.kwp, required this.net, required this.createdMs, required this.data});

  Map<String, dynamic> toJson() => {
        'id': id, 'number': number, 'title': title, 'customer': customer, 'mobile': mobile, 'place': place,
        'kwp': kwp, 'net': net, 'createdMs': createdMs, 'data': data,
      };
  factory QuoteRec.fromJson(Map<String, dynamic> j) => QuoteRec(
        id: (j['id'] as String?) ?? '',
        number: (j['number'] as String?) ?? '',
        title: (j['title'] as String?) ?? '',
        customer: (j['customer'] as String?) ?? '',
        mobile: (j['mobile'] as String?) ?? '',
        place: (j['place'] as String?) ?? '',
        kwp: (j['kwp'] as num?)?.toDouble() ?? 0,
        net: (j['net'] as num?)?.toDouble() ?? 0,
        createdMs: (j['createdMs'] as num?)?.toInt() ?? 0,
        data: ((j['data'] as Map?) ?? const {}).cast<String, dynamic>(),
      );
}

/// The kinds of record that travel to the laptop server.
const List<String> kSyncKinds = ['attendance', 'leaves', 'tours', 'leads', 'quotes'];

/// Local changes that still have to be sent, taken at one moment.
class PushSet {
  final Map<String, List<Map<String, dynamic>>> records;
  final Map<String, int> versions; // 'kind/id' -> version when taken
  PushSet(this.records, this.versions);
  bool get isEmpty => records.values.every((l) => l.isEmpty);
  int get count => records.values.fold(0, (a, l) => a + l.length);
}

/// Everything an employee records in the app. It is kept on this phone first; with the laptop
/// server connected, changes are queued in the outbox and synced, so the office sees them too.
class EmpData extends ChangeNotifier {
  SharedPreferences? _p;
  List<Attendance> attendance = [];
  List<LeaveReq> leaves = [];
  List<TourBill> tours = [];
  List<Lead> leads = [];
  List<QuoteRec> quotes = [];
  String photo = ''; // profile picture (file path, or a data: URL on the web)
  int quoteSeq = 0;

  /// Personal details the employee edits on this phone (date of birth, home address, ...).
  /// The company's own record (name, designation, employee ID) is never kept here.
  Map<String, String> personal = {};

  // ----- sync bookkeeping (only used with the laptop server) -----
  /// Whose records these are (10-digit mobile). Records of another person are never shown.
  String owner = '';
  /// Server time of the last successful sync.
  int cursor = 0;
  /// The profile picture that was last uploaded.
  String photoSynced = '';
  /// Changes waiting to be sent: kind -> id -> 'u' (new / changed) or 'd' (deleted).
  final Map<String, Map<String, String>> outbox = {for (final k in kSyncKinds) k: <String, String>{}};
  final Map<String, int> _ver = {};
  /// Papers that were removed on this phone and still have to be removed on the server: 'leadId/docId'.
  final List<String> docDeletes = [];
  /// Revision of the document checklists last taken from the server (-1: never).
  int docRev = -1;
  Map<String, List<DocItem>> _docLists = {};
  /// Switched on by the app when a laptop server is connected.
  bool track = false;
  /// Called after every local change so a sync can be scheduled.
  VoidCallback? onLocalChange;

  int get pendingCount => outbox.values.fold(0, (a, m) => a + m.length);

  List<T> _list<T>(String k, T Function(Map<String, dynamic>) f) {
    final s = _p?.getString(k);
    if (s == null) return [];
    try {
      final v = jsonDecode(s);
      if (v is List) return v.whereType<Map>().map((e) => f(e.cast<String, dynamic>())).toList();
    } catch (_) {}
    return [];
  }

  void load(SharedPreferences p) {
    _p = p;
    attendance = _list('emp_att', Attendance.fromJson);
    leaves = _list('emp_leaves', LeaveReq.fromJson);
    tours = _list('emp_tours', TourBill.fromJson);
    leads = _list('emp_leads', Lead.fromJson);
    quotes = _list('emp_quotes', QuoteRec.fromJson);
    photo = p.getString('emp_photo') ?? '';
    quoteSeq = p.getInt('emp_quote_seq') ?? 0;
    personal = {};
    try {
      final raw = p.getString('emp_personal');
      if (raw != null) {
        final v = jsonDecode(raw);
        if (v is Map) v.forEach((k, e) => personal['$k'] = '$e');
      }
    } catch (_) {}
    owner = p.getString('emp_owner') ?? '';
    cursor = p.getInt('emp_cursor') ?? 0;
    photoSynced = p.getString('emp_photo_synced') ?? '';
    docDeletes.clear();
    try {
      final raw = p.getString('emp_doc_deletes');
      if (raw != null) {
        final v = jsonDecode(raw);
        if (v is List) docDeletes.addAll(v.whereType<String>());
      }
    } catch (_) {}
    _docLists = {};
    docRev = -1;
    try {
      final raw = p.getString('emp_doc_lists');
      if (raw != null) {
        final v = jsonDecode(raw);
        if (v is Map) {
          docRev = (v['rev'] as num?)?.toInt() ?? -1;
          final lists = v['lists'];
          if (lists is Map) {
            lists.forEach((k, items) {
              if (k is String && items is List) _docLists[k] = items.whereType<Map>().map((e) => DocItem.fromJson(e.cast<String, dynamic>())).where((i) => i.key.isNotEmpty && i.label.isNotEmpty).toList();
            });
          }
        }
      }
    } catch (_) {}
    for (final k in kSyncKinds) {
      outbox[k]!.clear();
    }
    try {
      final raw = p.getString('emp_outbox');
      if (raw != null) {
        final v = jsonDecode(raw);
        if (v is Map) {
          for (final k in kSyncKinds) {
            final m = v[k];
            if (m is Map) {
              m.forEach((id, op) {
                if (id is String && (op == 'u' || op == 'd')) outbox[k]![id] = op as String;
              });
            }
          }
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  void _put(String k, Object v) => _p?.setString(k, jsonEncode(v));
  void _putOutbox() => _put('emp_outbox', outbox);

  void _changed(String kind, String id, {bool deleted = false}) {
    if (!track) return;
    outbox[kind]![id] = deleted ? 'd' : 'u';
    _ver['$kind/$id'] = (_ver['$kind/$id'] ?? 0) + 1;
    _putOutbox();
    onLocalChange?.call();
  }

  // ---------- attendance ----------
  Attendance? get open {
    for (final a in attendance) {
      if (a.outMs == null) return a;
    }
    return null;
  }

  List<Attendance> sessionsOn(String day) => attendance.where((a) => a.day == day).toList();

  Duration workedOn(String day) => sessionsOn(day).fold(Duration.zero, (t, a) => t + a.worked);

  void addAttendance(Attendance a) {
    attendance.insert(0, a);
    if (attendance.length > 400) attendance = attendance.sublist(0, 400);
    _put('emp_att', attendance.map((e) => e.toJson()).toList());
    _changed('attendance', a.id);
    notifyListeners();
  }

  /// Closes the open session. Returns false when nobody is checked in.
  bool checkOut({double? lat, double? lng}) {
    final a = open;
    if (a == null) return false;
    a.outMs = DateTime.now().millisecondsSinceEpoch;
    a.outLat = lat;
    a.outLng = lng;
    _put('emp_att', attendance.map((e) => e.toJson()).toList());
    _changed('attendance', a.id);
    notifyListeners();
    return true;
  }

  // ---------- leaves ----------
  void addLeave(LeaveReq l) {
    leaves.insert(0, l);
    _put('emp_leaves', leaves.map((e) => e.toJson()).toList());
    _changed('leaves', l.id);
    notifyListeners();
  }

  void cancelLeave(String id) {
    for (final l in leaves) {
      if (l.id == id && l.status == 'Pending') {
        l.status = 'Cancelled';
        _changed('leaves', l.id);
      }
    }
    _put('emp_leaves', leaves.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  // ---------- tour bills ----------
  void addTour(TourBill t) {
    tours.insert(0, t);
    _put('emp_tours', tours.map((e) => e.toJson()).toList());
    _changed('tours', t.id);
    notifyListeners();
  }

  /// Only a bill that is still Submitted can be removed once a manager is involved.
  bool canRemoveTour(TourBill t) => !track || t.status == 'Submitted';

  void removeTour(String id) {
    final i = tours.indexWhere((e) => e.id == id);
    if (i < 0 || !canRemoveTour(tours[i])) return;
    tours.removeAt(i);
    _put('emp_tours', tours.map((e) => e.toJson()).toList());
    _changed('tours', id, deleted: true);
    notifyListeners();
  }

  // ---------- leads ----------
  void saveLeads() {
    _put('emp_leads', leads.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  void upsertLead(Lead l) {
    final i = leads.indexWhere((e) => e.id == l.id);
    l.updatedMs = DateTime.now().millisecondsSinceEpoch;
    if (i >= 0) {
      leads[i] = l;
    } else {
      leads.insert(0, l);
    }
    _changed('leads', l.id);
    saveLeads();
  }

  void removeLead(String id) {
    leads.removeWhere((e) => e.id == id);
    _changed('leads', id, deleted: true);
    saveLeads();
  }

  // ---------- lead documents ----------
  /// The checklist for a customer in [state]: the office's list when the server has sent one, else the built-in list.
  List<DocItem> docItemsFor(String state) => _docLists[state] ?? _docLists['*'] ?? builtInDocs(state);

  bool get hasDocLists => _docLists.isNotEmpty;

  /// Keeps the checklists the server sent. Lists that are the same as the built-in ones are not stored.
  void setDocLists(int rev, Map<String, List<DocItem>> lists) {
    String sig(List<DocItem> l) => jsonEncode(l.map((e) => e.toJson()).toList());
    final keep = <String, List<DocItem>>{};
    lists.forEach((state, items) {
      if (sig(items) != sig(builtInDocs(state == '*' ? '' : state))) keep[state] = items;
    });
    _docLists = keep;
    docRev = rev;
    _put('emp_doc_lists', {'rev': rev, 'lists': keep.map((k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()))});
    notifyListeners();
  }

  Lead? leadById(String id) {
    for (final l in leads) {
      if (l.id == id) return l;
    }
    return null;
  }

  void _persistLeads() {
    _put('emp_leads', leads.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  /// Puts a file into a lead. It is sent to the server by the next sync.
  void addLeadDoc(String leadId, LeadDoc d) {
    final l = leadById(leadId);
    if (l == null) return;
    l.docs.removeWhere((x) => x.id == d.id);
    l.docs.add(d);
    _persistLeads();
    if (track) onLocalChange?.call();
  }

  /// Takes a file out of a lead. A file the server already has is removed there by the next sync.
  void removeLeadDoc(String leadId, String docId) {
    final l = leadById(leadId);
    if (l == null) return;
    final i = l.docs.indexWhere((x) => x.id == docId);
    if (i < 0) return;
    final d = l.docs.removeAt(i);
    if (d.sent && track) {
      docDeletes.add('$leadId/$docId');
      _put('emp_doc_deletes', docDeletes);
    }
    _persistLeads();
    if (track) onLocalChange?.call();
  }

  /// Saves that a file reached the server.
  void markDocSent(String leadId, String docId) {
    final l = leadById(leadId);
    if (l == null) return;
    for (final d in l.docs) {
      if (d.id == docId) d.sent = true;
    }
    _persistLeads();
  }

  void markDocDeleteDone(String entry) {
    docDeletes.remove(entry);
    _put('emp_doc_deletes', docDeletes);
  }

  /// The server's list of a lead's files, with the copies kept on this phone: files still waiting to be sent stay,
  /// files taken out here are not shown again before the server has removed them.
  List<LeadDoc> _mergeDocs(String leadId, List<LeadDoc> local, List<LeadDoc> server) {
    final out = <LeadDoc>[];
    for (final sv in server) {
      if (docDeletes.contains('$leadId/${sv.id}')) continue;
      final mine = local.where((x) => x.id == sv.id).toList();
      if (mine.isNotEmpty) sv.ref = mine.first.ref;
      sv.sent = true;
      out.add(sv);
    }
    for (final d in local) {
      if (!d.sent && !out.any((x) => x.id == d.id)) out.add(d);
    }
    out.sort((a, b) => a.ms.compareTo(b.ms));
    return out;
  }

  // ---------- quotations ----------
  /// A number made on this phone, used only when the server cannot be reached. [tag] keeps it
  /// different from the numbers other phones make while offline.
  String nextQuoteNumber({String tag = ''}) {
    quoteSeq += 1;
    _p?.setInt('emp_quote_seq', quoteSeq);
    final d = DateTime.now();
    final ym = '${d.year}${d.month.toString().padLeft(2, '0')}';
    final seq = quoteSeq.toString().padLeft(3, '0');
    return tag.isEmpty ? 'GS-$ym-$seq' : 'GS-$ym-$tag-$seq';
  }

  void addQuote(QuoteRec q) {
    quotes.removeWhere((e) => e.id == q.id);
    quotes.insert(0, q);
    if (quotes.length > 200) quotes = quotes.sublist(0, 200);
    _put('emp_quotes', quotes.map((e) => e.toJson()).toList());
    _changed('quotes', q.id);
    notifyListeners();
  }

  void removeQuote(String id) {
    quotes.removeWhere((e) => e.id == id);
    _put('emp_quotes', quotes.map((e) => e.toJson()).toList());
    _changed('quotes', id, deleted: true);
    notifyListeners();
  }

  // ---------- personal details ----------
  /// Saves the personal details (blank values are dropped).
  void setPersonal(Map<String, String> v) {
    personal = {for (final e in v.entries) if (e.value.trim().isNotEmpty) e.key: e.value.trim()};
    _p?.setString('emp_personal', jsonEncode(personal));
    notifyListeners();
  }

  // ---------- tour proofs ----------
  /// Saves that proof picture number [count] - 1 of a bill reached the server.
  void markTourProofSent(String id, int count) {
    for (final t in tours) {
      if (t.id == id && count > t.proofsSent) t.proofsSent = count;
    }
    _put('emp_tours', tours.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  // ---------- profile photo ----------
  void setPhoto(String v) {
    photo = v;
    _p?.setString('emp_photo', v);
    if (track) onLocalChange?.call();
    notifyListeners();
  }

  void markPhotoSynced(String v) {
    photoSynced = v;
    _p?.setString('emp_photo_synced', v);
  }

  /// Saves that an attendance picture reached the server.
  void markAttendancePhotoSent(String id) {
    for (final a in attendance) {
      if (a.id == id) a.hasPhoto = true;
    }
    _put('emp_att', attendance.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  // ---------- sync with the laptop server ----------
  /// Makes these records belong to [mobile]. Records left from another person are removed;
  /// records made before the server was connected (owner not known yet) are kept and sent.
  void adoptOwner(String mobile) {
    if (owner == mobile) return;
    if (owner.isNotEmpty) {
      wipe();
    }
    owner = mobile;
    _p?.setString('emp_owner', mobile);
    cursor = 0;
    _p?.setInt('emp_cursor', 0);
    // anything already on this phone is sent to the server
    if (track) {
      for (final a in attendance) {
        outbox['attendance']![a.id] = 'u';
      }
      for (final l in leaves) {
        outbox['leaves']![l.id] = 'u';
      }
      for (final t in tours) {
        outbox['tours']![t.id] = 'u';
      }
      for (final l in leads) {
        outbox['leads']![l.id] = 'u';
      }
      for (final q in quotes) {
        outbox['quotes']![q.id] = 'u';
      }
      _putOutbox();
    }
    notifyListeners();
  }

  /// Takes the waiting changes (the outbox stays until the server has answered).
  PushSet takePush() {
    final recs = {for (final k in kSyncKinds) k: <Map<String, dynamic>>[]};
    final vers = <String, int>{};
    for (final k in kSyncKinds) {
      for (final e in outbox[k]!.entries.toList()) {
        Map<String, dynamic>? j;
        if (e.value == 'd') {
          j = {'id': e.key, '_deleted': true};
        } else {
          j = _pushJson(k, e.key);
          if (j == null) {
            outbox[k]!.remove(e.key); // it is gone from this phone
            continue;
          }
        }
        recs[k]!.add(j);
        vers['$k/${e.key}'] = _ver['$k/${e.key}'] ?? 0;
      }
    }
    return PushSet(recs, vers);
  }

  Map<String, dynamic>? _pushJson(String kind, String id) {
    switch (kind) {
      case 'attendance':
        for (final a in attendance) {
          if (a.id == id) return a.pushJson();
        }
        return null;
      case 'leaves':
        for (final l in leaves) {
          if (l.id == id) return l.pushJson();
        }
        return null;
      case 'tours':
        for (final t in tours) {
          if (t.id == id) return t.pushJson();
        }
        return null;
      case 'leads':
        for (final l in leads) {
          if (l.id == id) return l.pushJson();
        }
        return null;
      case 'quotes':
        for (final q in quotes) {
          if (q.id == id) return q.toJson();
        }
        return null;
    }
    return null;
  }

  /// Applies the server's answer: forgets what was delivered, then takes the server's version of
  /// every record that changed (except records edited on this phone since). Returns how many of
  /// the pushed records the server refused (the caller then pulls everything again).
  int applyServer(Map<String, dynamic> resp, PushSet pushed) {
    pushed.versions.forEach((key, v) {
      final cut = key.indexOf('/');
      if (cut < 0) return;
      final kind = key.substring(0, cut);
      final id = key.substring(cut + 1);
      if (_ver[key] == v) outbox[kind]?.remove(id);
    });
    _putOutbox();

    final pull = resp['pull'];
    if (pull is Map) {
      for (final kind in kSyncKinds) {
        final items = pull[kind];
        if (items is! List) continue;
        for (final raw in items) {
          if (raw is! Map) continue;
          final m = raw.cast<String, dynamic>();
          final id = (m['id'] as String?) ?? '';
          if (id.isEmpty || outbox[kind]!.containsKey(id)) continue;
          _mergeOne(kind, id, m);
        }
      }
      _sortAll();
      _persistAll();
    }
    final c = resp['cursor'];
    if (c is num) {
      cursor = c.toInt();
      _p?.setInt('emp_cursor', cursor);
    }
    notifyListeners();
    final rejected = resp['rejected'];
    return rejected is List ? rejected.length : 0;
  }

  void _mergeOne(String kind, String id, Map<String, dynamic> m) {
    final gone = m['_deleted'] == true;
    switch (kind) {
      case 'attendance': {
        final i = attendance.indexWhere((e) => e.id == id);
        if (gone) {
          if (i >= 0) attendance.removeAt(i);
          return;
        }
        final fresh = Attendance.fromJson(m);
        if (i >= 0) {
          fresh.photo = attendance[i].photo;
          attendance[i] = fresh;
        } else {
          attendance.add(fresh);
        }
      }
      case 'leaves': {
        final i = leaves.indexWhere((e) => e.id == id);
        if (gone) {
          if (i >= 0) leaves.removeAt(i);
          return;
        }
        final fresh = LeaveReq.fromJson(m);
        if (i >= 0) {
          leaves[i] = fresh;
        } else {
          leaves.add(fresh);
        }
      }
      case 'tours': {
        final i = tours.indexWhere((e) => e.id == id);
        if (gone) {
          if (i >= 0) tours.removeAt(i);
          return;
        }
        final fresh = TourBill.fromJson(m);
        if (i >= 0) {
          fresh.proofs = tours[i].proofs;
          fresh.proofsSent = tours[i].proofsSent;
          tours[i] = fresh;
        } else {
          tours.add(fresh);
        }
      }
      case 'leads': {
        final i = leads.indexWhere((e) => e.id == id);
        if (gone) {
          if (i >= 0) leads.removeAt(i);
          return;
        }
        final fresh = Lead.fromJson(m);
        if (i >= 0) {
          // the newest edit wins; the papers always come from the server (plus what is still waiting to be sent)
          fresh.docs = _mergeDocs(id, leads[i].docs, fresh.docs);
          if (fresh.updatedMs >= leads[i].updatedMs) {
            leads[i] = fresh;
          } else {
            leads[i].docs = fresh.docs;
          }
        } else {
          fresh.docs = _mergeDocs(id, const [], fresh.docs);
          leads.add(fresh);
        }
      }
      case 'quotes': {
        final i = quotes.indexWhere((e) => e.id == id);
        if (gone) {
          if (i >= 0) quotes.removeAt(i);
          return;
        }
        final fresh = QuoteRec.fromJson(m);
        if (i >= 0) {
          quotes[i] = fresh;
        } else {
          quotes.add(fresh);
        }
      }
    }
  }

  void _sortAll() {
    attendance.sort((a, b) => b.inMs.compareTo(a.inMs));
    leaves.sort((a, b) => b.createdMs.compareTo(a.createdMs));
    tours.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.id.compareTo(a.id);
    });
    leads.sort((a, b) => b.updatedMs.compareTo(a.updatedMs));
    quotes.sort((a, b) => b.createdMs.compareTo(a.createdMs));
  }

  void _persistAll() {
    _put('emp_att', attendance.map((e) => e.toJson()).toList());
    _put('emp_leaves', leaves.map((e) => e.toJson()).toList());
    _put('emp_tours', tours.map((e) => e.toJson()).toList());
    _put('emp_leads', leads.map((e) => e.toJson()).toList());
    _put('emp_quotes', quotes.map((e) => e.toJson()).toList());
  }

  /// Forgets the sync position so the next sync pulls everything again.
  void resetCursor() {
    cursor = 0;
    _p?.setInt('emp_cursor', 0);
  }

  /// Removes every record and the sync bookkeeping (not the sign-in).
  void wipe() {
    attendance = [];
    leaves = [];
    tours = [];
    leads = [];
    quotes = [];
    photo = '';
    quoteSeq = 0;
    personal = {};
    cursor = 0;
    owner = '';
    photoSynced = '';
    docDeletes.clear();
    for (final k in kSyncKinds) {
      outbox[k]!.clear();
    }
    _ver.clear();
    final p = _p;
    if (p != null) {
      for (final k in ['emp_att', 'emp_leaves', 'emp_tours', 'emp_leads', 'emp_quotes', 'emp_photo', 'emp_quote_seq', 'emp_owner', 'emp_cursor', 'emp_photo_synced', 'emp_outbox', 'emp_personal', 'emp_doc_deletes']) {
        p.remove(k);
      }
    }
  }

  Future<void> clearAll() async {
    wipe();
    notifyListeners();
  }
}
