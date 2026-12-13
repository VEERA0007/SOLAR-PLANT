import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:solar_plant/core/backend_service.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// What a SolisCloud-style web app serves: a login page that points at its main script, and that script
/// holding the signing key (split in two base64 pieces) and the "WEB 5:" signing prefix.
String _bundle() {
  const key = '0123456789abcdef0123456789abcdef';
  final a = base64Encode(utf8.encode(key.substring(0, 16)));
  final b = base64Encode(utf8.encode(key.substring(16)));
  return 'var k=["$a","$b"];function s(sig){return "WEB 5:"+sig}var c={Version:"5.3.121"};';
}

const _polycab = 'minvertermonitoring.polycab.com';

/// A Polycab portal account with two plants. [goodPassword] false makes the portal refuse the login.
http.Client _portal({bool goodPassword = true, List<String>? hosts}) => MockClient((req) async {
      hosts?.add(req.url.host);
      if (req.url.host == _polycab) {
        if (req.method == 'GET' && req.url.path == '/login') {
          return http.Response('<html><script type="module" src="/assets/index-Ab12Cd.js"></script></html>', 200);
        }
        if (req.url.path == '/assets/index-Ab12Cd.js') return http.Response(_bundle(), 200);
        if (req.url.path == '/api/user/login2') {
          expect(req.headers['Authorization'], startsWith('WEB 5:'));
          expect(req.headers['Origin'], 'https://$_polycab');
          if (!goodPassword) return _json({'code': '1', 'msg': 'Incorrect password'});
          return _json({'code': '0', 'msg': 'ok', 'data': {'csrfToken': 'tok'}});
        }
        switch (req.url.path) {
          case '/api/station/list':
            return _json({
              'code': '0',
              'data': {
                'page': {
                  'records': [
                    {'id': '7', 'stationName': 'Polycab plant one', 'capacity': 5, 'capacityStr': 'kW', 'power': 3.2, 'powerStr': 'kW', 'dayEnergy': 14.5},
                    {'id': '8', 'stationName': 'Polycab plant two'},
                  ],
                },
              },
            });
          case '/api/inverter/listV2':
            return _json({
              'code': '0',
              'data': {
                'page': {
                  'records': [
                    {'id': '70', 'sn': 'PSIS5K0001', 'collectorSn': 'STICK1', 'stationId': '7', 'stationName': 'Polycab plant one', 'pac': 3.2, 'pacStr': 'kW', 'state': 1, 'eToday': 14.5, 'capacity': 5, 'capacityStr': 'kW'},
                  ],
                },
              },
            });
          default:
            return _json({'code': '0', 'data': {}});
        }
      }
      if (req.url.host == 'pv.polycabmonitoring.com') return http.Response('not found', 404);
      return http.Response('', 500);
    });

Future<({bool ok, InverterSnapshot? snapshot, String? error})> _sync(http.Client c) => http.runWithClient(
      () => BackendService.syncInverter(
        rawBaseUrl: '',
        config: InverterConfig(authMode: 'website', brand: 'polygun', username: 'user@example.com'),
        password: 'secret-pass',
      ),
      () => c,
    );

void main() {
  test('Polycab signs in on its own monitoring portal and lists every plant', () async {
    final hosts = <String>[];
    final r = await _sync(_portal(hosts: hosts));
    expect(r.ok, true, reason: r.error);
    final snap = r.snapshot!;
    expect(snap.brand, 'polygun');
    expect(snap.plantName, 'Polycab plant one');
    expect(snap.stations.map((s) => s.id).toList(), ['7', '8']);
    expect(snap.note, contains('Polycab'));
    expect(hosts.toSet(), {_polycab}, reason: 'nothing else was tried once the Polycab portal let the user in');
  });

  test('a refused Polycab login says what each portal answered', () async {
    final r = await _sync(_portal(goodPassword: false));
    expect(r.ok, false);
    final err = r.error!;
    expect(err, contains('Polycab login failed'));
    expect(err, contains('$_polycab: Polycab login failed: Incorrect password'));
    expect(err, contains('pv.polycabmonitoring.com did not open (HTTP 404)'));
  });

  test('only Solis and Polycab are offered, the other makes stay out of the list', () {
    final offered = kInverterBrands.where((b) => kOfferedInverterBrands.contains(b.$1)).map((b) => b.$2).toList();
    expect(offered, ['SolisCloud', 'Polycab']);
  });
}
