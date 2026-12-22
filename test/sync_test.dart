import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/accounts.dart';
import 'package:solar_plant/core/emp_data.dart';
import 'package:solar_plant/core/phone_auth.dart';
import 'package:solar_plant/core/server_client.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/core/sync_service.dart';

/// A tiny stand-in for the laptop server.
class FakeServer {
  final List<String> calls = [];
  final List<Map<String, dynamic>> syncBodies = [];
  final Map<String, String> photos = {};
  bool offline = false;
  int unauthorizedOnce = 0;
  int sessionStatus = 200;
  Map<String, dynamic> session = {};
  Map<String, dynamic> Function(Map<String, dynamic> body) syncHandler = (b) => {'ok': true, 'accepted': 0, 'rejected': [], 'pull': {}, 'cursor': 1};
  Map<String, dynamic>? syncError;

  http.Client get client => MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        if (offline) throw http.ClientException('no network');
        if (unauthorizedOnce > 0) {
          unauthorizedOnce--;
          return _json({'ok': false, 'error': 'bad_token', 'message': 'Please sign in again.'}, 401);
        }
        final path = req.url.path;
        if (req.method == 'GET' && path == '/api/session') return _json(session, sessionStatus);
        if (req.method == 'POST' && path == '/api/sync') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          syncBodies.add(body);
          final err = syncError;
          if (err != null) return _json(err, (err['status'] as int?) ?? 403);
          return _json(syncHandler(body));
        }
        if (req.method == 'POST' && path == '/api/quote-number') return _json({'ok': true, 'number': 'GS-202612-007'});
        if (req.method == 'PUT' && path.startsWith('/api/photo/')) {
          photos[path.substring('/api/photo/'.length)] = (jsonDecode(req.body) as Map)['dataBase64'] as String;
          return _json({'ok': true});
        }
        return _json({'ok': false, 'error': 'not_found', 'message': 'No such page.'}, 404);
      });

  static http.Response _json(Map<String, dynamic> j, [int status = 200]) => http.Response(jsonEncode(j), status, headers: {'content-type': 'application/json'});

  ServerClient server({List<bool>? forces}) => ServerClient(
        baseUrl: () => 'http://laptop:4000',
        token: ({bool force = false}) async {
          forces?.add(force);
          return 'tok';
        },
        client: client,
      );
}

class FakeAuth implements PhoneAuth {
  bool signedInFlag = false;
  bool signOutCalled = false;
  String? sentTo;
  @override
  Future<void> sendCode(String e164, {required void Function() onCodeSent, required void Function() onAutoSignedIn, required void Function(String message) onFailed}) async {
    sentTo = e164;
    onCodeSent();
  }

  @override
  Future<void> confirmCode(String code) async {
    if (code != '012027') throw const PhoneAuthException('That code is not correct. Please try again.');
    signedInFlag = true;
  }

  @override
  bool get signedIn => signedInFlag;
  @override
  Future<String?> idToken({bool forceRefresh = false}) async => signedInFlag ? 'tok' : null;
  @override
  Future<void> signOut() async {
    signedInFlag = false;
    signOutCalled = true;
  }
}

Future<EmpData> newEmp() async {
  SharedPreferences.setMockInitialValues({});
  final e = EmpData();
  e.load(await SharedPreferences.getInstance());
  e.track = true;
  return e;
}

Attendance att(String id, {String photo = ''}) => Attendance(id: id, day: '2026-12-08', inMs: 1000, inOffice: true, distanceM: 5, lat: 17.4, lng: 78.4, photo: photo);
LeaveReq leave(String id, {String status = 'Pending'}) => LeaveReq(id: id, type: 'Casual leave', from: '2026-12-10', to: '2026-12-11', reason: 'Trip', status: status, createdMs: 5);
TourBill bill(String id, {String status = 'Submitted'}) => TourBill(id: id, date: '2026-12-09', site: 'Site A', category: 'Travel / fuel', km: 20, amount: 300, status: status);

Map<String, dynamic> managerJson({String role = 'employee'}) => {
      'role': role,
      'mobile': '9533334645',
      'name': 'Veera Prasad',
      'designation': 'Solar Manager',
      'employeeId': 'EMP-SOL-0104',
      'isManager': true,
    };

