import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:solar_plant/core/backend_service.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// A SolisCloud account with three plants. The inverter list answers for the first plant.
http.Client _solis({bool plantListFails = false}) => MockClient((req) async {
      switch (req.url.path) {
        case '/v1/api/inverterDetailList':
          return _json({
            'success': true,
            'code': '0',
            'data': {
              'records': [
                {'sn': '181209225811F013', 'collectorSn': 'LOG1', 'stationId': '3', 'stationName': 'Genesis poweronics 1', 'pac': 19.18, 'pacStr': 'kW', 'state': 1, 'eToday': 171.5, 'capacity': 72, 'capacityStr': 'kW'},
              ],
            },
          });
        case '/v1/api/userStationList':
          if (plantListFails) return _json({'success': false, 'msg': 'denied'}, 500);
          return _json({
            'success': true,
            'code': '0',
            'data': {
              'page': {
                'records': [
                  {'id': '1', 'stationName': 'Vasanth villa', 'capacity': 5, 'capacityStr': 'kW', 'power': 2.1, 'powerStr': 'kW', 'dayEnergy': 17.3},
                  {'id': '2', 'stationName': 'Genesis poweronics 2'},
                  {'id': '3', 'stationName': 'Genesis poweronics 1', 'capacity': 72, 'capacityStr': 'kW', 'power': 19.18, 'powerStr': 'kW', 'dayEnergy': 171.5},
                  {'id': '3', 'stationName': 'a repeat of plant 3'},
                ],
              },
            },
          });
        default:
          return _json({'success': true, 'code': '0', 'data': []});
      }
    });

Future<({bool ok, InverterSnapshot? snapshot, String? error})> _sync(http.Client c) => http.runWithClient(
      () => BackendService.syncInverter(
        rawBaseUrl: '',
        config: InverterConfig(authMode: 'api', brand: 'soliscloud', apiKey: '1300386381676777777'),
        apiSecret: 'k' * 32,
      ),
      () => c,
    );

void main() {
  test('a SolisCloud login hands over every plant of the account, with the figures the list carries', () async {
    final r = await _sync(_solis());
    expect(r.ok, true, reason: r.error);
    final snap = r.snapshot!;
    expect(snap.plantName, 'Genesis poweronics 1');
    expect(snap.stations.map((s) => s.id).toList(), ['1', '2', '3'], reason: 'a plant listed twice is kept once');
    expect(snap.stations.map((s) => s.name).toList(), ['Vasanth villa', 'Genesis poweronics 2', 'Genesis poweronics 1']);
    final first = snap.stations.first;
    expect((first.kwp, first.liveKw, first.todayKwh), (5.0, 2.1, 17.3));
    final bare = snap.stations[1];
    expect((bare.kwp, bare.liveKw, bare.todayKwh), (null, null, null), reason: 'no figures invented when the list has none');
    // and the list survives saving and loading
    final back = InverterSnapshot.fromJson(snap.toJson());
    expect(back.stations.length, 3);
    expect(back.stations.first.kwp, 5.0);
  });

  test('if the plant list cannot be read the one plant still connects', () async {
    final r = await _sync(_solis(plantListFails: true));
    expect(r.ok, true, reason: r.error);
    expect(r.snapshot!.stations, isEmpty);
    expect(r.snapshot!.plantName, 'Genesis poweronics 1');
  });
}
