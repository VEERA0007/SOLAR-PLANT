import 'dart:async';
import 'package:flutter/foundation.dart';
import 'accounts.dart';
import 'emp_data.dart';
import 'lead_docs.dart';
import 'server_client.dart';

/// Keeps the employee's records on the phone and on the laptop server the same.
///
/// Records are saved on the phone first (so the app works without a network) and queued in
/// [EmpData.outbox]. [run] sends the queue and takes back what the server changed: the server's
/// office check, manager decisions, and records made on the person's other phones.
class SyncService extends ChangeNotifier {
  final EmpData emp;
  final ServerClient server;
  final Future<Uint8List?> Function(String ref) readPhoto;
  /// Called with the office position every time the server sends it.
  final void Function(OfficeInfo office)? onOffice;
  /// Called when the server says this phone may no longer use the app (number removed or switched off).
  final void Function(String message)? onNotAllowed;
  /// Called with the revision of the managers' shared inverter plants (only managers get one).
  final void Function(int rev)? onPlantsRev;

  SyncService({required this.emp, required this.server, required this.readPhoto, this.onOffice, this.onNotAllowed, this.onPlantsRev});

  bool running = false;
  String error = '';
  DateTime? lastOk;
  bool _again = false;
  final Map<String, int> _photoTries = {};

  bool get hasError => error.isNotEmpty;

  /// Sends and fetches. Returns true when everything went through.
  Future<bool> run() async {
    if (running) {
      _again = true;
      return false;
    }
    running = true;
    error = '';
    notifyListeners();
    var ok = false;
    try {
      var push = emp.takePush();
      var since = emp.cursor > 2000 ? emp.cursor - 2000 : 0;
      var resp = await server.sync(since: since, push: push.records);
      var refused = emp.applyServer(resp, push);
      _office(resp);
      if (refused > 0) {
        // something was refused (for example a leave a manager had already decided):
        // take the server's copy of everything so this phone shows the truth
        resp = await server.sync(since: 0, push: {for (final k in kSyncKinds) k: <Map<String, dynamic>>[]});
        emp.applyServer(resp, PushSet({}, {}));
        _office(resp);
      }
      await _sendPhotos();
      await _sendDocs();
      await _docLists(resp['docRev']);
      final pr = resp['plantsRev'];
      if (pr is num) onPlantsRev?.call(pr.toInt());
      lastOk = DateTime.now();
      ok = true;
    } on ServerException catch (e) {
      error = e.message;
      if (e.notAllowed) onNotAllowed?.call(e.message);
    } catch (e) {
      error = 'Sync failed: $e';
    } finally {
      running = false;
      notifyListeners();
    }
    if (_again) {
      _again = false;
      unawaited(run());
    }
    return ok;
  }

  /// Lead documents: files picked on this phone go to the server once their lead is there, and files taken
  /// out here are removed there.
  Future<void> _sendDocs() async {
    for (final entry in emp.docDeletes.toList()) {
      final cut = entry.indexOf('/');
      if (cut < 0) {
        emp.markDocDeleteDone(entry);
        continue;
      }
      try {
        await server.deleteLeadDoc(leadId: entry.substring(0, cut), docId: entry.substring(cut + 1));
        emp.markDocDeleteDone(entry);
      } on ServerException catch (e) {
        if (e.offline) rethrow;
        _photoTries['del-$entry'] = (_photoTries['del-$entry'] ?? 0) + 1;
        if ((_photoTries['del-$entry'] ?? 0) >= 3) emp.markDocDeleteDone(entry);
      }
    }
    for (final l in emp.leads.toList()) {
      if (emp.outbox['leads']!.containsKey(l.id)) continue; // the lead itself is not on the server yet
      for (final d in l.docs.toList()) {
        if (d.sent) continue;
        final key = 'doc-${l.id}-${d.id}';
        if ((_photoTries[key] ?? 0) >= 3) continue;
        final bytes = await readPhoto(d.ref);
        if (bytes == null) {
          _photoTries[key] = 3;
          continue;
        }
        try {
          await server.putLeadDoc(leadId: l.id, docId: d.id, key: d.key, fileName: d.name, bytes: bytes);
          emp.markDocSent(l.id, d.id);
        } on ServerException catch (e) {
          if (e.offline) rethrow;
          _photoTries[key] = (_photoTries[key] ?? 0) + 1;
        }
      }
    }
  }

  /// Takes the document checklists again when the office has changed them.
  Future<void> _docLists(Object? rev) async {
    if (rev is! num) return;
    if (rev.toInt() == emp.docRev) return;
    try {
      final j = await server.docLists();
      final lists = j['lists'];
      if (lists is! Map) return;
      final out = <String, List<DocItem>>{};
      lists.forEach((k, v) {
        if (k is String && v is List) out[k] = v.whereType<Map>().map((e) => DocItem.fromJson(e.cast<String, dynamic>())).where((i) => i.key.isNotEmpty && i.label.isNotEmpty).toList();
      });
      if (out.isNotEmpty) emp.setDocLists(((j['rev'] as num?) ?? rev).toInt(), out);
    } on ServerException catch (e) {
      if (e.offline) rethrow;
    }
  }

  void _office(Map<String, dynamic> resp) {
    final o = resp['office'];
    if (o is Map) onOffice?.call(OfficeInfo.fromJson(o.cast<String, dynamic>()));
  }

  /// Check-in pictures and the profile picture travel after the records they belong to.
  Future<void> _sendPhotos() async {
    for (final a in emp.attendance.toList()) {
      if (a.photo.isEmpty || a.hasPhoto) continue;
      if (emp.outbox['attendance']!.containsKey(a.id)) continue; // the record itself is not on the server yet
      final key = 'att-${a.id}';
      if ((_photoTries[key] ?? 0) >= 3) continue;
      final bytes = await readPhoto(a.photo);
      if (bytes == null) {
        _photoTries[key] = 3;
        continue;
      }
      try {
        await server.putPhoto(key, bytes);
        emp.markAttendancePhotoSent(a.id);
      } on ServerException catch (e) {
        if (e.offline) rethrow;
        _photoTries[key] = (_photoTries[key] ?? 0) + 1;
      }
    }
    // tour bill proofs, one picture at a time, in order
    for (final t in emp.tours.toList()) {
      if (t.proofs.isEmpty || t.proofsSent >= t.proofs.length) continue;
      if (emp.outbox['tours']!.containsKey(t.id)) continue; // the bill itself is not on the server yet
      for (var i = t.proofsSent; i < t.proofs.length; i++) {
        final key = 'tour-${t.id}-$i';
        if ((_photoTries[key] ?? 0) >= 3) break;
        final bytes = await readPhoto(t.proofs[i]);
        if (bytes == null) {
          _photoTries[key] = 3;
          break;
        }
        try {
          await server.putPhoto(key, bytes);
          emp.markTourProofSent(t.id, i + 1);
        } on ServerException catch (e) {
          if (e.offline) rethrow;
          _photoTries[key] = (_photoTries[key] ?? 0) + 1;
          break;
        }
      }
    }
    final p = emp.photo;
    if (p.isNotEmpty && p != emp.photoSynced && (_photoTries['profile'] ?? 0) < 3) {
      final bytes = await readPhoto(p);
      if (bytes != null) {
        try {
          await server.putPhoto('profile', bytes);
          emp.markPhotoSynced(p);
        } on ServerException catch (e) {
          if (e.offline) rethrow;
          _photoTries['profile'] = (_photoTries['profile'] ?? 0) + 1;
        }
      }
    }
  }
}
