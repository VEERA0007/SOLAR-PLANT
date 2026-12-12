import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/address.dart';
import 'package:solar_plant/core/calc.dart';
import 'package:solar_plant/core/emp_data.dart';
import 'package:solar_plant/core/leave_rules.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/ui/attendance_calendar.dart';
import 'package:solar_plant/ui/emp_attendance.dart';
import 'package:solar_plant/ui/theme.dart';

/// The attendance calendar (coloured days, tap a day for the punches), the leave balance and its
/// rules, and the tour bill form (proof required, 3 rupees a km).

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

Widget _app(Widget home) => RepaintBoundary(key: _key, child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(false), home: home));

Future<AppState> _state(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await t.runAsync(() => s.load());
  t.view.physicalSize = const Size(412, 915);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  return s;
}

Attendance _punch(String id, DateTime inAt, DateTime? outAt, {bool office = true, double lat = 17.41262, double lng = 78.43981}) => Attendance(
      id: id,
      day: dayKey(inAt),
      inMs: inAt.millisecondsSinceEpoch,
      outMs: outAt?.millisecondsSinceEpoch,
      inOffice: office,
      distanceM: office ? 8 : 5400,
      lat: lat,
      lng: lng,
      outLat: outAt == null ? null : lat,
      outLng: outAt == null ? null : lng,
    );

LeaveReq _leave(String type, String day, [String status = 'Approved']) => LeaveReq(id: '$type$day', type: type, from: day, to: day, reason: 'Reason', status: status, createdMs: 1);

