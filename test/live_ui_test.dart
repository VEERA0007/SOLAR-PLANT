import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/accounts.dart';
import 'package:solar_plant/core/emp_data.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/main.dart' show Shell;
import 'package:solar_plant/ui/emp_approvals.dart';
import 'package:solar_plant/ui/emp_attendance.dart';
import 'package:solar_plant/ui/login_page.dart';
import 'package:solar_plant/ui/permissions.dart';
import 'package:solar_plant/ui/server_card.dart';
import 'package:solar_plant/ui/sun_scene.dart';
import 'package:solar_plant/ui/theme.dart';

import 'sync_test.dart' show FakeAuth;

/// Renders the live-mode screens (Firebase sign-in, shared records, manager approvals) against a
/// stand-in laptop server, checks they lay out without errors and saves pictures for review.

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  if (!dir.existsSync()) return;
  final byFamily = <String, List<File>>{};
  for (final f in dir.listSync().whereType<File>()) {
    final n = f.uri.pathSegments.last;
    if (!n.endsWith('.ttf') && !n.endsWith('.otf')) continue;
    byFamily.putIfAbsent(n.split('-').first, () => []).add(f);
  }
  for (final e in byFamily.entries) {
    final loader = FontLoader(e.key);
    for (final f in e.value) {
      loader.addFont(Future.value(ByteData.view(Uint8List.fromList(f.readAsBytesSync()).buffer)));
    }
    await loader.load();
  }
}

final _key = GlobalKey();

Future<void> _shot(WidgetTester t, String name) async {
  final dir = Directory('screenshots')..createSync(recursive: true);
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1.5);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

http.Response _json(Map<String, dynamic> j, [int status = 200]) => http.Response(jsonEncode(j), status, headers: {'content-type': 'application/json'});

const _manager = {
  'role': 'employee',
  'mobile': '9533334645',
  'name': 'Veera Prasad',
  'designation': 'Solar Manager',
  'employeeId': 'EMP-SOL-0104',
  'isManager': true,
};

/// The stand-in server: who you are, a few team records, and an empty sync.
http.Client _server() => MockClient((req) async {
      final p = req.url.path;
      if (p == '/api/session') {
        return _json({
          'ok': true,
          'user': _manager,
          'office': {'lat': 17.4126, 'lng': 78.4398, 'radiusM': 50, 'label': 'Gensolar office'},
        });
      }
      if (p == '/api/sync') return _json({'ok': true, 'accepted': 0, 'rejected': [], 'pull': {}, 'cursor': 1});
      if (p == '/api/team/leaves') {
        return _json({
          'ok': true,
          'items': [
            {'id': 'l1', 'ownerMobile': '9000000001', 'ownerName': 'Anil Kumar', 'ownerDesignation': 'Site Engineer', 'type': 'Casual leave', 'from': '2026-12-10', 'to': '2026-12-11', 'reason': 'Family function', 'status': 'Pending', 'createdMs': 5},
            {'id': 'l2', 'ownerMobile': '9000000002', 'ownerName': 'Sita Devi', 'ownerDesignation': 'Sales Executive', 'type': 'Sick leave', 'from': '2026-12-12', 'to': '2026-12-12', 'reason': 'Fever', 'status': 'Pending', 'createdMs': 6},
          ],
        });
      }
      if (p == '/api/team/tours') {
        final waiting = req.url.queryParameters['status'] == 'Submitted';
        return _json({
          'ok': true,
          'items': waiting
              ? [
                  {'id': 't1', 'ownerMobile': '9000000001', 'ownerName': 'Anil Kumar', 'ownerDesignation': 'Site Engineer', 'date': '2026-12-09', 'site': 'Warangal site', 'category': 'Travel / fuel', 'km': 148, 'amount': 1850, 'status': 'Submitted'},
                ]
              : [
                  {'id': 't2', 'ownerMobile': '9000000002', 'ownerName': 'Sita Devi', 'ownerDesignation': 'Sales Executive', 'date': '2026-12-07', 'site': 'Customer visit', 'category': 'Food', 'km': 0, 'amount': 420, 'status': 'Approved'},
                ],
        });
      }
      if (p == '/api/team/attendance') {
        final now = DateTime.now().millisecondsSinceEpoch;
        return _json({
          'ok': true,
          'items': [
            {'id': 'a1', 'ownerMobile': '9000000001', 'ownerName': 'Anil Kumar', 'ownerDesignation': 'Site Engineer', 'day': '2026-12-09', 'inMs': now - 3 * 3600000, 'outMs': now - 3600000, 'inOffice': true, 'distanceM': 12, 'lat': 17.41262, 'lng': 78.43981, 'hasPhoto': true},
            {'id': 'a2', 'ownerMobile': '9000000002', 'ownerName': 'Sita Devi', 'ownerDesignation': 'Sales Executive', 'day': '2026-12-09', 'inMs': now - 2 * 3600000, 'inOffice': false, 'distanceM': 8420, 'lat': 17.4901, 'lng': 78.3912, 'hasPhoto': false},
          ],
        });
      }
      return _json({'ok': false, 'error': 'not_found', 'message': 'No such page.'}, 404);
    });

