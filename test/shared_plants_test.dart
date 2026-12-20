import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/accounts.dart';
import 'package:solar_plant/core/backend_service.dart';
import 'package:solar_plant/core/fleet.dart';
import 'package:solar_plant/core/store.dart';

import 'sync_test.dart' show FakeAuth;

/// Inverter plants shared by the managers: added once, every manager's phone gets them at sign-in.

const _manager = {'role': 'employee', 'mobile': '9533334645', 'name': 'Veera Prasad', 'designation': 'Sales Manager', 'isManager': true};
const _staff = {'role': 'employee', 'mobile': '9111111111', 'name': 'Anil', 'designation': 'BDE', 'isManager': false};

/// A plant that reads from an address that does not exist, so nothing leaves the test machine.
Map<String, dynamic> _cfg(String name) => {'authMode': 'api', 'brand': 'soliscloud', 'apiKey': 'key-$name', 'customEndpoint': 'http://$name.plant.invalid/data', 'stationId': name};

class _Server {
  final List<Map<String, dynamic>> plants = [];
  final List<String> calls = [];
  int rev = 0;
  bool down = false;
  int _n = 0;

  http.Client get client => MockClient((req) async {
        if (down) throw const SocketException('no network');
        final p = req.url.path;
        calls.add('${req.method} $p');
        http.Response j(Map<String, dynamic> m, [int s = 200]) => http.Response(jsonEncode(m), s, headers: {'content-type': 'application/json'});
        if (p == '/api/sync') return j({'ok': true, 'accepted': 0, 'rejected': [], 'pull': {}, 'cursor': 1, 'plantsRev': rev});
        if (p == '/api/plants' && req.method == 'GET') return j({'ok': true, 'rev': rev, 'plants': plants});
        if (p == '/api/plants' && req.method == 'POST') {
          final b = jsonDecode(req.body) as Map<String, dynamic>;
          final cfg = b['cfg'] as Map<String, dynamic>;
          final same = plants.where((x) => (x['cfg'] as Map)['apiKey'] == cfg['apiKey'] && (x['cfg'] as Map)['stationId'] == cfg['stationId']).toList();
          rev++;
          if (same.isNotEmpty) {
            same.first.addAll({'label': b['label'], 'cfg': cfg});
            return j({'ok': true, 'rev': rev, 'plant': same.first});
          }
          final plant = {'id': 'p${++_n}', 'label': b['label'], 'cfg': cfg, 'password': b['password'], 'apiSecret': b['apiSecret']};
          plants.add(plant);
          return j({'ok': true, 'rev': rev, 'plant': plant});
        }
        final m = RegExp(r'^/api/plants/(\w+)$').firstMatch(p);
        if (m != null && req.method == 'PUT') {
          final at = plants.indexWhere((x) => x['id'] == m.group(1));
          if (at < 0) return j({'ok': false, 'error': 'no_plant', 'message': 'removed'}, 404);
          final b = jsonDecode(req.body) as Map<String, dynamic>;
          plants[at] = {...plants[at], 'label': b['label'], 'cfg': b['cfg']};
          rev++;
          return j({'ok': true, 'rev': rev, 'plant': plants[at]});
        }
        if (m != null && req.method == 'DELETE') {
          plants.removeWhere((x) => x['id'] == m.group(1));
          rev++;
          return j({'ok': true, 'removed': true, 'rev': rev});
        }
        return j({'ok': false, 'error': 'not_found', 'message': 'No such page.'}, 404);
      });
}

Future<AppState> _state(_Server srv) async {
  SharedPreferences.setMockInitialValues({'server_url': 'http://laptop:8000'});
  final s = AppState();
  s.attachLive(FakeAuth()..signedInFlag = true, httpClient: srv.client);
  await s.load();
  return s;
}

/// Waits until the background reading of the plants has finished.
Future<void> _settle(AppState s) async {
  for (var i = 0; i < 200; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (!s.refreshing) return;
  }
}

