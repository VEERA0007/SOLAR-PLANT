import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/accounts.dart';
import 'package:solar_plant/core/backend_service.dart';
import 'package:solar_plant/core/calc.dart';
import 'package:solar_plant/core/fleet.dart';
import 'package:solar_plant/core/quotation.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/ui/inverter_sync_sheet.dart';
import 'package:solar_plant/ui/quotation_sheet.dart';
import 'package:solar_plant/ui/theme.dart';

QuotationInput _input() {
  final e = EstimateInput(mode: 'bill', monthlyBill: 4000, tariff: 7.5, yieldPerKwDay: 4.3, dcr: true, subsidy: true);
  final first = calculate(e);
  e.costPerKw = defaultRatePerKw(first.kw, 'DCR', 'On-Grid');
  final r = calculate(e);
  return quotationFromEstimate(e: e, r: r, quoteNumber: '', customerName: 'Ravi Kumar', customerMobile: '9876543210', sitePlace: 'Kukatpally', plantTitle: '', preparedBy: 'Solar Manager', preparedByMobile: '9533334645');
}

Future<AppState> _state(WidgetTester t, UserRole r) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await t.runAsync(() => s.load());
  s.role = r;
  s.loginMobile = r == UserRole.employee ? '9533334645' : '9052840543';
  t.view.physicalSize = const Size(412, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  return s;
}