Future<AppState> _liveState(WidgetTester t, {FakeAuth? auth}) async {
  SharedPreferences.setMockInitialValues({'server_url': 'http://laptop:4000'});
  final s = AppState();
  s.attachLive(auth ?? (FakeAuth()..signedInFlag = true), httpClient: _server());
  await t.runAsync(() => s.load());
  return s;
}

Widget _app(AppState s, Widget home) => RepaintBoundary(
      key: _key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(false),
        home: home,
      ),
    );

/// Lets the stand-in server answer: each request needs a few turns of the event loop.
Future<void> _loaded(WidgetTester t, [int turns = 10]) async {
  for (var i = 0; i < turns; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void _phone(WidgetTester t, [Size size = const Size(412, 915)]) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    skipPermissionPrompt = true;
    SunScene.animate = false;
    PackageInfo.setMockInitialValues(
        appName: 'Solar Planner', packageName: 'com.gensolar.solar_plant', version: '0.0.7', buildNumber: '1', buildSignature: '');
    await _loadFonts();
    await SunScenePainter.preload();
  });

  testWidgets('live login: employee number -> SMS code -> signed in with the server record', (t) async {
    final auth = FakeAuth();
    final s = await _liveState(t, auth: auth);
    expect(s.live, isTrue);
    _phone(t);
    await t.pumpWidget(_app(s, LoginPage(state: s)));
    await t.pump();
    expect(t.takeException(), isNull);
    // staff and customers never see a server box: the address is built in (or set once by the admin)
    expect(find.textContaining('Server'), findsNothing);
    expect(find.textContaining('not set'), findsNothing);
    expect(find.text('Send code'), findsOneWidget);
    await _shot(t, 'live-login');

    await t.tap(find.text('Employee').first);
    await _loaded(t); // lets the chip finish its colour change before the picture
    await t.enterText(find.byType(TextField).first, '95333 34645');
    await t.tap(find.text('Send code'));
    await t.pump();
    expect(auth.sentTo, '+919533334645');
    expect(find.textContaining('Verify & sign in as Employee'), findsOneWidget);
    await _shot(t, 'live-login-code');

    await t.enterText(find.byType(TextField).last, '000000');
    await t.tap(find.textContaining('Verify'));
    await t.pump();
    await t.pump();
    expect(s.role, isNull);
    expect(find.textContaining('not correct'), findsOneWidget);

    await t.enterText(find.byType(TextField).last, '012027');
    await t.tap(find.textContaining('Verify'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(s.role, UserRole.employee);
    expect(s.account?.isManager, isTrue);
    expect(s.account?.name, 'Veera Prasad');
    expect(s.office.radiusM, 50);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('live login: a customer number is refused on the Employee tab', (t) async {
    final s = await _liveState(t, auth: FakeAuth());
    _phone(t);
    await t.pumpWidget(_app(s, LoginPage(state: s)));
    await t.pump();
    // the stand-in server says this number is an employee while Customer is selected
    await t.enterText(find.byType(TextField).first, '9533334645');
    await t.tap(find.text('Send code'));
    await t.pump();
    await t.enterText(find.byType(TextField).last, '012027');
    await t.tap(find.textContaining('Verify'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(s.role, isNull);
    expect(find.textContaining('registered as an Employee'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  for (final entry in const <String, Size>{'phone-small': Size(360, 700), 'phone': Size(412, 915), 'tablet': Size(820, 1180)}.entries) {
    testWidgets('manager home ${entry.key}: Approvals tile shows, no layout errors', (t) async {
      final s = await _liveState(t);
      s.login(Account.fromServer(Map<String, dynamic>.from(_manager)));
      s.emp.addLeave(LeaveReq(id: 'm1', type: 'Casual leave', from: '2026-12-20', to: '2026-12-21', reason: 'Trip', status: 'Pending', createdMs: 5));
      _phone(t, entry.value);
      await t.pumpWidget(_app(s, Shell(state: s)));
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), isNull);
      expect(find.text('Approvals'), findsWidgets);
      expect(find.text('Attendance'), findsWidgets);
      await _shot(t, 'live-manager-home-${entry.key}');
      await t.pumpWidget(const SizedBox());
      s.dispose();
    });
  }

  testWidgets('attendance screen in live mode: calendar, no office panel, leave balance and tour bill form', (t) async {
    final s = await _liveState(t);
    s.login(Account.fromServer(Map<String, dynamic>.from(_manager)));
    final now = DateTime.now().millisecondsSinceEpoch;
    s.emp.addAttendance(Attendance(id: 'x1', day: dayKey(DateTime.now()), inMs: now - 7200000, inOffice: true, distanceM: 9, lat: 17.41262, lng: 78.43981));
    s.emp.addLeave(LeaveReq(id: 'lv1', type: 'Casual leave', from: '2026-12-20', to: '2026-12-21', reason: 'Trip', status: 'Approved', createdMs: 5, decidedBy: 'Veera Prasad'));
    s.emp.addTour(TourBill(id: 'tb1', date: '2026-12-09', site: 'Site A', category: 'Travel / fuel', km: 20, amount: 300, status: 'Submitted'));
    _phone(t);
    await t.pumpWidget(_app(s, AttendancePage(state: s, lookup: (lat, lng) async => null)));
    await t.pump(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    // the office is set in the background: nothing on this screen shows or changes it
    expect(find.textContaining('50 m'), findsNothing);
    expect(find.textContaining('radius'), findsNothing);
    expect(find.textContaining('Set office'), findsNothing);
    expect(find.textContaining('Change office'), findsNothing);
    // today's punch is shown under the calendar
    expect(find.textContaining('Punch in'), findsOneWidget);
    await _shot(t, 'live-attendance');
    await t.tap(find.text('Leaves').last);
    await _loaded(t, 5); // stays under the 3 s the phone waits before it syncs
    await _shot(t, 'live-leaves');
    await t.tap(find.text('Tour Bills').last);
    await _loaded(t, 5);
    await _shot(t, 'live-tours');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('manager approvals: leaves, tour bills and team attendance load from the server', (t) async {
    final s = await _liveState(t);
    s.login(Account.fromServer(Map<String, dynamic>.from(_manager)));
    _phone(t);
    await t.pumpWidget(_app(s, ApprovalsPage(state: s)));
    await t.pump();
    await _loaded(t);
    expect(t.takeException(), isNull);
    expect(find.text('Anil Kumar'), findsOneWidget);
    expect(find.text('Sita Devi'), findsOneWidget);
    expect(find.text('Approve'), findsNWidgets(2));
    await _shot(t, 'live-approvals-leaves');

    await t.tap(find.text('Tour bills').last);
    await _loaded(t);
    expect(find.text('Mark reimbursed'), findsOneWidget);
    expect(find.textContaining('1850'), findsOneWidget);
    await _shot(t, 'live-approvals-tours');

    await t.tap(find.text('Team today').last);
    await _loaded(t);
    expect(find.text('Office'), findsWidgets);
    expect(find.text('Field'), findsWidgets);
    await _shot(t, 'live-approvals-team');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('settings server card shows the address and sync status', (t) async {
    final s = await _liveState(t);
    s.login(Account.fromServer(Map<String, dynamic>.from(_manager)));
    _phone(t);
    await t.pumpWidget(_app(s, Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: ServerCard(state: s)))));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.textContaining('laptop'), findsWidgets);
    await _shot(t, 'live-server-card');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });
}
