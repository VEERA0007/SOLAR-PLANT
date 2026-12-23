import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/admin_client.dart';
import 'package:solar_plant/core/server_client.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/ui/animated_solar_icons.dart';
import 'package:solar_plant/ui/login_page.dart';
import 'package:solar_plant/ui/permissions.dart';
import 'package:solar_plant/ui/sun_scene.dart';
import 'package:solar_plant/ui/theme.dart';

/// The hidden Admin Portal: five taps on the logo, the PIN popup, and the portal screens,
/// checked against a stand-in laptop server.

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

http.Response _json(Map<String, dynamic> j, [int status = 200]) => http.Response(jsonEncode(j), status, headers: {'content-type': 'application/json'});

/// What the laptop server answers on /api/admin/..., with a small in-memory directory.
class _AdminFake {
  final users = <String, Map<String, dynamic>>{
    '9000000001': {'role': 'customer', 'mobile': '9000000001', 'name': 'Anita Rao', 'active': true, 'notes': 'keep me'},
    '9533334645': {'role': 'employee', 'mobile': '9533334645', 'name': 'Veera Prasad', 'designation': 'Solar Manager', 'isManager': true, 'active': true},
    '9000000003': {'role': 'customer', 'mobile': '9000000003', 'name': 'Ravi Kumar', 'active': false},
  };
  Map<String, dynamic> office = {'label': 'Gensolar office', 'lat': 17.4126, 'lng': 78.4398, 'radiusM': 50};
  final calls = <String>[];
  final bodies = <Map<String, dynamic>>[];
  bool loggedOut = false;
  bool expireSession = false;

  late final http.Client client = MockClient((req) async {
    final p = req.url.path;
    calls.add('${req.method} $p');
    if (p == '/api/admin/login') {
      final b = jsonDecode(req.body) as Map;
      if (b['email'] == 'boss@gensolar.in' && b['password'] == 'secret-pin') {
        return _json({'ok': true, 'token': 'tok', 'expiresAtIso': '2030-01-01T00:00:00Z'});
      }
      return _json({'ok': false, 'error': 'wrong_login', 'message': 'Wrong admin e-mail or password.'}, 401);
    }
    if (expireSession || req.headers['Authorization'] != 'Bearer tok') {
      return _json({'ok': false, 'error': 'admin_sign_in_required', 'message': 'Sign in to the admin console first.'}, 401);
    }
    if (req.body.isNotEmpty) bodies.add((jsonDecode(req.body) as Map).cast<String, dynamic>());
    if (p == '/api/admin/logout') {
      loggedOut = true;
      return _json({'ok': true});
    }
    if (p == '/api/admin/overview') {
      return _json({
        'ok': true,
        'users': users.values.toList(),
        'office': office,
        'hierarchy': [],
        'pendingLeaves': [
          {'id': 'l1'},
          {'id': 'l2'},
        ],
        'pendingTours': [
          {'id': 't1'},
        ],
        'storage': {'freeGb': 120.5, 'totalGb': 500},
        'snapshots': [],
        'serverVersion': '1.2.3',
        'time': '2030-01-01T00:00:00Z',
      });
    }
    if (p == '/api/admin/users' && req.method == 'PUT') {
      final b = (jsonDecode(req.body) as Map).cast<String, dynamic>();
      users[b['mobile'] as String] = b;
      return _json({'ok': true, 'user': b});
    }
    final del = RegExp(r'^/api/admin/users/(\d{10})$').firstMatch(p);
    if (del != null && req.method == 'DELETE') {
      users.remove(del.group(1));
      return _json({'ok': true});
    }
    if (p == '/api/admin/office' && req.method == 'PUT') {
      office = (jsonDecode(req.body) as Map).cast<String, dynamic>();
      return _json({'ok': true, 'office': office});
    }
    return _json({'ok': false, 'error': 'not_found', 'message': 'No such page.'}, 404);
  });
}

Future<AppState> _state(WidgetTester t, {String url = 'http://laptop:4000'}) async {
  SharedPreferences.setMockInitialValues(url.isEmpty ? {} : {'server_url': url});
  final s = AppState();
  await t.runAsync(() => s.load());
  return s;
}

Widget _app(Widget home) => MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(false), home: home);

