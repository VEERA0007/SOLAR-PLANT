import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/accounts.dart';
import 'package:solar_plant/core/backend_service.dart';
import 'package:solar_plant/core/emp_data.dart';
import 'package:solar_plant/core/fleet.dart';
import 'package:solar_plant/core/lead_docs.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/main.dart' show Shell;
import 'package:solar_plant/ui/emp_leads.dart';
import 'package:solar_plant/ui/emp_quick_estimate.dart';
import 'package:solar_plant/ui/emp_quotation.dart';
import 'package:solar_plant/ui/energy_detail_pages.dart';
import 'package:solar_plant/ui/inverter_tab.dart';
import 'package:solar_plant/ui/lead_documents_page.dart';
import 'package:solar_plant/ui/login_page.dart';
import 'package:solar_plant/ui/panel_specs_page.dart';
import 'package:solar_plant/ui/permissions.dart';
import 'package:solar_plant/ui/service_level.dart';
import 'package:solar_plant/ui/sun_scene.dart';
import 'package:solar_plant/ui/theme.dart';
import 'package:solar_plant/core/veera.dart';
import 'package:solar_plant/ui/veera_ball.dart';

/// The design book: draws the real screens of the app, day and night, and saves them as pictures in design_book/.
/// Nothing here changes the app. It only looks at it. Run by hand or by the "design-book" workflow.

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
  const dejavu = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
  // ignore: avoid_print
  print('extra font present: ${File(dejavu).existsSync()}');
  if (File(dejavu).existsSync()) {
    final loader = FontLoader('DejaVuSans')..addFont(Future.value(ByteData.view(Uint8List.fromList(File(dejavu).readAsBytesSync()).buffer)));
    await loader.load();
    // Some home-screen labels list 'monospace' as their fallback font; give that name the same
    // extra font here so characters such as the small 2 in CO2 are drawn (pictures only).
    final mono = FontLoader('monospace')..addFont(Future.value(ByteData.view(Uint8List.fromList(File(dejavu).readAsBytesSync()).buffer)));
    await mono.load();
  }
  // Widgets that set a size and colour but no font name (some drop-down lists) are drawn with the test
  // tool's plain block font. Give that default name the real Roboto so the pictures show readable words.
  if (byFamily.containsKey('Roboto')) {
    for (final name in const ['Arial', 'Helvetica', 'sans-serif', 'Ahem', 'FlutterTest']) {
      final plain = FontLoader(name);
      for (final f in byFamily['Roboto']!) {
        plain.addFont(Future.value(ByteData.view(Uint8List.fromList(f.readAsBytesSync()).buffer)));
      }
      await plain.load();
    }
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

/// Flutter's debug mode warns that a tap splash may be hidden on a few list rows. It changes nothing in the picture.
void _forgetWarnings(WidgetTester t) {
  Object? e;
  do {
    e = t.takeException();
  } while (e != null);
}

Future<void> _save(WidgetTester t, String name) async {
  final dir = Directory('design_book')..createSync(recursive: true);
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
  _forgetWarnings(t);
}

/// The same wrapper the real app uses: theme for day or night, and the automatic text size.
Widget _app(AppState s, Widget home) => ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final dark = s.isDark(DateTime.now());
        C.apply(dark);
        final base = buildTheme(dark);
        return RepaintBoundary(
          key: _key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: base.copyWith(
              textTheme: base.textTheme.apply(fontFamilyFallback: const ['DejaVuSans']),
              primaryTextTheme: base.primaryTextTheme.apply(fontFamilyFallback: const ['DejaVuSans']),
            ),
            builder: (c, child) {
              final mq = MediaQuery.of(c);
              return MediaQuery(data: mq.copyWith(textScaler: TextScaler.linear(autoTextScale(mq))), child: child!);
            },
            home: home,
          ),
        );
      },
    );

Future<AppState> _state(WidgetTester t, {UserRole? role, required bool dark, required Size size}) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await t.runAsync(() => s.load());
  if (role != null) s.login(kAccounts.firstWhere((a) => a.role == role));
  s.prefs.dark = dark;
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  return s;
}

const _phone = Size(412, 915);

FleetPlant _plant(String id, String name, String brand, double kwp, String status, double liveKw, double todayKwh, {String logger = 'online', double life = 12000}) => FleetPlant(
      id: id,
      label: name,
      cfg: InverterConfig(brand: brand, stationId: id, username: 'ops@genesis.in'),
      snap: InverterSnapshot(
        brand: brand,
        authMode: 'website',
        plantName: name,
        plantStatus: status,
        loggerStatus: logger,
        currentKw: liveKw,
        todayKwh: todayKwh,
        totalKwh: life,
        ratedKw: kwp,
        gridVoltageV: 231,
        inverterTempC: 41,
        syncedAt: DateTime.now().millisecondsSinceEpoch,
        serial: 'SN$id',
        model: 'Model $id',
      ),
    );

