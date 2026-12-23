import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/emp_data.dart';
import 'package:solar_plant/core/lead_docs.dart';
import 'package:solar_plant/core/server_client.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/core/sync_service.dart';
import 'package:solar_plant/core/photo_io.dart';
import 'package:solar_plant/ui/emp_leads.dart';
import 'package:solar_plant/ui/lead_documents_page.dart';
import 'package:solar_plant/ui/theme.dart';

Future<EmpData> _emp() async {
  SharedPreferences.setMockInitialValues({});
  final e = EmpData();
  e.load(await SharedPreferences.getInstance());
  e.track = true;
  return e;
}

Lead _lead({String state = 'Telangana'}) => Lead(id: 'ld1', name: 'Ravi Kumar', mobile: '9000000000', address: 'Kukatpally', state: state, createdMs: 1);

LeadDoc _doc(String id, String key, {bool sent = false, String ref = 'data:application/pdf;base64,AAAA', int ms = 5}) =>
    LeadDoc(id: id, key: key, name: '$id.pdf', mime: 'application/pdf', size: 3, ms: ms, sent: sent, ref: ref);

http.Response _json(Map<String, dynamic> j, [int status = 200]) => http.Response(jsonEncode(j), status, headers: {'content-type': 'application/json'});

void main() {
  group('checklist', () {
    test('the built-in list follows the state and keeps the steps of a job in order', () {
      final tg = builtInDocs('Telangana');
      expect(tg.firstWhere((i) => i.key == 'discom_app').label, contains('TGSPDCL'));
      expect(builtInDocs('Andhra Pradesh').firstWhere((i) => i.key == 'discom_app').label, contains('APSPDCL'));
      expect(builtInDocs('Goa').firstWhere((i) => i.key == 'discom_app').label, startsWith('DISCOM'));
      expect(tg.map((i) => i.key).toSet(), hasLength(tg.length));
      final order = tg.map((i) => kDocPhases.indexOf(i.phase)).toList();
      expect(order.every((x) => x >= 0), isTrue);
      expect([...order]..sort(), order);
      expect(tg.firstWhere((i) => i.key == 'quotation').phase, 'Quotation and order');
      expect(tg.firstWhere((i) => i.key == 'site_photos').multi, isTrue);
    });

    test('progress counts only the needed lines that have a file', () {
      final items = builtInDocs('Telangana');
      final need = items.where((i) => i.required).length;
      expect(docProgress(items, []).total, need);
      final p = docProgress(items, [_doc('a', 'aadhaar'), _doc('b', 'aadhaar'), _doc('c', 'photo'), _doc('d', 'pan')]);
      expect(p.done, 2, reason: 'two files for one line count once; an optional line does not count');
      expect(p.complete, isFalse);
    });

    test('kinds of file are told from the name', () {
      expect(mimeFromName('Scan.PDF'), 'application/pdf');
      expect(mimeFromName('a.jpeg'), 'image/jpeg');
      expect(mimeFromName('bill.docx'), contains('wordprocessingml'));
      expect(mimeFromName('virus.exe'), '');
    });
  });

  group('lead and its documents', () {
    test('the papers are kept on the phone but not sent with the lead', () {
      final l = _lead()..docs = [_doc('d1', 'pan', ref: '/data/pan.pdf')];
      final back = Lead.fromJson(jsonDecode(jsonEncode(l.toJson())) as Map<String, dynamic>);
      expect(back.state, 'Telangana');
      expect(back.docs.single.ref, '/data/pan.pdf');
      expect(back.docs.single.sent, isFalse);
      expect(l.pushJson().containsKey('docs'), isFalse);
      expect(l.pushJson()['state'], 'Telangana');
      // what the server lists has no "sent" flag: it is on the server
      final fromServer = Lead.fromJson({'id': 'x', 'docs': [{'id': 'd9', 'key': 'pan', 'name': 'p.pdf', 'size': 4, 'ms': 7}]});
      expect(fromServer.docs.single.sent, isTrue);
    });

    test('adding a file asks for a sync but does not touch the lead record; removing a sent file queues the removal', () async {
      final e = await _emp();
      e.upsertLead(_lead());
      e.outbox['leads']!.clear();
      var asked = 0;
      e.onLocalChange = () => asked++;
      e.addLeadDoc('ld1', _doc('d1', 'aadhaar'));
      expect(asked, 1);
      expect(e.outbox['leads']!, isEmpty);
      expect(e.leads.single.docs, hasLength(1));
      // a file that never reached the server just disappears
      e.removeLeadDoc('ld1', 'd1');
      expect(e.docDeletes, isEmpty);
      e.addLeadDoc('ld1', _doc('d2', 'pan', sent: true));
      e.removeLeadDoc('ld1', 'd2');
      expect(e.docDeletes, ['ld1/d2']);
    });

    test("the server's list replaces the phone's, keeping files still waiting and the phone's copies", () async {
      final e = await _emp();
      e.track = false;
      e.upsertLead(_lead());
      e.track = true;
      e.addLeadDoc('ld1', _doc('mine', 'pan', sent: false));
      e.addLeadDoc('ld1', _doc('both', 'aadhaar', sent: true, ref: '/data/aadhaar.pdf'));
      e.addLeadDoc('ld1', _doc('gone', 'bank', sent: true));
      e.removeLeadDoc('ld1', 'gone'); // removed here, the server still lists it
      e.applyServer({
        'cursor': 5,
        'pull': {
          'leads': [
            {
              'id': 'ld1', 'name': 'Ravi Kumar', 'mobile': '9000000000', 'state': 'Telangana', 'createdMs': 1, 'updatedMs': 99999999999999,
              'docs': [
                {'id': 'both', 'key': 'aadhaar', 'name': 'both.pdf', 'size': 3, 'ms': 5},
                {'id': 'gone', 'key': 'bank', 'name': 'gone.pdf', 'size': 3, 'ms': 5},
                {'id': 'other-phone', 'key': 'photo', 'name': 'x.jpg', 'size': 3, 'ms': 6},
              ],
            },
          ],
        },
      }, PushSet({}, {}));
      final docs = e.leads.single.docs;
      expect(docs.map((d) => d.id).toSet(), {'mine', 'both', 'other-phone'});
      expect(docs.firstWhere((d) => d.id == 'both').ref, '/data/aadhaar.pdf');
      expect(docs.firstWhere((d) => d.id == 'other-phone').sent, isTrue);
      expect(docs.firstWhere((d) => d.id == 'mine').sent, isFalse);
    });

    test('the office checklists are kept, and only when they differ from the built-in ones', () async {
      final e = await _emp();
      expect(e.docItemsFor('Goa').length, builtInDocs('Goa').length);
      e.setDocLists(4, {
        '*': builtInDocs(''),
        'Telangana': builtInDocs('Telangana'),
        'Goa': const [DocItem('goa_form', 'Goa form', 'Approvals')],
      });
      expect(e.docRev, 4);
      expect(e.docItemsFor('Goa').single.label, 'Goa form');
      expect(e.docItemsFor('Telangana').length, builtInDocs('Telangana').length);
      // survives a restart
      final p = await SharedPreferences.getInstance();
      final again = EmpData()..load(p);
      expect(again.docRev, 4);
      expect(again.docItemsFor('Goa').single.key, 'goa_form');
    });
  });

  group('sync of documents', () {
    test('a file goes to the server once its lead is there, then removals follow, and new checklists are taken', () async {
      final e = await _emp();
      e.upsertLead(_lead());
      e.addLeadDoc('ld1', _doc('d1', 'aadhaar'));
      final calls = <String>[];
      Map<String, dynamic>? put;
      final client = MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        final path = req.url.path;
        if (req.method == 'POST' && path == '/api/sync') return _json({'ok': true, 'accepted': 1, 'rejected': [], 'pull': {}, 'cursor': 10, 'docRev': 3});
        if (req.method == 'PUT' && path.startsWith('/api/lead-doc/')) {
          put = jsonDecode(req.body) as Map<String, dynamic>;
          return _json({'ok': true});
        }
        if (req.method == 'DELETE' && path.startsWith('/api/lead-doc/')) return _json({'ok': true, 'removed': true});
        if (req.method == 'GET' && path == '/api/doc-lists') {
          return _json({'ok': true, 'rev': 3, 'lists': {'*': [{'key': 'only', 'label': 'Only paper', 'phase': 'Approvals', 'required': true, 'multi': false}]}});
        }
        return _json({'ok': false, 'error': 'not_found', 'message': 'No such page.'}, 404);
      });
      final srv = ServerClient(baseUrl: () => 'http://laptop:8000', token: ({bool force = false}) async => 'tok', client: client);
      final svc = SyncService(emp: e, server: srv, readPhoto: readPhotoBytes);

      expect(await svc.run(), isTrue, reason: svc.error);
      expect(calls, ['POST /api/sync', 'PUT /api/lead-doc/ld1/d1', 'GET /api/doc-lists']);
      expect(put!['key'], 'aadhaar');
      expect(put!['fileName'], 'd1.pdf');
      expect(base64Decode(put!['dataBase64'] as String), Uint8List.fromList([0, 0, 0]));
      expect(e.leads.single.docs.single.sent, isTrue);
      expect(e.docRev, 3);
      expect(e.docItemsFor('Goa').single.label, 'Only paper');

      calls.clear();
      e.removeLeadDoc('ld1', 'd1');
      expect(await svc.run(), isTrue, reason: svc.error);
      expect(calls, ['POST /api/sync', 'DELETE /api/lead-doc/ld1/d1']);
      expect(e.docDeletes, isEmpty);
    });

    test('while the lead itself is still waiting to be sent, its files wait too', () async {
      final e = await _emp();
      e.upsertLead(_lead());
      e.addLeadDoc('ld1', _doc('d1', 'aadhaar'));
      final calls = <String>[];
      final client = MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        // the lead is edited again while the sync is running, so it stays queued
        e.upsertLead(e.leads.single);
        return _json({'ok': true, 'accepted': 1, 'rejected': [], 'pull': {}, 'cursor': 10});
      });
      final srv = ServerClient(baseUrl: () => 'http://laptop:8000', token: ({bool force = false}) async => 'tok', client: client);
      final svc = SyncService(emp: e, server: srv, readPhoto: readPhotoBytes);
      await svc.run();
      expect(e.outbox['leads']!.containsKey('ld1'), isTrue);
      expect(calls.where((c) => c.startsWith('PUT')), isEmpty);
      expect(e.leads.single.docs.single.sent, isFalse);
    });
  });

  group('Documents screen', () {
    Future<AppState> state(WidgetTester t) async {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await t.runAsync(() => s.load());
      s.emp.upsertLead(_lead());
      t.view.physicalSize = const Size(800, 7000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      return s;
    }

    Widget app(Widget home) => MaterialApp(theme: buildTheme(false), home: home);

    testWidgets('shows the list for the state, uploads a file into the lead and counts it', (t) async {
      final s = await state(t);
      final kept = <String>[];
      await t.pumpWidget(app(LeadDocumentsPage(
        state: s,
        leadId: 'ld1',
        pick: (context, item) async => PickedDoc('${item.key}.pdf', Uint8List.fromList(const [37, 80, 68, 70, 45, 49])),
        keep: (leadId, docId, name, bytes) async {
          kept.add('$leadId/$name');
          return 'data:application/pdf;base64,${base64Encode(bytes)}';
        },
      )));
      await t.pump();
      final need = builtInDocs('Telangana').where((i) => i.required).length;
      expect(find.text('Ravi Kumar'), findsOneWidget);
      expect(find.text('0 of $need needed documents are in'), findsOneWidget);
      expect(find.textContaining('TGSPDCL / TGNPDCL application'), findsOneWidget);
      expect(find.text('Quotation and order'), findsOneWidget);

      await t.tap(find.widgetWithText(TextButton, 'Upload').first);
      await t.pump();
      await t.pump();
      expect(kept, ['ld1/aadhaar.pdf']);
      expect(s.emp.leads.single.docs.single.key, 'aadhaar');
      expect(find.text('1 of $need needed documents are in'), findsOneWidget);
      expect(find.textContaining('aadhaar.pdf'), findsOneWidget);
    });

    Future<AppState> refusing(WidgetTester t, String name, int size) async {
      final s = await state(t);
      await t.pumpWidget(app(LeadDocumentsPage(
        state: s,
        leadId: 'ld1',
        pick: (context, item) async => PickedDoc(name, Uint8List(size)),
        keep: (leadId, docId, n, bytes) async => 'x',
      )));
      await t.pump();
      await t.tap(find.widgetWithText(TextButton, 'Upload').first);
      await t.pump();
      await t.pump();
      return s;
    }

    testWidgets('a file that is too big is refused', (t) async {
      final s = await refusing(t, 'big.pdf', kMaxDocBytes + 1);
      expect(s.emp.leads.single.docs, isEmpty);
      expect(find.textContaining('too big'), findsOneWidget);
    });

    testWidgets('a file of a wrong kind is refused', (t) async {
      final s = await refusing(t, 'virus.exe', 10);
      expect(s.emp.leads.single.docs, isEmpty);
      expect(find.textContaining('Use a PDF'), findsOneWidget);
    });

    testWidgets('changing the state changes the list', (t) async {
      final s = await state(t);
      await t.pumpWidget(app(LeadDocumentsPage(state: s, leadId: 'ld1')));
      await t.pump();
      await t.tap(find.byType(DropdownButtonFormField<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('Andhra Pradesh').last);
      await t.pumpAndSettle();
      expect(s.emp.leads.single.state, 'Andhra Pradesh');
      expect(find.textContaining('APSPDCL / APEPDCL / APCPDCL application'), findsOneWidget);
    });

    testWidgets('the lead list has a Documents button with the count and the state', (t) async {
      final s = await state(t);
      s.emp.addLeadDoc('ld1', _doc('d1', 'aadhaar'));
      await t.pumpWidget(app(LeadsPage(state: s)));
      await t.pump();
      final need = builtInDocs('Telangana').where((i) => i.required).length;
      expect(find.text('1/$need'), findsOneWidget);
      expect(find.textContaining('Telangana'), findsWidgets);
      await t.tap(find.text('Documents'));
      await t.pumpAndSettle();
      expect(find.text('Customer state (decides the list of documents)'), findsOneWidget);
    });
  });
}