Future<Address?> _fakeAddress(double lat, double lng) async => const Address('Plot 21, Madhura Nagar, Hyderabad, Telangana 500038', 'Madhura Nagar', 'test');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  testWidgets('calendar: present is green, leaves have their own colours, tapping a day shows the punches', (t) async {
    final s = await _state(t);
    final now = DateTime(2026, 12, 11, 10);
    s.emp.addAttendance(_punch('a1', DateTime(2026, 12, 1, 9, 5), DateTime(2026, 12, 1, 19, 30)));
    s.emp.addAttendance(_punch('a2', DateTime(2026, 12, 2, 9, 40), DateTime(2026, 12, 2, 13, 0), office: false, lat: 17.4901, lng: 78.3912));
    s.emp.addAttendance(_punch('a3', DateTime(2026, 12, 2, 14, 10), DateTime(2026, 12, 2, 18, 20), office: false, lat: 17.4801, lng: 78.3812));
    s.emp.addLeave(_leave('Casual leave', '2026-12-03'));
    s.emp.addLeave(_leave('Sick leave', '2026-12-04'));
    s.emp.addLeave(_leave('Half day', '2026-12-07'));
    s.emp.addLeave(_leave('Loss of pay', '2026-12-08'));
    s.emp.addLeave(_leave('Earned leave', '2026-12-09', 'Pending'));
    await t.pumpWidget(_app(Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: [AttendanceCalendar(emp: s.emp, now: now, lookup: _fakeAddress)]))));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('December 2026'), findsOneWidget);

    // the day numbers (the legend counts below the grid are smaller text)
    Finder dayText(String day) => find.byWidgetPredicate((w) => w is Text && w.data == day && w.style?.fontSize == 14);

    Color? fillOf(String day) {
      final box = t.widget<DecoratedBox>(find.ancestor(of: dayText(day), matching: find.byType(DecoratedBox)).first);
      return (box.decoration as BoxDecoration).color;
    }

    expect(fillOf('1'), dayColour(DayKind.present)); // present: green with the date on it
    expect(fillOf('2'), dayColour(DayKind.present));
    expect(fillOf('3'), dayColour(DayKind.casual));
    expect(fillOf('4'), dayColour(DayKind.sick));
    expect(fillOf('5'), dayColour(DayKind.absent)); // a working day with no punch
    expect(fillOf('6'), isNull); // Sunday: weekly off
    expect(fillOf('7'), dayColour(DayKind.half));
    expect(fillOf('8'), dayColour(DayKind.lop));
    expect(fillOf('9')!.a, lessThan(.3)); // waiting for approval: only a tint
    expect(fillOf('12'), isNull); // not come yet
    expect(dayColour(DayKind.present), isNot(dayColour(DayKind.absent)));

    // today is picked first and has no punch yet
    expect(find.text('Friday, 11 Dec 2026'), findsOneWidget);
    expect(find.text('No check-in yet today.'), findsOneWidget);

    // tap the 1st: punch in and punch out, with the address
    await t.tap(dayText('1'));
    await t.pump();
    await t.pump(); // the address lookup answers after the first frame
    expect(find.text('Tuesday, 01 Dec 2026'), findsOneWidget);
    expect(find.textContaining('Punch in'), findsOneWidget);
    expect(find.textContaining('Punch out'), findsOneWidget);
    expect(find.text(clockText(DateTime(2026, 12, 1, 9, 5).millisecondsSinceEpoch)), findsOneWidget);
    expect(find.text(clockText(DateTime(2026, 12, 1, 19, 30).millisecondsSinceEpoch)), findsOneWidget);
    expect(find.textContaining('Plot 21, Madhura Nagar'), findsNWidgets(2)); // where it went in and where it went out
    expect(find.textContaining('17.41262'), findsNWidgets(2));
    expect(find.text('Office'), findsOneWidget);
    expect(find.text('Extra hours'), findsOneWidget);
    await _shot(t, 'attendance-calendar-office-day');

    // two field sessions on the 2nd
    await t.tap(dayText('2'));
    await t.pump();
    expect(find.textContaining('Punch in'), findsNWidgets(2));
    expect(find.text('Field'), findsNWidgets(2));
    expect(find.textContaining('17.4901'), findsNWidgets(2));

    // a leave day says what it is
    await t.tap(dayText('4'));
    await t.pump();
    expect(find.textContaining('Sick leave'), findsWidgets);
    expect(find.text('No check-in on this day.'), findsOneWidget);
    await _shot(t, 'attendance-calendar-leave-day');

    // other months
    await t.tap(find.byTooltip('Next month'));
    await t.pump();
    expect(find.text('January 2027'), findsOneWidget);
    expect(find.text('Back to today'), findsOneWidget);
    await t.tap(find.text('Back to today'));
    await t.pump();
    expect(find.text('December 2026'), findsOneWidget);
    await t.tap(find.byTooltip('Previous month'));
    await t.pump();
    expect(find.text('November 2026'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('attendance tab: no office panel, the calendar sits under Check In', (t) async {
    final s = await _state(t);
    await t.pumpWidget(_app(AttendancePage(state: s, lookup: _fakeAddress)));
    await t.pump(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    expect(find.text('Check In'), findsOneWidget);
    expect(find.textContaining('radius'), findsNothing);
    expect(find.textContaining('Hyderabad office'), findsNothing);
    expect(find.textContaining('History'), findsNothing);
    expect(find.byType(AttendanceCalendar), findsOneWidget);
    await _shot(t, 'attendance-tab');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('leaves tab: balance, rules and the request check', (t) async {
    final s = await _state(t);
    await t.pumpWidget(_app(AttendancePage(state: s, initialTab: 1, lookup: _fakeAddress)));
    await t.pump(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    expect(find.text('Leave balance'), findsOneWidget);
    expect(find.text('Casual leave'), findsWidgets);
    expect(find.text('Sick leave'), findsOneWidget);
    expect(find.text('Earned leave'), findsOneWidget);
    final month = DateTime.now().month;
    expect(find.text('$month day${month == 1 ? '' : 's'}'), findsOneWidget); // casual leave added so far, none used
    expect(find.textContaining('carry forward'), findsWidgets);
    await _shot(t, 'leaves-balance');

    // a reason is needed
    await t.ensureVisible(find.text('Submit leave request'));
    await t.pump();
    await t.tap(find.text('Submit leave request'));
    await t.pump();
    expect(find.text('Write the reason for the leave.'), findsOneWidget);
    expect(s.emp.leaves, isEmpty);

    // casual leave for today is within the balance
    await t.enterText(find.byType(TextField).first, 'Family function');
    await t.tap(find.text('Submit leave request'));
    await t.pump();
    expect(s.emp.leaves.length, 1);
    expect(s.emp.leaves.first.type, 'Casual leave');
    expect(s.emp.leaves.first.status, 'Pending');

    // the same day again is refused
    await t.enterText(find.byType(TextField).first, 'Again');
    await t.tap(find.text('Submit leave request'));
    await t.pump();
    expect(s.emp.leaves.length, 1);
    expect(find.textContaining('already have a leave request'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('tour bill: a proof is required and the amount is 3 rupees a km', (t) async {
    final s = await _state(t);
    String? picked;
    await t.pumpWidget(_app(AttendancePage(
      state: s,
      initialTab: 2,
      lookup: _fakeAddress,
      pickProof: (context, id) async => picked = 'missing-$id.jpg',
    )));
    await t.pump(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    expect(find.text('Proof (required)'), findsOneWidget);

    // no place, no distance, no proof
    await t.ensureVisible(find.text('Add bill'));
    await t.pump();
    await t.tap(find.text('Add bill'));
    await t.pump();
    expect(find.textContaining('place or site'), findsOneWidget);
    expect(s.emp.tours, isEmpty);

    await t.enterText(find.byType(TextField).at(0), 'Warangal site');
    await t.enterText(find.byType(TextField).at(1), '40');
    await t.pump();
    // the amount is worked out, there is no amount to type
    expect(find.text(inr(120)), findsOneWidget);
    expect(find.textContaining('x ${inr(3)} per km'), findsOneWidget);
    await t.tap(find.text('Add bill'));
    await t.pump();
    expect(find.textContaining('at least one proof'), findsOneWidget);
    expect(s.emp.tours, isEmpty);

    await t.ensureVisible(find.text('Add proof'));
    await t.pump();
    await t.tap(find.text('Add proof'));
    await t.pump();
    expect(picked, isNotNull);
    expect(find.text('Add proof'), findsOneWidget); // room for more
    await t.ensureVisible(find.text('Add bill'));
    await t.pump();
    await _shot(t, 'tour-form-with-proof');
    await t.tap(find.text('Add bill'));
    await t.pump();
    expect(s.emp.tours.length, 1);
    final b = s.emp.tours.first;
    expect(b.km, 40);
    expect(b.rate, 3);
    expect(b.amount, 120);
    expect(b.proofs, [picked]);
    expect(find.textContaining('40 km x ${inr(3)}'), findsOneWidget);
    expect(t.takeException(), isNull);
    await _shot(t, 'tour-bill-added');
    await t.pumpWidget(const SizedBox());
    s.dispose();
  });
}