void _sampleLeads(AppState s) {
  final now = DateTime.now().millisecondsSinceEpoch;
  Lead l(String id, String name, String mobile, String address, String state, String stage, double kwp, String source, String notes) =>
      Lead(id: id, name: name, mobile: mobile, address: address, state: state, stage: stage, kwp: kwp, source: source, notes: notes, createdMs: now - 86400000 * 3, updatedMs: now - 3600000);
  s.emp.upsertLead(l('ld1', 'Ravi Kumar', '9000000001', 'Kukatpally, Hyderabad', 'Telangana', 'Site survey', 5, 'Walk-in', 'Wants a 5 kW rooftop system. Survey on Saturday.'));
  s.emp.upsertLead(l('ld2', 'Lakshmi Reddy', '9000000002', 'Gachibowli, Hyderabad', 'Telangana', 'Quotation sent', 3, 'Referral', 'Quotation sent. Will decide after the weekend.'));
  s.emp.upsertLead(l('ld3', 'Suresh Varma', '9000000003', 'Benz Circle, Vijayawada', 'Andhra Pradesh', 'New', 10, 'Website', 'Small factory. Call on Monday.'));
  s.emp.upsertLead(l('ld4', 'Anitha Rao', '9000000004', 'Madhapur, Hyderabad', 'Telangana', 'Negotiation', 7.5, 'Exhibition', 'Asks for a better price on the 7.5 kW plan.'));
  s.emp.upsertLead(l('ld5', 'Prasad Industries', '9000000005', 'Jeedimetla, Hyderabad', 'Telangana', 'Won', 25, 'Referral', 'Order received. Documents in progress.'));
}

void _samplePlants(AppState s) {
  s.fleet
    ..add(_plant('1', 'Vasanth villa', 'soliscloud', 5, 'online', 2.1, 17.3))
    ..add(_plant('2', 'Genesis standby', 'soliscloud', 10, 'standby', 0, 4.0))
    ..add(_plant('3', 'Polycab one', 'polycab', 3, 'online', 1.2, 9.0, life: 3400))
    ..add(_plant('4', 'Polycab two', 'polycab', 8, 'offline', 0, 0, logger: 'offline'))
    ..add(_plant('5', 'Fault site', 'soliscloud', 6, 'fault', 0, 0));
  s.activePlantId = '1';
}

