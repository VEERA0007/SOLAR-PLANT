import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/accounts.dart';
import 'package:solar_plant/core/backend_service.dart';
import 'package:solar_plant/core/fleet.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/ui/energy_detail_pages.dart';
import 'package:solar_plant/ui/inverter_health_bar.dart';
import 'package:solar_plant/ui/theme.dart';
import 'package:solar_plant/ui/weather_compass_pages.dart';

Future<AppState> _state(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await t.runAsync(() => s.load());
  s.role = UserRole.customer;
  s.loginMobile = '9052840543';
  t.view.physicalSize = const Size(412, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  C.apply(false);
  return s;
}

Future<void> _show(WidgetTester t, Widget page) async {
  await t.pumpWidget(MaterialApp(theme: buildTheme(false), home: page));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

InverterSnapshot _snap({int syncedAt = 0, String logger = 'online', String plant = 'online', List<StationRef> stations = const []}) => InverterSnapshot(
      brand: 'polycab',
      authMode: 'website',
      plantName: 'Polycab plant one',
      plantStatus: plant,
      loggerStatus: logger,
      currentKw: 3.2,
      todayKwh: 14.5,
      ratedKw: 5,
      syncedAt: syncedAt,
      stations: stations,
    );

void main() {
  group('energy detail pages', () {
    testWidgets('each of the four home cards opens its own full page', (t) async {
      final s = await _state(t);
      await _show(t, PotentialGainPage(state: s, kwp: 5, potentialKwh: 20, soFarKwh: 8, liveKw: 3.2));
      expect(find.text('Potential Solar Gain'), findsWidgets);
      expect(find.text('Hourly Generation Profile (6 AM – 6 PM)'), findsOneWidget);
      await _show(t, ActualUsagePage(state: s, loadKwh: 12, activeKw: 1.5, activeCount: 3));
      expect(find.text('Actual Site Consumption'), findsWidgets);
      expect(find.text('Open Full Appliance Analysis'), findsOneWidget);
      await _show(t, NetEnergyBalancePage(state: s, genKwh: 20, loadKwh: 12, selfUsedKwh: 9, offsetPct: 75));
      expect(find.text('Net Grid Surplus'), findsWidgets);
      await _show(t, FinancialValuePage(state: s, genKwh: 20, usedKwh: 9));
      expect(find.text('Financial Value & Carbon Impact'), findsWidgets);
      expect(t.takeException(), isNull);
    });

    testWidgets('weather and compass pages open (the compass copes with no sensor)', (t) async {
      final s = await _state(t);
      await _show(t, WeatherDetailPage(state: s));
      expect(find.text('Solar Weather & Irradiance'), findsOneWidget);
      await _show(t, SolarCompassPage(state: s));
      expect(find.text('Solar Alignment Compass'), findsOneWidget);
      await t.pumpWidget(const SizedBox()); // leaves the page, which stops its timer
      expect(t.takeException(), isNull);
    });
  });

  group('inverter health badge', () {
    testWidgets('fresh data reads online, old data stale, no data offline', (t) async {
      await _state(t);
      final now = DateTime.now().millisecondsSinceEpoch;
      await _show(t, Scaffold(body: LoggerConnectionHealthBadge(plant: FleetPlant(id: 'a', cfg: InverterConfig(), snap: _snap(syncedAt: now)))));
      expect(find.text('LOGGER ONLINE'), findsOneWidget);
      await _show(t, Scaffold(body: LoggerConnectionHealthBadge(plant: FleetPlant(id: 'b', cfg: InverterConfig(), snap: _snap(syncedAt: now - 3600 * 1000)))));
      expect(find.text('STALE DATA'), findsOneWidget);
      await _show(t, Scaffold(body: LoggerConnectionHealthBadge(plant: FleetPlant(id: 'c', cfg: InverterConfig(), snap: _snap(syncedAt: now, logger: 'offline')))));
      expect(find.text('LOGGER OFFLINE'), findsOneWidget);
      await _show(t, Scaffold(body: LoggerConnectionHealthBadge(plant: FleetPlant(id: 'd', cfg: InverterConfig(), snap: null))));
      expect(find.text('LOGGER OFFLINE'), findsOneWidget);
    });
  });

  group('customer with several plants', () {
    testWidgets('tapping another plant makes it the connected one and keeps the plant list', (t) async {
      final s = await _state(t);
      const stations = [StationRef('9', 'Polycab plant one', kwp: 5), StationRef('10', 'Polycab plant two', kwp: 10)];
      s.inverterCfg = InverterConfig(authMode: 'website', brand: 'polycab', username: 'info@genesis.in', stationId: '9');
      s.inverterSnap = _snap(stations: stations);

      final client = MockClient((req) async {
        final path = req.url.path;
        Response j(Object o) => http.Response(jsonEncode(o), 200, headers: {'content-type': 'application/json'});
        if (req.url.host != 'pv.polycabmonitoring.com') return http.Response('', 500);
        if (path.endsWith('/UserLogin_v1') || path.endsWith('/UserLogin')) return j({'status': 'ok', 'MemberAutoID': '55', 'token': 'TOK'});
        if (path.endsWith('/Inverterapi/GroupList')) {
          return j({
            'AllGroupList': [
              {'AutoID': '9', 'GoodsTypeName': 'Polycab plant one', 'GoodsKWP': 5},
              {'AutoID': '10', 'GoodsTypeName': 'Polycab plant two', 'GoodsKWP': 10, 'CurrPac': 6000, 'EToday': 31000},
            ],
          });
        }
        return j({'status': 'ok', 'data': []});
      });

      // the secure storage and the network need the real event loop, not the test clock
      final ok = await t.runAsync(() async {
        await CredStore.save('pw_customer', 'secret');
        return http.runWithClient(() => s.switchCustomerStation(stations[1]), () => client);
      });
      expect(ok, true, reason: s.customerSyncError);
      expect(s.inverterCfg.stationId, '10');
      expect(s.inverterSnap!.plantName, 'Polycab plant two');
      expect(s.inverterSnap!.stations.map((e) => e.id).toList(), ['9', '10']);
      expect(s.refreshing, false);
    });
  });
}

typedef Response = http.Response;