Future<void> _openFrom(WidgetTester t, Future<void> Function(BuildContext) open) async {
  C.apply(false);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(false),
    home: Builder(builder: (c) => Scaffold(body: Center(child: ElevatedButton(onPressed: () => open(c), child: const Text('open'))))),
  ));
  await t.tap(find.text('open'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
}

InverterSnapshot _snap() => InverterSnapshot(
      brand: 'soliscloud',
      authMode: 'website',
      plantName: 'Genesis poweronics 1',
      currentKw: 19.18,
      todayKwh: 171.5,
      ratedKw: 72,
      syncedAt: DateTime.now().millisecondsSinceEpoch,
      model: '1209',
      serial: '181209225811F013',
      stations: const [
        StationRef('1', 'Vasanth villa', kwp: 5, liveKw: 2.1, todayKwh: 17.3),
        StationRef('2', 'Genesis poweronics 2'),
        StationRef('3', 'Genesis poweronics 1'),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GST switch in the quotation sheet', () {
    testWidgets('on by default; off shows no GST and the total stays the same', (t) async {
      final s = await _state(t, UserRole.employee);
      await _openFrom(t, (c) => showQuotationSheet(c, s, _input()));
      expect(find.byKey(const ValueKey('gst-switch')), findsOneWidget);
      expect(find.text('GST 8.9%'), findsOneWidget);
      expect(find.text('Gross cost (incl. GST)'), findsOneWidget);
      expect(t.widget<SwitchListTile>(find.byKey(const ValueKey('gst-switch'))).value, true);
      final withGst = Quotation.build(_input());
      final noGst = Quotation.build(_input()..gstOn = false);
      expect(find.text(inr(withGst.grossCost)), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('gst-switch')));
      await t.pump();
      expect(t.widget<SwitchListTile>(find.byKey(const ValueKey('gst-switch'))).value, false);
      expect(find.text('Total cost (without GST)'), findsOneWidget);
      expect(find.text('Gross cost (incl. GST)'), findsNothing);
      expect(find.text(inr(noGst.grossCost)), findsOneWidget);
      expect(noGst.grossCost, withGst.grossCost, reason: 'the per-kW price is fixed: the switch only takes the GST line away');
      expect(find.textContaining('without GST'), findsWidgets);
    });

    testWidgets('the Preview button opens the 7-page preview, and it follows the switch', (t) async {
      final s = await _state(t, UserRole.employee);
      await _openFrom(t, (c) => showQuotationSheet(c, s, _input()));
      await t.tap(find.byKey(const ValueKey('gst-switch'))); // off
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('quote-preview')));
      await t.tap(find.byKey(const ValueKey('quote-preview')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Preview'), findsOneWidget);
      expect(find.text('7 pages · A4 · PDF'), findsOneWidget);
      expect(find.byKey(const ValueKey('preview-page-1')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  group('inverter dialog', () {
    testWidgets('employee: website login only, no plant name or optional boxes, all plants listed', (t) async {
      final s = await _state(t, UserRole.employee);
      final plant = FleetPlant(id: 'p1', cfg: InverterConfig(username: 'ops@genesis.in', stationId: '3'), snap: _snap());
      s.fleet.add(plant);
      await _openFrom(t, (c) => showInverterSyncDialog(c, s, plant: plant));

      expect(find.text('Manufacturer website login'), findsOneWidget);
      expect(find.textContaining('API Integration'), findsNothing);
      expect(find.text('Manufacturer Login'), findsNothing);
      expect(find.text('Plant name'), findsNothing);
      expect(find.textContaining('Optional'), findsNothing);
      expect(find.textContaining('serial no.'), findsNothing);
      expect(find.text('Manufacturer Website Credentials'), findsOneWidget);
      expect(find.text('Email / Username'), findsOneWidget);

      // every plant on the account
      expect(find.text('All Connected Plants (3)'), findsOneWidget);
      expect(find.text('3 FOUND'), findsOneWidget);
      expect(find.byKey(const ValueKey('import-all')), findsOneWidget);
      expect(find.text('Import All 3 Connected Plants'), findsOneWidget);
      expect(find.text('Vasanth villa'), findsOneWidget);
      expect(find.text('5.0 kWp · 2.10 kW live · 17.3 kWh today'), findsOneWidget);
      expect(find.text('Genesis poweronics 2'), findsOneWidget);
      expect(find.text('Tap to add this plant'), findsOneWidget);
      // the plant that is open shows its own figures and a tick
      expect(find.text('72.0 kWp · 19.18 kW live · 171.5 kWh today'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('plant-3')), matching: find.byIcon(Icons.check_circle)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('plant-1')), matching: find.byIcon(Icons.chevron_right)), findsOneWidget);
      // after login nothing changed: the specification and generation cards are still there
      expect(find.text('Inverter model & specification'), findsOneWidget);
      expect(find.text('Save & Sync Now'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('customer: the plants are listed to choose from, without the import button', (t) async {
      final s = await _state(t, UserRole.customer);
      s.applyCustomerSnapshot(_snap());
      await _openFrom(t, (c) => showInverterSyncDialog(c, s));
      expect(find.text('Inverter Live Sync'), findsOneWidget);
      expect(find.text('All Connected Plants (3)'), findsOneWidget);
      expect(find.byKey(const ValueKey('import-all')), findsNothing);
      expect(find.text('Plant name'), findsNothing);
      expect(find.textContaining('API Integration'), findsNothing);
      expect(find.textContaining('Optional'), findsNothing);
      expect(find.text('Vasanth villa'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('a single-plant account shows no plant list', (t) async {
      final s = await _state(t, UserRole.employee);
      final one = InverterSnapshot(brand: 'soliscloud', authMode: 'website', plantName: 'Solo', syncedAt: 1, stations: const [StationRef('9', 'Solo')]);
      final plant = FleetPlant(id: 'p2', cfg: InverterConfig(username: 'a@b.c'), snap: one);
      s.fleet.add(plant);
      await _openFrom(t, (c) => showInverterSyncDialog(c, s, plant: plant));
      expect(find.textContaining('All Connected Plants'), findsNothing);
      expect(find.byKey(const ValueKey('import-all')), findsNothing);
    });

    testWidgets('the manufacturer list offers only SolisCloud and Polycab', (t) async {
      final s = await _state(t, UserRole.employee);
      await _openFrom(t, (c) => showInverterSyncDialog(c, s));
      await t.tap(find.byType(DropdownButtonFormField<String>));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Polycab'), findsOneWidget);
      expect(find.text('SolisCloud'), findsWidgets);
      for (final hidden in ['Solarman', 'Growatt', 'Sungrow', 'GoodWe', 'PURE', 'Hitachi']) {
        expect(find.textContaining(hidden), findsNothing, reason: '$hidden is hidden');
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('a plant saved with another make keeps that make in its list when edited', (t) async {
      final s = await _state(t, UserRole.employee);
      final plant = FleetPlant(id: 'g1', cfg: InverterConfig(brand: 'growatt', username: 'a@b.c'), snap: InverterSnapshot(brand: 'growatt', authMode: 'website', plantName: 'Old plant', syncedAt: 1));
      s.fleet.add(plant);
      await _openFrom(t, (c) => showInverterSyncDialog(c, s, plant: plant));
      await t.tap(find.byType(DropdownButtonFormField<String>));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Growatt ShineServer'), findsWidgets);
      expect(find.text('Polycab'), findsOneWidget);
      expect(find.textContaining('Solarman'), findsNothing);
    });

    testWidgets('a new employee plant starts with only the login fields', (t) async {
      final s = await _state(t, UserRole.employee);
      await _openFrom(t, (c) => showInverterSyncDialog(c, s));
      expect(find.text('Add inverter plant'), findsOneWidget);
      expect(find.text('Inverter Manufacturer'), findsOneWidget);
      expect(find.text('Email / Username'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Login & Sync Now'), findsOneWidget);
      expect(find.text('Plant name'), findsNothing);
      expect(find.textContaining('Optional'), findsNothing);
    });
  });

  test('a plant found on an account keeps its figures when saved and loaded', () {
    const st = StationRef('1', 'Vasanth villa', kwp: 5, liveKw: 2.1, todayKwh: 17.3);
    final back = StationRef.fromJson(st.toJson());
    expect((back.id, back.name, back.kwp, back.liveKw, back.todayKwh), ('1', 'Vasanth villa', 5.0, 2.1, 17.3));
    final bare = StationRef.fromJson(const StationRef('2', 'B').toJson());
    expect((bare.kwp, bare.liveKw, bare.todayKwh), (null, null, null));
  });
}