void _sampleDocs(AppState s) {
  LeadDoc d(String id, String key, bool sent) => LeadDoc(id: id, key: key, name: '$id.pdf', mime: 'application/pdf', size: 120000, ms: DateTime.now().millisecondsSinceEpoch, sent: sent, ref: 'data:application/pdf;base64,AAAA');
  for (final e in [d('d1', 'aadhaar', true), d('d2', 'pan', true), d('d3', 'elec_bill', true), d('d4', 'ownership', false), d('d5', 'site_photos', true), d('d6', 'quotation', true)]) {
    s.emp.addLeadDoc('ld1', e);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    LevelTab.disableSensor = true;
    skipPermissionPrompt = true;
    SunScene.animate = false;
    PackageInfo.setMockInitialValues(appName: 'Solar Plant', packageName: 'com.gensolar.solar_plant', version: '0.1.0', buildNumber: '251', buildSignature: '');
    await _loadFonts();
    await SunScenePainter.preload();
  });

  for (final dark in [false, true]) {
    final mode = dark ? 'night' : 'day';

    testWidgets('login, customer ($mode)', (t) async {
      final s = await _state(t, dark: dark, size: _phone);
      await t.pumpWidget(_app(s, LoginPage(state: s)));
      await t.pump(const Duration(milliseconds: 400));
      await _save(t, '01-login-customer-$mode');
      await t.tap(find.text('Employee').first);
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(seconds: 2));
      await _save(t, '02-login-employee-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('customer home ($mode)', (t) async {
      final s = await _state(t, role: UserRole.customer, dark: dark, size: _phone);
      await t.pumpWidget(_app(s, Shell(state: s)));
      await t.pump(const Duration(seconds: 1));
      await _save(t, '03-customer-home-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('customer energy pages ($mode)', (t) async {
      final s = await _state(t, role: UserRole.customer, dark: dark, size: const Size(412, 1100));
      final pages = <String, Widget>{
        '04-customer-potential-gain': PotentialGainPage(state: s, kwp: 5, potentialKwh: 22.5, soFarKwh: 14.1, liveKw: 2.8),
        '05-customer-actual-usage': ActualUsagePage(state: s, loadKwh: 18.2, activeKw: 1.4, activeCount: 6),
        '06-customer-net-energy-balance': NetEnergyBalancePage(state: s, genKwh: 20.4, loadKwh: 18.2, selfUsedKwh: 13.5, offsetPct: 74),
        '07-customer-financial-value': FinancialValuePage(state: s, genKwh: 20.4, usedKwh: 13.5),
      };
      for (final e in pages.entries) {
        await t.pumpWidget(_app(s, e.value));
        await t.pump(const Duration(milliseconds: 400));
        await _save(t, '${e.key}-$mode');
      }
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('employee home ($mode)', (t) async {
      final s = await _state(t, role: UserRole.employee, dark: dark, size: _phone);
      _sampleLeads(s);
      _samplePlants(s);
      await t.pumpWidget(_app(s, Shell(state: s)));
      await t.pump(const Duration(seconds: 1));
      await _save(t, '10-employee-home-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('leads ($mode)', (t) async {
      final s = await _state(t, role: UserRole.employee, dark: dark, size: const Size(412, 1000));
      _sampleLeads(s);
      await t.pumpWidget(_app(s, LeadsPage(state: s)));
      await t.pump(const Duration(milliseconds: 400));
      await _save(t, '11-employee-leads-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('lead documents ($mode)', (t) async {
      final s = await _state(t, role: UserRole.employee, dark: dark, size: const Size(412, 2300));
      _sampleLeads(s);
      _sampleDocs(s);
      await t.pumpWidget(_app(s, LeadDocumentsPage(state: s, leadId: 'ld1')));
      await t.pump(const Duration(milliseconds: 400));
      await _save(t, '12-employee-lead-documents-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('quick estimate ($mode)', (t) async {
      final s = await _state(t, role: UserRole.employee, dark: dark, size: const Size(412, 1500));
      await t.pumpWidget(_app(s, QuickEstimatePage(state: s)));
      await t.pump(const Duration(milliseconds: 400));
      final fields = find.byType(TextField);
      if (fields.evaluate().isNotEmpty) {
        await t.enterText(fields.first, '4500');
        await t.pump(const Duration(milliseconds: 400));
      }
      await _save(t, '13-employee-quick-estimate-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('quotation form ($mode)', (t) async {
      final s = await _state(t, role: UserRole.employee, dark: dark, size: const Size(412, 2800));
      await t.pumpWidget(_app(s, QuotationPage(state: s)));
      await t.pump(const Duration(milliseconds: 400));
      await _save(t, '14-employee-quotation-form-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('inverter plants ($mode)', (t) async {
      final s = await _state(t, role: UserRole.employee, dark: dark, size: const Size(412, 2000));
      _samplePlants(s);
      await t.pumpWidget(_app(s, Scaffold(body: InverterTab(state: s))));
      await t.pump(const Duration(milliseconds: 500));
      await _save(t, '15-employee-inverter-plants-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('panel specs ($mode)', (t) async {
      final s = await _state(t, role: UserRole.customer, dark: dark, size: const Size(412, 1500));
      await t.pumpWidget(_app(s, const PanelSpecsPage()));
      await t.pump(const Duration(milliseconds: 400));
      await _save(t, '16-panel-specs-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('Veera, staff ($mode)', (t) async {
      final s = await _state(t, role: UserRole.employee, dark: dark, size: _phone);
      await t.pumpWidget(_app(s, Scaffold(body: VeeraOverlay(state: s, child: const SizedBox.expand()))));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('veera-ball')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('veera-input')), 'what is overtime');
      await t.tap(find.byKey(const ValueKey('veera-send')));
      await t.pumpAndSettle();
      await _save(t, '17-veera-staff-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('Veera, customer ($mode)', (t) async {
      final s = await _state(t, role: UserRole.customer, dark: dark, size: _phone);
      await t.pumpWidget(_app(s, Scaffold(body: VeeraOverlay(state: s, child: const SizedBox.expand()))));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('veera-ball')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('veera-input')), 'how much subsidy will I get');
      await t.tap(find.byKey(const ValueKey('veera-send')));
      await t.pumpAndSettle();
      await _save(t, '18-veera-customer-$mode');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('Veera, a quotation made by chat ($mode)', (t) async {
      final s = await _state(t, role: UserRole.employee, dark: dark, size: const Size(412, 1100));
      s.veera.messages = [
        VeeraMsg(fromUser: true, text: 'Make a quotation for Ravi Kumar, Kukatpally, 5 kW on-grid', ms: 1),
        VeeraMsg(
          fromUser: false,
          text: 'I have prepared the quotation:\n- **Customer:** Ravi Kumar, Kukatpally, Hyderabad\n- **System:** 5 kW on-grid with DCR panels\nPlease check the card below and tap **Make PDF / Word**.',
          ms: 2,
          source: 'ai',
          quote: const {'customerName': 'Ravi Kumar', 'sitePlace': 'Kukatpally, Hyderabad', 'capacityKw': 5, 'consumerCategory': 'Residential', 'moduleStandard': 'DCR', 'systemType': 'On-Grid', 'monthlyUnits': 600},
        ),
      ];
      await t.pumpWidget(_app(s, Scaffold(body: VeeraOverlay(state: s, child: const SizedBox.expand()))));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('veera-ball')));
      await t.pumpAndSettle();
      await _save(t, '19-veera-quotation-$mode');
      await t.pumpWidget(const SizedBox());
    });
  }
}