void main() {
  group('EmpData outbox', () {
    test('local changes are queued and sent without the picture path', () async {
      final e = await newEmp();
      e.addAttendance(att('a1', photo: '/data/a1.jpg'));
      e.addLeave(leave('l1'));
      expect(e.pendingCount, 2);
      final push = e.takePush();
      expect(push.count, 2);
      expect(push.records['attendance']!.single.containsKey('photo'), isFalse);
      expect(push.records['attendance']!.single['id'], 'a1');
      expect(push.records['leaves']!.single['status'], 'Pending');
    });

    test('nothing is queued when no server is connected', () async {
      final e = await newEmp();
      e.track = false;
      e.addLeave(leave('l1'));
      expect(e.pendingCount, 0);
    });

    test("the server's answer replaces the phone's office guess and keeps the local picture", () async {
      final e = await newEmp();
      e.addAttendance(att('a1', photo: '/data/a1.jpg'));
      final push = e.takePush();
      final refused = e.applyServer({
        'cursor': 9000,
        'rejected': [],
        'pull': {
          'attendance': [
            {'id': 'a1', 'day': '2026-12-08', 'inMs': 1000, 'inOffice': false, 'distanceM': 1500, 'lat': 17.4, 'lng': 78.4, 'hasPhoto': false, '_ms': 9000},
          ],
        },
      }, push);
      expect(refused, 0);
      final a = e.attendance.single;
      expect(a.inOffice, isFalse);
      expect(a.distanceM, 1500);
      expect(a.photo, '/data/a1.jpg');
      expect(e.pendingCount, 0);
      expect(e.cursor, 9000);
    });

    test('a change made while the sync was running stays queued and is not overwritten', () async {
      final e = await newEmp();
      e.addLeave(leave('l1'));
      final push = e.takePush();
      e.cancelLeave('l1'); // edited after the push was taken
      e.applyServer({
        'cursor': 1,
        'pull': {
          'leaves': [
            {'id': 'l1', 'type': 'Casual leave', 'from': '2026-12-10', 'to': '2026-12-11', 'reason': 'Trip', 'status': 'Pending', 'createdMs': 5},
          ],
        },
      }, push);
      expect(e.outbox['leaves']!.containsKey('l1'), isTrue);
      expect(e.leaves.single.status, 'Cancelled');
    });

    test('a manager decision and a record from another phone arrive by pull; a tombstone removes', () async {
      final e = await newEmp();
      e.addLeave(leave('l1'));
      e.addTour(bill('t1'));
      e.applyServer({'cursor': 1, 'pull': {}}, e.takePush());
      e.applyServer({
        'cursor': 2,
        'pull': {
          'leaves': [
            {'id': 'l1', 'type': 'Casual leave', 'from': '2026-12-10', 'to': '2026-12-11', 'reason': 'Trip', 'status': 'Approved', 'createdMs': 5, 'decidedBy': 'Veera Prasad', 'decisionNote': 'ok'},
          ],
          'tours': [
            {'id': 't1', '_deleted': true},
          ],
          'leads': [
            {'id': 'ld9', 'name': 'Ravi', 'mobile': '9000000000', 'createdMs': 10, 'updatedMs': 20},
          ],
        },
      }, PushSet({}, {}));
      expect(e.leaves.single.status, 'Approved');
      expect(e.leaves.single.decidedBy, 'Veera Prasad');
      expect(e.tours, isEmpty);
      expect(e.leads.single.name, 'Ravi');
    });

    test('the newest lead edit wins', () async {
      final e = await newEmp();
      e.track = false;
      e.upsertLead(Lead(id: 'ld1', name: 'Mine', mobile: '9000000000', createdMs: 1));
      final nowMs = e.leads.single.updatedMs;
      Map<String, dynamic> lead(String name, int updated) => {'id': 'ld1', 'name': name, 'mobile': '9000000000', 'createdMs': 1, 'updatedMs': updated};
      e.applyServer({'cursor': 1, 'pull': {'leads': [lead('Older', nowMs - 5000)]}}, PushSet({}, {}));
      expect(e.leads.single.name, 'Mine');
      e.applyServer({'cursor': 2, 'pull': {'leads': [lead('Newer', nowMs + 5000)]}}, PushSet({}, {}));
      expect(e.leads.single.name, 'Newer');
    });

    test('records made before the server was connected are adopted; another person\'s records are removed', () async {
      final e = await newEmp();
      e.track = false;
      e.addLeave(leave('l1'));
      e.track = true;
      e.adoptOwner('9533334645');
      expect(e.owner, '9533334645');
      expect(e.outbox['leaves']!['l1'], 'u');
      e.adoptOwner('9111111111');
      expect(e.owner, '9111111111');
      expect(e.leaves, isEmpty);
      expect(e.pendingCount, 0);
    });

    test('a bill that a manager has approved can no longer be removed', () async {
      final e = await newEmp();
      final t = bill('t1', status: 'Approved');
      e.addTour(t);
      e.removeTour('t1');
      expect(e.tours, hasLength(1));
      final s = bill('t2');
      e.addTour(s);
      e.removeTour('t2');
      expect(e.tours.map((x) => x.id), ['t1']);
      expect(e.outbox['tours']!['t2'], 'd');
    });

    test('a local quotation number carries a phone tag so offline numbers do not clash', () async {
      final e = await newEmp();
      expect(e.nextQuoteNumber(tag: '9645'), matches(RegExp(r'^GS-\d{6}-9645-001$')));
      expect(e.nextQuoteNumber(), matches(RegExp(r'^GS-\d{6}-002$')));
    });
  });

  group('SyncService', () {
    test('sends the queue, takes the answer and reports the office position', () async {
      final e = await newEmp();
      e.addLeave(leave('l1'));
      final fake = FakeServer();
      fake.syncHandler = (body) {
        final pushed = (body['push'] as Map)['leaves'] as List;
        return {
          'ok': true,
          'accepted': 1,
          'rejected': [],
          'pull': {
            'leaves': [
              {...(pushed.first as Map).cast<String, dynamic>(), 'status': 'Pending', '_ms': 5000},
            ],
          },
          'cursor': 5000,
          'office': {'label': 'Head Office', 'lat': 17.5, 'lng': 78.5, 'radiusM': 75},
        };
      };
      OfficeInfo? got;
      final svc = SyncService(emp: e, server: fake.server(), readPhoto: (_) async => null, onOffice: (o) => got = o);
      expect(await svc.run(), isTrue);
      expect(e.pendingCount, 0);
      expect(e.cursor, 5000);
      expect(got?.radiusM, 75);
      expect(got?.label, 'Head Office');
      expect(svc.lastOk, isNotNull);
      expect(fake.syncBodies.single['since'], 0);
    });

    test('the next sync asks only for what changed after the last one', () async {
      final e = await newEmp();
      final fake = FakeServer();
      fake.syncHandler = (b) => {'ok': true, 'rejected': [], 'pull': {}, 'cursor': 10000};
      final svc = SyncService(emp: e, server: fake.server(), readPhoto: (_) async => null);
      await svc.run();
      await svc.run();
      expect(fake.syncBodies[1]['since'], 8000); // cursor minus a 2 second overlap
    });

    test('a refused change makes the phone take the server copy of everything', () async {
      final e = await newEmp();
      e.addLeave(leave('l1')); // the owner cancels...
      e.cancelLeave('l1');
      final fake = FakeServer();
      var n = 0;
      fake.syncHandler = (body) {
        n++;
        if (n == 1) {
          return {'ok': true, 'accepted': 0, 'rejected': [{'kind': 'leaves', 'id': 'l1', 'reason': 'already decided'}], 'pull': {}, 'cursor': 100};
        }
        return {
          'ok': true,
          'rejected': [],
          'pull': {
            'leaves': [
              {'id': 'l1', 'type': 'Casual leave', 'from': '2026-12-10', 'to': '2026-12-11', 'reason': 'Trip', 'status': 'Approved', 'createdMs': 5, 'decidedBy': 'Veera Prasad'},
            ],
          },
          'cursor': 200,
        };
      };
      final svc = SyncService(emp: e, server: fake.server(), readPhoto: (_) async => null);
      expect(await svc.run(), isTrue);
      expect(fake.syncBodies, hasLength(2));
      expect(fake.syncBodies[1]['since'], 0);
      expect((fake.syncBodies[1]['push'] as Map).values.every((l) => (l as List).isEmpty), isTrue);
      expect(e.leaves.single.status, 'Approved');
    });

    test('without a network the changes stay queued and the message says why', () async {
      final e = await newEmp();
      e.addLeave(leave('l1'));
      final fake = FakeServer()..offline = true;
      final svc = SyncService(emp: e, server: fake.server(), readPhoto: (_) async => null);
      expect(await svc.run(), isFalse);
      expect(svc.error, contains('not answering right now'));
      expect(svc.error, isNot(contains('Exception')));
      expect(e.pendingCount, 1);
    });

    test('a number the office switched off is signed out', () async {
      final e = await newEmp();
      final fake = FakeServer()..syncError = {'ok': false, 'status': 403, 'error': 'deactivated', 'message': 'This account has been switched off.'};
      String? msg;
      final svc = SyncService(emp: e, server: fake.server(), readPhoto: (_) async => null, onNotAllowed: (m) => msg = m);
      expect(await svc.run(), isFalse);
      expect(msg, 'This account has been switched off.');
    });

    test('an expired token is renewed once and the call is repeated', () async {
      final e = await newEmp();
      final fake = FakeServer()..unauthorizedOnce = 1;
      final forces = <bool>[];
      final svc = SyncService(emp: e, server: fake.server(forces: forces), readPhoto: (_) async => null);
      expect(await svc.run(), isTrue);
      expect(forces, [false, true]);
    });

    test('check-in pictures and the profile picture are sent after their records', () async {
      final e = await newEmp();
      e.addAttendance(att('a1', photo: '/p/a1.jpg'));
      e.setPhoto('/p/me.jpg');
      final fake = FakeServer();
      fake.syncHandler = (body) => {
            'ok': true,
            'rejected': [],
            'pull': {
              'attendance': [
                {'id': 'a1', 'day': '2026-12-08', 'inMs': 1000, 'inOffice': true, 'distanceM': 5, 'lat': 17.4, 'lng': 78.4, 'hasPhoto': false},
              ],
            },
            'cursor': 50,
          };
      final svc = SyncService(emp: e, server: fake.server(), readPhoto: (_) async => Uint8List.fromList([1, 2, 3]));
      expect(await svc.run(), isTrue);
      expect(fake.photos['att-a1'], 'AQID');
      expect(fake.photos['profile'], 'AQID');
      expect(e.attendance.single.hasPhoto, isTrue);
      expect(e.photoSynced, '/p/me.jpg');
      // nothing is sent twice
      fake.photos.clear();
      fake.syncHandler = (b) => {'ok': true, 'rejected': [], 'pull': {}, 'cursor': 60};
      await svc.run();
      expect(fake.photos, isEmpty);
    });
  });

  group('ServerClient', () {
    test('server addresses are tidied', () {
      expect(normalizeServerUrl('192.168.1.5:4000/'), 'http://192.168.1.5:4000');
      expect(normalizeServerUrl(' https://solar.example.com// '), 'https://solar.example.com');
      expect(normalizeServerUrl(''), '');
    });

    test('an empty address gives a clear message', () async {
      final c = ServerClient(baseUrl: () => '', token: ({bool force = false}) async => 'tok');
      await expectLater(c.session(), throwsA(isA<ServerException>().having((e) => e.code, 'code', 'no_server')));
    });
  });

  group('Account and office', () {
    test('a person is read from the server record', () {
      final a = Account.fromServer(managerJson());
      expect(a.role, UserRole.employee);
      expect(a.isManager, isTrue);
      expect(a.mobile, '9533334645');
      expect(a.designation, 'Solar Manager');
      final c = Account.fromServer({'role': 'customer', 'mobile': '+91 90528 40543', 'isManager': true});
      expect(c.role, UserRole.customer);
      expect(c.isManager, isFalse, reason: 'only employees can be managers');
      expect(c.mobile, '9052840543');
    });

    test('the built-in office is used until the server sends one', () {
      expect(kDefaultOffice.radiusM, 50);
      final o = OfficeInfo.fromJson({'label': '', 'lat': 17.5, 'lng': 78.5});
      expect(o.label, 'Office');
      expect(o.radiusM, 50);
      expect(o.lat, 17.5);
    });
  });

  group('AppState live sign-in', () {
    AppState build(FakeAuth auth, FakeServer fake) {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      s.attachLive(auth, httpClient: fake.client);
      s.serverUrl = 'http://laptop:4000';
      return s;
    }

    test('the SMS code is checked by Firebase, then the server decides who the number is', () async {
      final auth = FakeAuth();
      final fake = FakeServer()
        ..session = {
          'ok': true,
          'user': managerJson(),
          'office': {'label': 'Head Office', 'lat': 17.5, 'lng': 78.5, 'radiusM': 60},
          'hierarchy': [
            {'designation': 'Director', 'name': 'A. Rao'},
            {'designation': 'Solar Manager', 'name': ''},
          ],
        };
      final s = build(auth, fake);
      addTearDown(s.dispose);
      var sent = false;
      await s.liveSendCode('9533334645', onSent: () => sent = true, onAuto: () {}, onFailed: (_) {});
      expect(sent, isTrue);
      expect(auth.sentTo, '+919533334645');
      expect(await s.liveConfirm('111111', UserRole.employee), 'That code is not correct. Please try again.');
      expect(s.role, isNull);
      expect(await s.liveConfirm('012027', UserRole.employee), isNull);
      expect(s.role, UserRole.employee);
      expect(s.account!.isManager, isTrue);
      expect(s.office.label, 'Head Office');
      expect(s.office.radiusM, 60);
      expect(s.hierarchy.first.name, 'A. Rao');
      expect(s.emp.owner, '9533334645');
    });

    test('a number registered under the other role is refused and signed out', () async {
      final auth = FakeAuth();
      final fake = FakeServer()..session = {'ok': true, 'user': managerJson(role: 'customer')};
      final s = build(auth, fake);
      addTearDown(s.dispose);
      final err = await s.liveConfirm('012027', UserRole.employee);
      expect(err, contains('registered as a Customer'));
      expect(s.role, isNull);
      expect(auth.signOutCalled, isTrue);
    });

    test('a number that is not in the company list is refused with the server message', () async {
      final auth = FakeAuth();
      final fake = FakeServer()
        ..sessionStatus = 403
        ..session = {'ok': false, 'error': 'not_registered', 'message': 'This mobile number is not registered. Ask the office to add it.'};
      final s = build(auth, fake);
      addTearDown(s.dispose);
      expect(await s.liveConfirm('012027', UserRole.employee), 'This mobile number is not registered. Ask the office to add it.');
      expect(auth.signOutCalled, isTrue);
      expect(s.role, isNull);
    });

    test('with no network the person is told, and is not left half signed in', () async {
      final auth = FakeAuth();
      final fake = FakeServer()..offline = true;
      final s = build(auth, fake);
      addTearDown(s.dispose);
      expect(await s.liveConfirm('012027', UserRole.employee), contains('not answering right now'));
      expect(auth.signedIn, isFalse);
    });

    test('being switched off signs the person out with a message', () async {
      final auth = FakeAuth();
      final fake = FakeServer()..session = {'ok': true, 'user': managerJson()};
      final s = build(auth, fake);
      addTearDown(s.dispose);
      await s.liveConfirm('012027', UserRole.employee);
      await s.forceLogout('This account has been switched off.');
      expect(s.role, isNull);
      expect(s.loginNotice, 'This account has been switched off.');
      expect(auth.signOutCalled, isTrue);
    });

    test('quotation numbers come from the server, or carry a phone tag when it is unreachable', () async {
      final auth = FakeAuth();
      final fake = FakeServer()..session = {'ok': true, 'user': managerJson()};
      final s = build(auth, fake);
      addTearDown(s.dispose);
      await s.liveConfirm('012027', UserRole.employee);
      expect(await s.issueQuoteNumber(), 'GS-202612-007');
      fake.offline = true;
      expect(await s.issueQuoteNumber(), matches(RegExp(r'^GS-\d{6}-4645-\d{3}$')));
    });
  });
}
