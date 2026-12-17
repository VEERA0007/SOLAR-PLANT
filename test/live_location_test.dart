import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/address.dart';
import 'package:solar_plant/core/live_location.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/ui/brand.dart';
import 'package:solar_plant/ui/employee_home.dart';
import 'package:solar_plant/ui/live_location_page.dart';
import 'package:solar_plant/ui/permissions.dart';
import 'package:solar_plant/ui/service_level.dart';
import 'package:solar_plant/ui/sun_scene.dart';
import 'package:solar_plant/ui/theme.dart';

/// Exact address, live position and accuracy: the address text, the filters on the GPS readings, the live
/// map page and the welcome card that shows the address and the running clock.

// ---------------------------------------------------------------------------------------- fakes

class FakeSource implements PositionSource {
  LocState ready;
  final ctl = StreamController<Fix>.broadcast();
  int opened = 0;
  LocState? settingsFor;
  FakeSource([this.ready = LocState.tracking]);

  @override
  Future<LocState> prepare({bool ask = false}) async => ready;

  @override
  Stream<Fix> stream() {
    opened++;
    return ctl.stream;
  }

  @override
  Future<void> openSettings(LocState why) async => settingsFor = why;
}

final _t0 = DateTime(2026, 12, 10, 6, 3, 0);
Fix fx(double lat, double lng, double acc, {int sec = 0}) => Fix(lat, lng, acc, _t0.add(Duration(seconds: sec)));

const _home = Address('Plot 12, Road No 2, Banjara Hills, Hyderabad, Telangana 500034', 'Road No 2, Banjara Hills', 'test');

Future<Address?> _lookupHome(double lat, double lng) async => _home;

/// Blank map tiles, so no test ever goes to the internet.
class _BlankTiles extends TileProvider {
  static final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGN49OIOAAVWAqc6I5YvAAAAAElFTkSuQmCC');
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) => MemoryImage(_png);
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

Future<AppState> _state(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await t.runAsync(() => s.load());
  s.role = UserRole.employee;
  s.loginMobile = '9533334645';
  return s;
}

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(412, 915);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