/// Lets the stand-in server answer: each request needs a few turns of the event loop.
Future<void> _loaded(WidgetTester t, [int turns = 8]) async {
  for (var i = 0; i < turns; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(412, 915);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> _openPortal(WidgetTester t, AppState s, _AdminFake fake) async {
  _phone(t);
  await t.pumpWidget(_app(LoginPage(state: s, adminHttp: fake.client)));
  await t.pump();
  for (var i = 0; i < 5; i++) {
    await t.tap(find.byKey(const Key('login-logo')));
  }
  await t.pump(const Duration(milliseconds: 400));
  await t.enterText(find.byKey(const Key('admin-email')), 'boss@gensolar.in');
  await t.enterText(find.byKey(const Key('admin-password')), 'secret-pin');
  await t.tap(find.text('Sign In'));
  await _loaded(t);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    skipPermissionPrompt = true;
    SunScene.animate = false;
    AnimatedSolarIcon.animate = false;
    PackageInfo.setMockInitialValues(
        appName: 'Solar Planner', packageName: 'com.gensolar.solar_plant', version: '0.0.7', buildNumber: '1', buildSignature: '');
    await _loadFonts();
    await SunScenePainter.preload();
  });

  group('AdminClient', () {
    test('signs in with the admin e-mail and password and then sends the token', () async {
      final fake = _AdminFake();
      final c = AdminClient(baseUrl: () => 'laptop:4000', client: fake.client);
      expect(c.signedIn, isFalse);
      await c.login('boss@gensolar.in', 'secret-pin');
      expect(c.signedIn, isTrue);
      final o = await c.overview();
      expect(o.people.length, 3);
      expect(o.customers, 2);
      expect(o.employees, 1);
      expect(o.blocked, 1);
      expect(o.pendingLeaves, 2);
      expect(o.pendingTours, 1);
      expect(o.serverVersion, '1.2.3');
      expect(o.people.firstWhere((p) => p.mobile == '9533334645').isManager, isTrue);
    });

    test('a wrong password is refused and nothing is kept', () async {
      final c = AdminClient(baseUrl: () => 'http://laptop:4000', client: _AdminFake().client);
      await expectLater(
        c.login('boss@gensolar.in', 'nope'),
        throwsA(isA<ServerException>().having((e) => e.code, 'code', 'wrong_login').having((e) => e.status, 'status', 401)),
      );
      expect(c.signedIn, isFalse);
    });

    test('without a server address it says so instead of guessing', () async {
      final c = AdminClient(baseUrl: () => '', client: _AdminFake().client);
      await expectLater(c.login('a@b.in', 'x'), throwsA(isA<ServerException>().having((e) => e.code, 'code', 'no_server')));
    });

    test('saves, deletes and moves the office', () async {
      final fake = _AdminFake();
      final c = AdminClient(baseUrl: () => 'http://laptop:4000', client: fake.client);
      await c.login('boss@gensolar.in', 'secret-pin');
      await c.saveUser({'role': 'customer', 'mobile': '9111111111', 'name': 'New One'});
      expect(fake.users.containsKey('9111111111'), isTrue);
      await c.deleteUser('9111111111');
      expect(fake.users.containsKey('9111111111'), isFalse);
      await c.saveOffice(label: 'HQ', lat: 17.5, lng: 78.5, radiusM: 80);
      expect(fake.office['label'], 'HQ');
      expect(fake.office['radiusM'], 80);
      await c.logout();
      expect(fake.loggedOut, isTrue);
      expect(c.signedIn, isFalse);
    });

    test('a lapsed admin session signs the client out', () async {
      final fake = _AdminFake();
      final c = AdminClient(baseUrl: () => 'http://laptop:4000', client: fake.client);
      await c.login('boss@gensolar.in', 'secret-pin');
      fake.expireSession = true;
      await expectLater(c.overview(), throwsA(isA<ServerException>().having((e) => e.status, 'status', 401)));
      expect(c.signedIn, isFalse);
    });
  });

  testWidgets('login page: SOLAR PLANT branding and no visible admin button', (t) async {
    final s = await _state(t);
    _phone(t);
    await t.pumpWidget(_app(LoginPage(state: s, adminHttp: _AdminFake().client)));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('SOLAR PLANT'), findsOneWidget);
    expect(find.text('Solar Planner Pro'), findsNothing);
    expect(find.textContaining('Admin Portal'), findsNothing);
    expect(find.byKey(const Key('login-logo')), findsOneWidget);
  });

  testWidgets('four taps do nothing, the fifth opens the Admin Portal sign-in popup', (t) async {
    final s = await _state(t);
    _phone(t);
    await t.pumpWidget(_app(LoginPage(state: s, adminHttp: _AdminFake().client)));
    await t.pump();
    for (var i = 0; i < 4; i++) {
      await t.tap(find.byKey(const Key('login-logo')));
    }
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Admin Portal Sign In'), findsNothing);
    await t.tap(find.byKey(const Key('login-logo')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Admin Portal Sign In'), findsOneWidget);
    expect(find.text('Admin e-mail'), findsOneWidget);
    expect(find.text('Admin password'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('Cancel'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Admin Portal Sign In'), findsNothing);
  });

  testWidgets('taps that are too far apart do not add up', (t) async {
    final s = await _state(t);
    _phone(t);
    await t.pumpWidget(_app(LoginPage(state: s, adminHttp: _AdminFake().client)));
    await t.pump();
    for (var i = 0; i < 3; i++) {
      await t.tap(find.byKey(const Key('login-logo')));
    }
    // the clock is real time inside the test, so wait it out for real
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3200)));
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byKey(const Key('login-logo')));
    }
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Admin Portal Sign In'), findsNothing);
  });

  testWidgets('a wrong password shows an error, the right e-mail and password open the portal', (t) async {
    final s = await _state(t);
    final fake = _AdminFake();
    _phone(t);
    await t.pumpWidget(_app(LoginPage(state: s, adminHttp: fake.client)));
    await t.pump();
    for (var i = 0; i < 5; i++) {
      await t.tap(find.byKey(const Key('login-logo')));
    }
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Sign In'));
    await _loaded(t, 4);
    expect(find.text('Enter the admin e-mail.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('admin-email')), 'boss@gensolar.in');
    await t.enterText(find.byKey(const Key('admin-password')), 'nope');
    await t.tap(find.text('Sign In'));
    await _loaded(t, 4);
    expect(find.text('Wrong admin e-mail or password.'), findsOneWidget);
    expect(find.text('Admin Portal Sign In'), findsOneWidget);

    await t.enterText(find.byKey(const Key('admin-password')), 'secret-pin');
    await t.tap(find.text('Sign In'));
    await _loaded(t);
    expect(find.text('Admin Portal Sign In'), findsNothing);
    expect(find.text('Admin Portal'), findsOneWidget);
    expect(find.text('Laptop storage'), findsOneWidget);
    expect(find.text('120.5 GB free of 500 GB'), findsOneWidget);
    expect(find.text('v1.2.3'), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.tap(find.text('Sign out'));
    await _loaded(t, 4);
    expect(fake.loggedOut, isTrue);
    expect(find.text('SOLAR PLANT'), findsOneWidget);
  });

  testWidgets('without a server address the popup asks for it instead of failing', (t) async {
    final s = await _state(t, url: '');
    final fake = _AdminFake();
    _phone(t);
    await t.pumpWidget(_app(LoginPage(state: s, adminHttp: fake.client)));
    await t.pump();
    for (var i = 0; i < 5; i++) {
      await t.tap(find.byKey(const Key('login-logo')));
    }
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('admin-server')), findsOneWidget);
    // the e-mail and password alone are not enough: the popup says what is missing and sends nothing
    await t.enterText(find.byKey(const Key('admin-email')), 'boss@gensolar.in');
    await t.enterText(find.byKey(const Key('admin-password')), 'secret-pin');
    await t.tap(find.text('Sign In'));
    await _loaded(t, 4);
    expect(find.textContaining('laptop server address first'), findsOneWidget);
    expect(fake.calls, isEmpty);

    // with the address typed in, the same e-mail and password open the portal and the address is remembered
    await t.enterText(find.byKey(const Key('admin-server')), '192.168.1.20:3000');
    await t.tap(find.text('Sign In'));
    await _loaded(t);
    expect(find.text('Admin Portal'), findsOneWidget);
    expect(s.serverUrl, 'http://192.168.1.20:3000');
    expect(s.adminAddress, 'http://192.168.1.20:3000'); // kept as the admin's own address too
    expect(t.takeException(), isNull);
  });

  testWidgets('the saved address is already in the popup, only the e-mail and password are needed', (t) async {
    final s = await _state(t);
    _phone(t);
    await t.pumpWidget(_app(LoginPage(state: s, adminHttp: _AdminFake().client)));
    await t.pump();
    for (var i = 0; i < 5; i++) {
      await t.tap(find.byKey(const Key('login-logo')));
    }
    await t.pump(const Duration(milliseconds: 400));
    expect(find.widgetWithText(TextField, 'http://laptop:4000'), findsOneWidget);
  });

  testWidgets('a phone that blocks http:// gets a plain explanation', (t) async {
    final s = await _state(t);
    final blocked = MockClient((req) async => throw const SocketException('Cleartext HTTP traffic to laptop not permitted'));
    _phone(t);
    await t.pumpWidget(_app(LoginPage(state: s, adminHttp: blocked)));
    await t.pump();
    for (var i = 0; i < 5; i++) {
      await t.tap(find.byKey(const Key('login-logo')));
    }
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(find.byKey(const Key('admin-email')), 'boss@gensolar.in');
    await t.enterText(find.byKey(const Key('admin-password')), 'secret-pin');
    await t.tap(find.text('Sign In'));
    await _loaded(t, 4);
    expect(find.textContaining('does not allow http://'), findsOneWidget);
  });

  testWidgets('people: add, block, delete', (t) async {
    final s = await _state(t);
    final fake = _AdminFake();
    await _openPortal(t, s, fake);

    await t.tap(find.text('People'));
    await _loaded(t, 5);
    expect(find.text('Anita Rao'), findsOneWidget);
    expect(find.text('Veera Prasad'), findsOneWidget);
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.text('Blocked'), findsOneWidget);
    expect(t.takeException(), isNull);

    // search
    await t.enterText(find.byType(TextField).first, 'veera');
    await t.pump();
    expect(find.text('Anita Rao'), findsNothing);
    expect(find.text('Veera Prasad'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '');
    await t.pump();

    // add
    await t.tap(find.text('Add person'));
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(find.widgetWithText(TextField, 'Mobile number'), '98765 43210');
    await t.enterText(find.widgetWithText(TextField, 'Name'), 'Lakshmi Devi');
    await t.tap(find.text('Save'));
    await _loaded(t);
    final added = fake.users['9876543210']!;
    expect(added['role'], 'customer');
    expect(added['name'], 'Lakshmi Devi');
    expect(added['active'], isTrue);
    expect(find.text('Lakshmi Devi'), findsOneWidget);

    // an empty mobile number is refused before anything is sent
    final before = fake.calls.length;
    await t.tap(find.text('Add person'));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Save'));
    await t.pump();
    expect(find.text('Enter the 10-digit mobile number.'), findsOneWidget);
    expect(fake.calls.length, before);
    await t.tap(find.text('Cancel'));
    await t.pump(const Duration(milliseconds: 400));

    // block the first person (Anita): her other fields stay
    await t.tap(find.byType(PopupMenuButton<String>).first);
    await t.pump(); // the menu starts to open on this frame...
    await t.pump(const Duration(milliseconds: 400)); // ...and is fully open after this one
    await t.tap(find.text('Block sign-in'));
    await _loaded(t);
    expect(fake.users['9000000001']!['active'], isFalse);
    expect(fake.users['9000000001']!['notes'], 'keep me');

    // delete Ravi
    final ravi = find.widgetWithText(Panel, 'Ravi Kumar');
    expect(ravi, findsOneWidget);
    await t.tap(find.descendant(of: ravi, matching: find.byType(PopupMenuButton<String>)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Delete'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Delete this person?'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await _loaded(t);
    expect(fake.users.containsKey('9000000003'), isFalse);
    expect(find.text('Ravi Kumar'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('office: wrong numbers are refused, good ones are saved', (t) async {
    final s = await _state(t);
    final fake = _AdminFake();
    await _openPortal(t, s, fake);

    await t.tap(find.text('Office'));
    await _loaded(t, 5);
    expect(find.text('Check-in radius'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Latitude'), '123');
    await t.tap(find.text('Save office'));
    await t.pump();
    expect(find.textContaining('Latitude: Max 90'), findsOneWidget);
    expect(fake.office['lat'], 17.4126);

    await t.enterText(find.widgetWithText(TextField, 'Latitude'), '17.5');
    await t.enterText(find.widgetWithText(TextField, 'Longitude'), '78.5');
    await t.enterText(find.widgetWithText(TextField, 'Check-in radius'), '75');
    await t.tap(find.text('Save office'));
    await _loaded(t);
    expect(fake.office['lat'], 17.5);
    expect(fake.office['lng'], 78.5);
    expect(fake.office['radiusM'], 75);
    expect(t.takeException(), isNull);
  });

  testWidgets('a lapsed admin session sends the admin back to the sign-in page', (t) async {
    final s = await _state(t);
    final fake = _AdminFake();
    await _openPortal(t, s, fake);
    expect(find.text('Admin Portal'), findsOneWidget);
    fake.expireSession = true;
    await t.tap(find.byTooltip('Refresh'));
    await _loaded(t, 4);
    await t.pump(); // the page starts to close on this frame...
    await t.pump(const Duration(seconds: 1)); // ...and has gone after this one
    expect(find.text('Admin Portal'), findsNothing);
    expect(find.text('SOLAR PLANT'), findsOneWidget);
  });
}