void main() {
  test('a manager signing in gets every shared plant with its login', () async {
    final srv = _Server();
    srv.plants.addAll([
      {'id': 'p1', 'label': 'Ravi house', 'cfg': _cfg('ravi'), 'password': 'pw-ravi', 'apiSecret': 'sec-ravi'},
      {'id': 'p2', 'label': 'Sita shop', 'cfg': _cfg('sita'), 'password': '', 'apiSecret': ''},
    ]);
    srv.rev = 5;
    final s = await _state(srv);
    s.login(Account.fromServer(_manager));
    await _settle(s);

    expect(s.sharesPlants, isTrue);
    expect(s.fleet.map((f) => f.label), ['Ravi house', 'Sita shop']);
    expect(s.fleet.map((f) => f.sharedId), ['p1', 'p2']);
    final ravi = s.fleet.first;
    expect(await CredStore.read('pw_${ravi.id}'), 'pw-ravi');
    expect(await CredStore.read('sec_${ravi.id}'), 'sec-ravi');
    expect(s.activePlantId, ravi.id);
  });

  test('an employee who is not a manager never asks for the shared plants', () async {
    final srv = _Server();
    srv.plants.add({'id': 'p1', 'label': 'Ravi house', 'cfg': _cfg('ravi'), 'password': 'x', 'apiSecret': ''});
    final s = await _state(srv);
    s.login(Account.fromServer(_staff));
    await _settle(s);
    expect(s.sharesPlants, isFalse);
    expect(s.fleet, isEmpty);
    expect(srv.calls.where((c) => c.contains('/api/plants')), isEmpty);
  });

  test('a plant added on this phone is shared once, and adding the same login again does not list it twice', () async {
    final srv = _Server();
    final s = await _state(srv);
    s.login(Account.fromServer(_manager));
    await _settle(s);

    final cfg = InverterConfig.fromJson(_cfg('anand'));
    final p = s.addPlant(cfg, _snap('Anand villa'), label: 'Anand villa');
    await CredStore.save('pw_${p.id}', 'pw-anand');
    expect(p.dirty, isTrue);
    await s.syncSharedPlants();
    expect(srv.plants, hasLength(1));
    expect(srv.plants.single['password'], 'pw-anand');
    expect(p.sharedId, srv.plants.single['id']);
    expect(p.dirty, isFalse);

    // another manager's phone adds the same login: the server keeps one plant and this phone still has one
    final other = InverterConfig.fromJson(_cfg('anand'));
    srv.calls.clear();
    final again = s.addPlant(other, _snap('Anand villa'));
    expect(again.id, p.id);
    await s.syncSharedPlants();
    expect(srv.plants, hasLength(1));
    expect(s.fleet, hasLength(1));
  });

  test('a plant removed by someone else goes from this phone; a plant removed here goes for everyone, even if the network was off', () async {
    final srv = _Server();
    srv.plants.addAll([
      {'id': 'p1', 'label': 'One', 'cfg': _cfg('one'), 'password': '', 'apiSecret': ''},
      {'id': 'p2', 'label': 'Two', 'cfg': _cfg('two'), 'password': '', 'apiSecret': ''},
    ]);
    final s = await _state(srv);
    s.login(Account.fromServer(_manager));
    await _settle(s);
    expect(s.fleet, hasLength(2));

    srv.plants.removeWhere((x) => x['id'] == 'p1');
    srv.rev++;
    await s.syncSharedPlants();
    expect(s.fleet.map((f) => f.sharedId), ['p2']);

    srv.down = true;
    await s.removePlant(s.fleet.single.id);
    await s.syncSharedPlants();
    expect(s.plantDeletes, ['p2'], reason: 'kept until the server can be told');
    expect(srv.plants, hasLength(1));
    srv.down = false;
    await s.syncSharedPlants();
    expect(s.plantDeletes, isEmpty);
    expect(srv.plants, isEmpty);
  });

  test('an edit is sent to every manager; a plant removed meanwhile is dropped', () async {
    final srv = _Server();
    srv.plants.add({'id': 'p1', 'label': 'One', 'cfg': _cfg('one'), 'password': 'pw', 'apiSecret': ''});
    final s = await _state(srv);
    s.login(Account.fromServer(_manager));
    await _settle(s);
    final f = s.fleet.single;
    f.label = 'One (renamed)';
    f.dirty = true;
    await s.syncSharedPlants();
    expect(srv.plants.single['label'], 'One (renamed)');

    srv.plants.clear();
    f.dirty = true;
    await s.syncSharedPlants();
    expect(s.fleet, isEmpty);
  });

  test('signing out takes the shared plants and their logins off the phone but keeps the manager\'s own local plants', () async {
    final srv = _Server();
    srv.plants.add({'id': 'p1', 'label': 'Shared', 'cfg': _cfg('shared'), 'password': 'pw-shared', 'apiSecret': ''});
    final s = await _state(srv);
    s.login(Account.fromServer(_manager));
    await _settle(s);
    final sharedId = s.fleet.single.id;
    expect(await CredStore.read('pw_$sharedId'), 'pw-shared');
    // a plant that cannot be shared (nothing to log in with) stays local
    s.fleet.add(FleetPlant(id: 'local1', label: 'Mine', cfg: InverterConfig(brand: 'soliscloud')));
    await s.forceLogout('bye');
    expect(s.fleet.map((f) => f.id), ['local1']);
    expect(await CredStore.read('pw_$sharedId'), '');
  });
}

InverterSnapshot _snap(String name) => InverterSnapshot(
      brand: 'soliscloud',
      authMode: 'api',
      plantName: name,
      plantStatus: 'online',
      loggerStatus: 'online',
      currentKw: 1,
      todayKwh: 2,
      monthKwh: 3,
      totalKwh: 4,
      ratedKw: 5,
      syncedAt: DateTime.now().millisecondsSinceEpoch,
    );