LiveLocation _loc(FakeSource src, {AddressLookup? lookup, int debounceMs = 5}) =>
    LiveLocation(source: src, lookup: lookup ?? _lookupHome, debounce: Duration(milliseconds: debounceMs), now: () => _t0.add(const Duration(seconds: 3)));

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    LevelTab.disableSensor = true;
    skipPermissionPrompt = true;
    SunScene.animate = false;
    LiveLocationPage.tilesOverride = _BlankTiles();
    PackageInfo.setMockInitialValues(
        appName: 'Solar Planner', packageName: 'com.gensolar.solar_plant', version: '0.0.7', buildNumber: '1', buildSignature: '');
    await _loadFonts();
    await SunScenePainter.preload();
  });

  // ------------------------------------------------------------------------------------ address text

  group('address text', () {
    test('parts are joined most specific first, without blanks, plus codes or repeats', () {
      expect(
        joinAddress(['12-3-45', 'Road No 2', 'Road No 2', 'Q8J2+XM', 'Unnamed Road', 'Banjara Hills', null, '  ', 'Hyderabad', 'Telangana 500034']),
        '12-3-45, Road No 2, Banjara Hills, Hyderabad, Telangana 500034',
      );
    });

    test('a longer part replaces a shorter one it already contains', () {
      expect(joinAddress(['Road No 2', '12-3, Road No 2']), '12-3, Road No 2');
    });

    test('an OpenStreetMap result becomes a street address', () {
      final a = parseOsmAddress({
        'name': '',
        'address': {
          'house_number': '8-2-120',
          'road': 'Road No. 2',
          'neighbourhood': 'Banjara Hills',
          'city': 'Hyderabad',
          'state': 'Telangana',
          'postcode': '500034',
          'country': 'India',
        },
      })!;
      expect(a.line, '8-2-120, Road No. 2, Banjara Hills, Hyderabad, Telangana 500034');
      expect(a.area, 'Road No. 2, Banjara Hills');
      expect(a.source, 'osm');
      expect(parseOsmAddress({'error': 'Unable to geocode'}), isNull);
    });

    test('with nothing found the plus code and the coordinates are shown', () {
      final a = coordinateAddress(17.4435, 78.3772);
      expect(a.line, contains('+'));
      expect(a.line, contains('17.44350, 78.37720'));
    });

    test('distance between two points', () {
      expect(metersBetween(17.0, 78.0, 17.001, 78.0), closeTo(111.2, 0.5));
      expect(metersBetween(17.0, 78.0, 17.0, 78.0), 0);
    });

    test('accuracy wording', () {
      expect(accuracyText(6), '±6.0 m');
      expect(accuracyText(12.4), '±12 m');
      expect(accuracyText(1500), '±1.5 km');
      expect(qualityOf(5), Quality.excellent);
      expect(qualityOf(15), Quality.good);
      expect(qualityOf(40), Quality.fair);
      expect(qualityOf(90), Quality.weak);
      expect(ageText(0), 'Updated just now');
      expect(ageText(5), 'Updated 5 s ago');
      expect(ageText(150), 'Updated 2 min ago');
    });
  });

  // ------------------------------------------------------------------------------- the position filters

  group('live location service', () {
    test('a reading becomes a fix and its street address', () async {
      final src = FakeSource();
      var calls = 0;
      final loc = _loc(src, lookup: (a, b) async {
        calls++;
        return _home;
      });
      await loc.start();
      expect(loc.state, LocState.tracking);
      src.ctl.add(fx(17.4435, 78.3772, 6));
      await _settle();
      expect(loc.fix!.accuracy, 6);
      expect(loc.address!.line, _home.line);
      expect(calls, 1);
      expect(loc.ageSeconds, 3);
      loc.dispose();
    });

    test('a worse reading just after a better one is ignored; a real move looks the address up again', () async {
      final src = FakeSource();
      var calls = 0;
      final loc = _loc(src, lookup: (a, b) async {
        calls++;
        return _home;
      });
      await loc.start();
      src.ctl.add(fx(17.4435, 78.3772, 5));
      await _settle();
      expect(calls, 1);

      // 30 m radius reading one second later, inside the 5 m circle of the good one: noise
      src.ctl.add(fx(17.44352, 78.37722, 30, sec: 1));
      await _settle();
      expect(loc.fix!.accuracy, 5);
      expect(loc.readings, 2);
      expect(loc.used, 1);

      // 5 m step: used, but the address is not looked up again
      src.ctl.add(fx(17.443545, 78.3772, 5, sec: 2));
      await _settle();
      expect(loc.used, 2);
      expect(calls, 1);

      // 60 m away: a new address
      src.ctl.add(fx(17.44404, 78.3772, 5, sec: 3));
      await _settle();
      expect(calls, 2);
      loc.dispose();
    });

    test('a sharper fix at the same spot refreshes the address', () async {
      final src = FakeSource();
      var calls = 0;
      final loc = _loc(src, lookup: (a, b) async {
        calls++;
        return _home;
      });
      await loc.start();
      src.ctl.add(fx(17.4435, 78.3772, 80));
      await _settle();
      expect(calls, 1);
      // 8 m away and ten times more precise: the first address was for a spot 80 m wide
      src.ctl.add(fx(17.44357, 78.3772, 8, sec: 20));
      await _settle();
      expect(calls, 2);
      loc.dispose();
    });

    test('even a weak first fix gets an address, so the card is never empty', () async {
      final src = FakeSource();
      final loc = _loc(src);
      await loc.start();
      src.ctl.add(fx(17.4435, 78.3772, 400));
      await _settle();
      expect(loc.address, isNotNull);
      expect(qualityOf(loc.fix!.accuracy), Quality.weak);
      loc.dispose();
    });

    test('location off or refused is reported and the GPS is not opened', () async {
      final off = FakeSource(LocState.serviceOff);
      final a = _loc(off);
      await a.start();
      expect(a.state, LocState.serviceOff);
      expect(off.opened, 0);
      await a.openSettings();
      expect(off.settingsFor, LocState.serviceOff);
      a.dispose();

      final no = FakeSource(LocState.denied);
      final b = _loc(no);
      await b.start();
      expect(b.state, LocState.denied);
      expect(b.tracking, isFalse);
      b.dispose();
    });

    test('a short refresh keeps the best reading and stops the GPS once one is good enough', () async {
      final src = FakeSource();
      final loc = _loc(src);
      final done = loc.refreshOnce(window: const Duration(seconds: 3), goodEnough: 12);
      await _settle();
      src.ctl.add(fx(17.4435, 78.3772, 40));
      src.ctl.add(fx(17.44351, 78.37721, 8, sec: 1));
      await done;
      expect(loc.fix!.accuracy, 8);
      expect(loc.tracking, isFalse);
      expect(src.ctl.hasListener, isFalse);
      expect(loc.address!.line, _home.line);
      loc.dispose();
    });
  });

  // --------------------------------------------------------------------------------------- map page

  group('live map page', () {
    Future<(AppState, FakeSource, LiveLocation)> open(WidgetTester t, {LocState ready = LocState.tracking}) async {
      final s = await _state(t);
      final src = FakeSource(ready);
      final loc = _loc(src, debounceMs: 100);
      _phone(t);
      await t.pumpWidget(RepaintBoundary(key: _key, child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(false), home: LiveLocationPage(state: s, location: loc))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      return (s, src, loc);
    }

    Future<void> close(WidgetTester t, AppState s, LiveLocation loc) async {
      await t.pumpWidget(const SizedBox());
      loc.dispose();
      s.dispose();
    }

    String textOf(WidgetTester t, String key) => t.widget<Text>(find.byKey(ValueKey(key))).data ?? '';

    testWidgets('waits for the first reading, then shows the address, coordinates and accuracy', (t) async {
      final (s, src, loc) = await open(t);
      expect(textOf(t, 'status'), contains('Getting a precise GPS fix'));
      expect(find.byKey(const ValueKey('me-dot')), findsNothing);

      src.ctl.add(fx(17.4435, 78.3772, 6));
      await t.pump();
      expect(find.byKey(const ValueKey('addr-loading')), findsOneWidget); // the position is shown first, the address follows
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(find.byKey(const ValueKey('status')), findsNothing);
      expect(t.widget<SelectableText>(find.byKey(const ValueKey('addr'))).data, _home.line);
      expect(textOf(t, 'accuracy'), '±6.0 m · Excellent');
      expect(textOf(t, 'coords'), '17.443500, 78.377200');
      expect(find.byKey(const ValueKey('me-dot')), findsOneWidget);
      expect(find.byType(CircleLayer), findsOneWidget);
      expect(find.byKey(const ValueKey('weak-tip')), findsNothing);
      expect(find.text('Open in Maps'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 600)); // the buttons finish fading to their enabled colour
      await _shot(t, 'live-map-good');

      // the position moves: the page follows it and the numbers change
      src.ctl.add(fx(17.4437, 78.3775, 4, sec: 5));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(textOf(t, 'coords'), '17.443700, 78.377500');
      expect(textOf(t, 'accuracy'), '±4.0 m · Excellent');
      expect(t.takeException(), isNull);
      await close(t, s, loc);
    });

    testWidgets('a weak signal says so and tells the person what to do', (t) async {
      final (s, src, loc) = await open(t);
      src.ctl.add(fx(17.4435, 78.3772, 180));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(textOf(t, 'accuracy'), '±180 m · Weak');
      expect(textOf(t, 'weak-tip'), contains('weak'));
      await _shot(t, 'live-map-weak');
      await close(t, s, loc);
    });

    testWidgets('location permission refused: says so and the button asks again', (t) async {
      final (s, src, loc) = await open(t, ready: LocState.denied);
      expect(textOf(t, 'status'), contains('permission'));
      expect(find.text('Allow'), findsOneWidget);
      src.ready = LocState.tracking;
      await t.tap(find.text('Allow'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(loc.state, LocState.tracking);
      expect(src.opened, 1);
      await _shot(t, 'live-map-waiting');
      await close(t, s, loc);
    });

    testWidgets('location switched off: the button opens the phone settings', (t) async {
      final (s, src, loc) = await open(t, ready: LocState.serviceOff);
      expect(textOf(t, 'status'), contains('switched off'));
      await t.tap(find.text('Turn on'));
      await t.pump();
      expect(src.settingsFor, LocState.serviceOff);
      await close(t, s, loc);
    });
  });

  // ------------------------------------------------------------------------------------- welcome card

  group('welcome card', () {
    Future<(AppState, FakeSource, LiveLocation)> home(WidgetTester t, {bool dark = false}) async {
      final s = await _state(t);
      final src = FakeSource();
      final loc = _loc(src);
      _phone(t);
      await t.pumpWidget(RepaintBoundary(
        key: _key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(dark),
          home: Scaffold(body: SafeArea(child: EmployeeHomePage(state: s, location: loc))),
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      return (s, src, loc);
    }

    // the card itself (a rounded rectangle), not the little round dots of the toggle that show the same colours
    bool isCard(BoxDecoration d) => d.shape == BoxShape.rectangle && d.borderRadius != null;

    bool isOrangeBlue(Widget w) {
      if (w is! Container) return false;
      final d = w.decoration;
      if (d is! BoxDecoration || !isCard(d) || d.gradient is! LinearGradient) return false;
      final c = (d.gradient! as LinearGradient).colors;
      return c.length == 2 && c.first == kCardOrange && c.last == kCardBlue;
    }

    testWidgets('orange-to-blue card (the first design), the exact address with its accuracy, and a clock that shows seconds', (t) async {
      final (s, src, loc) = await home(t);
      expect(find.byWidgetPredicate(isOrangeBlue), findsOneWidget);
      expect(find.descendant(of: find.byWidgetPredicate(isOrangeBlue), matching: find.byKey(const ValueKey('location-row'))), findsOneWidget);

      // before the first reading the card says it is finding the place, not a stale city name
      expect(t.widget<Text>(find.byKey(const ValueKey('header-address'))).data, 'Finding your location…');

      src.ctl.add(fx(17.4435, 78.3772, 6));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(t.widget<Text>(find.byKey(const ValueKey('header-address'))).data, _home.line);
      expect(t.widget<Text>(find.byKey(const ValueKey('header-accuracy'))).data, '±6.0 m');

      // date, then the time down to the second
      final first = t.widget<Text>(find.byKey(const ValueKey('clock'))).data!;
      expect(RegExp(r'^\d\d \w{3} \d{4} · \d\d:\d\d:\d\d (AM|PM)$').hasMatch(first), isTrue, reason: first);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1150)));
      await t.pump(const Duration(milliseconds: 300));
      final later = t.widget<Text>(find.byKey(const ValueKey('clock'))).data!;
      expect(later, isNot(first), reason: 'the seconds keep running');
      expect(t.takeException(), isNull);
      await _shot(t, 'header-light');
      await t.pumpWidget(const SizedBox());
      loc.dispose();
      s.dispose();
    });

    testWidgets('tapping the address opens the live map, and coming back keeps the address', (t) async {
      final (s, src, loc) = await home(t);
      src.ctl.add(fx(17.4435, 78.3772, 6));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.byKey(const ValueKey('location-row')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(LiveLocationPage), findsOneWidget);
      expect(loc.tracking, isTrue); // the map follows the phone while it is open
      expect(t.widget<SelectableText>(find.byKey(const ValueKey('addr'))).data, _home.line);

      await t.tap(find.byTooltip('Back'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400)); // the slide-out starts on this frame
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(LiveLocationPage), findsNothing);
      expect(loc.tracking, isFalse); // and stops again, so the GPS is not left running on the home screen
      expect(t.widget<Text>(find.byKey(const ValueKey('header-address'))).data, _home.line);
      await t.pumpWidget(const SizedBox());
      loc.dispose();
      s.dispose();
    });

    bool cardGradient(Widget w, int n, Color first, Color last) {
      if (w is! Container) return false;
      final d = w.decoration;
      if (d is! BoxDecoration || !isCard(d) || d.gradient is! LinearGradient) return false;
      final c = (d.gradient! as LinearGradient).colors;
      return c.length == n && c.first == first && c.last == last;
    }

    testWidgets('the colour toggle: orange and blue by default, then flag colours plain, then flag colours with glow', (t) async {
      final (s, src, loc) = await home(t);
      src.ctl.add(fx(17.4435, 78.3772, 6));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));

      // three dots beside the clock, the first look is picked and it is the old orange and blue
      expect(find.byKey(const ValueKey('card-style-toggle')), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(ValueKey('card-style-$i')), findsOneWidget);
      }
      expect(s.prefs.cardStyle, 0);
      expect(find.byWidgetPredicate(isOrangeBlue), findsOneWidget);
      expect(find.byKey(const ValueKey('card-glow')), findsNothing);

      // plain flag colours: saffron into green, no white, no glow layer
      await t.tap(find.byKey(const ValueKey('card-style-1')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(s.prefs.cardStyle, 1);
      expect(find.byWidgetPredicate((w) => cardGradient(w, 2, kCardSaffron, kCardIndiaGreen)), findsOneWidget);
      expect(find.byWidgetPredicate(isOrangeBlue), findsNothing);
      expect(find.byKey(const ValueKey('card-glow')), findsNothing);
      await _shot(t, 'header-flag-plain');

      // flag colours with the golden-lime middle, the corner glows and the sheen
      await t.tap(find.byKey(const ValueKey('card-style-2')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(s.prefs.cardStyle, 2);
      expect(find.byWidgetPredicate((w) => cardGradient(w, 9, const Color(0xFFEE7C0E), kCardIndiaGreen)), findsOneWidget);
      expect(find.byKey(const ValueKey('card-glow')), findsOneWidget);
      await _shot(t, 'header-flag-glow');

      // nothing else on the card moved: the exact address and the clock are still there, and the card still opens the map
      expect(t.widget<Text>(find.byKey(const ValueKey('header-address'))).data, _home.line);
      expect(find.byKey(const ValueKey('clock')), findsOneWidget);
      expect(find.byKey(const ValueKey('location-row')), findsOneWidget);

      // and back to the first look
      await t.tap(find.byKey(const ValueKey('card-style-0')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byWidgetPredicate(isOrangeBlue), findsOneWidget);
      expect(find.byKey(const ValueKey('card-glow')), findsNothing);

      await t.pumpWidget(const SizedBox());
      loc.dispose();
      s.dispose();
      buildTheme(false);
    });

    testWidgets('the picked look has a night version too', (t) async {
      final (s, src, loc) = await home(t, dark: true);
      src.ctl.add(fx(17.4435, 78.3772, 12));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.byKey(const ValueKey('card-style-2')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('card-glow')), findsOneWidget);
      expect(find.byWidgetPredicate((w) => cardGradient(w, 9, const Color(0xFFEE7C0E), kCardIndiaGreen)), findsNothing, reason: 'the night colours are deeper');
      await _shot(t, 'header-flag-glow-dark');
      await t.tap(find.byKey(const ValueKey('card-style-1')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byWidgetPredicate((w) => cardGradient(w, 2, kCardSaffronDark, kCardIndiaGreenDark)), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      loc.dispose();
      s.dispose();
      buildTheme(false);
    });

    test('the look is kept in the saved preferences, and a bad value falls back into range', () {
      final p = Prefs()..cardStyle = 2;
      expect(Prefs.fromJson(p.toJson()).cardStyle, 2);
      expect(Prefs.fromJson(<String, dynamic>{}).cardStyle, 0, reason: 'older saves have no look: orange and blue');
      expect(Prefs.fromJson(<String, dynamic>{'cardStyle': 9}).cardStyle, 2);
      expect(Prefs.fromJson(<String, dynamic>{'cardStyle': -3}).cardStyle, 0);
    });

    testWidgets('night colours', (t) async {
      final (s, src, loc) = await home(t, dark: true);
      src.ctl.add(fx(17.4435, 78.3772, 12));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byWidgetPredicate(isOrangeBlue), findsNothing); // the deeper night version
      await _shot(t, 'header-dark');
      await t.pumpWidget(const SizedBox());
      loc.dispose();
      s.dispose();
      buildTheme(false);
    });
  });
}
