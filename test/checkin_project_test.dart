import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/attendance_logic.dart';
import 'package:solar_plant/core/emp_data.dart';
import 'package:solar_plant/core/project.dart';
import 'package:solar_plant/core/quotation.dart';
import 'package:solar_plant/core/reminders.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/export/quotation_share.dart';
import 'package:solar_plant/main.dart' show Shell;
import 'package:solar_plant/ui/customer_project_page.dart';
import 'package:solar_plant/ui/emp_leads.dart';
import 'package:solar_plant/ui/online_ring.dart';
import 'package:solar_plant/ui/permissions.dart';
import 'package:solar_plant/ui/quotation_sheet.dart';
import 'package:solar_plant/ui/service_level.dart';
import 'package:solar_plant/ui/sun_scene.dart';
import 'package:solar_plant/ui/theme.dart';

/// The green/red ring on the welcome photo, lead reminders, the customer's project status and the WhatsApp Proposal / DPR share.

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

class _Host extends StatelessWidget {
  final AppState s;
  final Widget? home;
  const _Host(this.s, {this.home});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: s,
        builder: (context, _) => RepaintBoundary(
          key: _key,
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(s.isDark(DateTime.now())), home: home ?? Shell(state: s)),
        ),
      );
}

Future<AppState> _signedIn(WidgetTester t, UserRole r, {Widget? home, bool dark = false, Size size = const Size(412, 915)}) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await t.runAsync(() => s.load());
  s.role = r;
  s.loginMobile = r == UserRole.employee ? '9533334645' : '9052840543';
  s.prefs.dark = dark;
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(_Host(s, home: home));
  await t.pump(const Duration(seconds: 1));
  return s;
}

Attendance _in(String id, {int? outMs, int agoMin = 30}) => Attendance(
      id: id,
      day: dayKey(DateTime.now()),
      inMs: DateTime.now().millisecondsSinceEpoch - agoMin * 60000,
      outMs: outMs,
      inOffice: true,
      distanceM: 6,
      lat: 17.41262,
      lng: 78.43981,
    );

Color _ringColor(WidgetTester t, String key) {
  final inner = find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(DecoratedBox));
  final deco = t.widget<DecoratedBox>(inner.first).decoration as BoxDecoration;
  return (deco.border! as Border).top.color;
}

Lead _lead(String id, {int followUpMs = 0, String stage = 'New', String name = 'Ravi Kumar', String mobile = '9000000000'}) =>
    Lead(id: id, name: name, mobile: mobile, address: 'Kukatpally', state: 'Telangana', stage: stage, kwp: 5, createdMs: 1, followUpMs: followUpMs);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    LevelTab.disableSensor = true;
    skipPermissionPrompt = true;
    SunScene.animate = false;
    PackageInfo.setMockInitialValues(
        appName: 'Solar Planner', packageName: 'com.gensolar.solar_plant', version: '0.0.7', buildNumber: '1', buildSignature: '');
    await _loadFonts();
    await SunScenePainter.preload();
  });

  // ---------------------------------------------------------------- the ring
  group('welcome photo ring', () {
    test('online means checked in and not yet checked out', () {
      final e = EmpData();
      expect(isOnline(e), isFalse);
      e.attendance.add(_in('a1'));
      expect(isOnline(e), isTrue);
      e.attendance.first.outMs = DateTime.now().millisecondsSinceEpoch;
      expect(isOnline(e), isFalse);
      e.attendance.insert(0, _in('a2')); // checks in again later
      expect(isOnline(e), isTrue);
    });

    testWidgets('red when not checked in, green while checked in, red again after check-out, and nothing moves', (t) async {
      final s = await _signedIn(t, UserRole.employee);
      const red = ValueKey('online-ring-red');
      const green = ValueKey('online-ring-green');

      // not checked in
      expect(find.byKey(red), findsOneWidget);
      expect(find.byKey(green), findsNothing);
      expect(_ringColor(t, 'online-ring-red'), kOfflineRed);
      final avatar = find.descendant(of: find.byType(OnlineRing), matching: find.byType(CircleAvatar));
      final avatarRect = t.getRect(avatar);
      final ringBox = t.getRect(find.byType(OnlineRing));
      expect(ringBox.size, avatarRect.size, reason: 'the ring takes no room of its own');
      expect(avatarRect.width, 56);
      await _shot(t, 'ring-offline');

      // checks in
      s.emp.addAttendance(_in('c1'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(green), findsOneWidget);
      expect(find.byKey(red), findsNothing);
      expect(_ringColor(t, 'online-ring-green'), kOnlineGreen);
      expect(t.getRect(avatar), avatarRect, reason: 'the photo stays exactly where it was');
      await _shot(t, 'ring-online');

      // checks out
      expect(s.emp.checkOut(), isTrue);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(red), findsOneWidget);
      expect(find.byKey(green), findsNothing);
      expect(t.getRect(avatar), avatarRect);
      expect(t.takeException(), isNull);

      // checks in a second time the same day
      s.emp.addAttendance(_in('c2'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(green), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    });

    testWidgets('the ring shows in the dark look and on a small phone without layout errors', (t) async {
      final s = await _signedIn(t, UserRole.employee, dark: true, size: const Size(360, 640));
      s.emp.addAttendance(_in('d1'));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('online-ring-green')), findsOneWidget);
      await _shot(t, 'ring-online-dark-small');
      await t.pumpWidget(const SizedBox());
      s.dispose();
    });
  });

  // ---------------------------------------------------------------- reminders
  group('lead reminders', () {
    final now = DateTime(2026, 12, 31, 10, 0);
    int at(int d, int h, [int m = 0]) => DateTime(2026, 12, 31 + d, h, m).millisecondsSinceEpoch;

    test('state and wording: none, overdue, today, tomorrow and later', () {
      expect(followUpState(_lead('a'), now), FollowUpState.none);
      expect(followUpState(_lead('b', followUpMs: at(0, 9)), now), FollowUpState.overdue);
      expect(followUpState(_lead('c', followUpMs: at(-1, 17)), now), FollowUpState.overdue);
      expect(followUpState(_lead('d', followUpMs: at(0, 16, 30)), now), FollowUpState.today);
      expect(followUpState(_lead('e', followUpMs: at(1, 10)), now), FollowUpState.upcoming);
      expect(followUpText(at(0, 9), now), 'Overdue since 9:00 AM');
      expect(followUpText(at(-1, 17), now), 'Overdue since 30 Dec, 5:00 PM');
      expect(followUpText(at(0, 16, 30), now), 'Today 4:30 PM');
      expect(followUpText(at(1, 10), now), 'Tomorrow 10:00 AM');
      expect(followUpText(at(3, 11), now), '03 Jan, 11:00 AM');
      expect(followUpText(at(0, 0, 5), now), 'Overdue since 12:05 AM');
      expect(followUpText(at(0, 12), now), 'Today 12:00 PM');
    });

    test('only open leads that are overdue or due today are listed, the earliest first', () {
      final list = dueFollowUps([
        _lead('late', followUpMs: at(0, 16)),
        _lead('over', followUpMs: at(-2, 11)),
        _lead('later', followUpMs: at(2, 11)),
        _lead('won', followUpMs: at(0, 9), stage: 'Won'),
        _lead('lost', followUpMs: at(0, 9), stage: 'Lost'),
        _lead('none'),
      ], now);
      expect([for (final l in list) l.id], ['over', 'late']);
    });

    test('reminder and project fields survive saving and loading', () {
      final l = _lead('x', followUpMs: at(1, 10));
      l.followUpNote = 'Call about the quote';
      l.setProject(3, ' Design approved ', 5000);
      final back = Lead.fromJson(l.toJson());
      expect(back.followUpMs, l.followUpMs);
      expect(back.followUpNote, 'Call about the quote');
      expect(back.projectDone, 3);
      expect(back.projectNote, 'Design approved');
      expect(back.projectUpdatedMs, 5000);
      expect(back.projectLog.single.done, 3);
      expect(back.hasProject, isTrue);
      expect(Lead.fromJson(_lead('y').toJson()).hasProject, isFalse);
      // an old saved lead without the new fields still loads
      expect(Lead.fromJson({'id': 'o', 'name': 'Old', 'mobile': '9000000001', 'createdMs': 1}).followUpMs, 0);
    });

    testWidgets('add a reminder in the lead form, see it on the card, move it, finish it', (t) async {
      final s = await _signedIn(t, UserRole.employee, home: const SizedBox());
      await t.pumpWidget(_Host(s, home: LeadsPage(state: s)));
      await t.pump();
      await t.tap(find.text('New lead'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('lead-name')), 'Anil Reddy');
      await t.enterText(find.byKey(const ValueKey('lead-mobile')), '9876543210');
      await t.ensureVisible(find.byKey(const ValueKey('fu-1h')));
      await t.tap(find.byKey(const ValueKey('fu-1h')));
      await t.pump();
      expect(find.byKey(const ValueKey('fu-chosen')), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('fu-note')), 'Call about the quote');
      expect(find.byKey(const ValueKey('fu-clear')), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('fu-tomorrow')));
      await t.tap(find.byKey(const ValueKey('fu-tomorrow')));
      await t.pump();
      expect(find.textContaining('Tomorrow 10:00 AM'), findsOneWidget);
      await t.ensureVisible(find.text('Save lead'));
      await t.tap(find.text('Save lead'));
      await t.pumpAndSettle();
      expect(s.emp.leads, hasLength(1));
      final l = s.emp.leads.single;
      expect(l.followUpMs, greaterThan(0));
      expect(l.followUpNote, 'Call about the quote');
      final tomorrow = DateTime.fromMillisecondsSinceEpoch(l.followUpMs);
      expect(tomorrow.hour, 10);
      expect(tomorrow.isAfter(DateTime.now()), isTrue);
      expect(find.byKey(ValueKey('followup-${l.id}')), findsOneWidget);
      expect(find.textContaining('Call about the quote'), findsWidgets);

      // make it overdue: it shows in the Follow-ups due filter and on the employee home count
      l.followUpMs = DateTime.now().subtract(const Duration(hours: 2)).millisecondsSinceEpoch;
      s.emp.upsertLead(l);
      await t.pump();
      expect(find.byKey(const ValueKey('filter-due')), findsOneWidget);
      expect(find.textContaining('Overdue since'), findsOneWidget);
      await _shot(t, 'leads-followup-overdue');

      // "Tomorrow" moves it, "Done" clears it
      await t.tap(find.byKey(ValueKey('followup-later-${l.id}')));
      await t.pump();
      expect(s.emp.leads.single.followUpMs, greaterThan(DateTime.now().millisecondsSinceEpoch));
      expect(find.byKey(const ValueKey('filter-due')), findsNothing);
      await t.tap(find.byKey(ValueKey('followup-done-${l.id}')));
      await t.pump();
      expect(s.emp.leads.single.followUpMs, 0);
      expect(find.byKey(ValueKey('followup-${l.id}')), findsNothing);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    });
  });

  // ---------------------------------------------------------------- project status
  group('project status', () {
    test('steps, progress and the days each step was finished', () {
      final p = ProjectInfo.fromJson({
        'id': 'l1', 'name': 'Ravi', 'kwp': 5, 'done': 3, 'updatedMs': 3000, 'note': 'Design approved',
        'log': [
          {'done': 3, 'ms': 3000, 'note': 'Design approved'},
          {'done': 1, 'ms': 1000, 'note': ''},
        ],
      });
      expect(p.total, 8);
      expect(p.fraction, closeTo(3 / 8, 1e-9));
      expect(p.current!.title, 'Material dispatch');
      expect(p.complete, isFalse);
      expect(p.finishedMs(0), 1000); // order confirmed at the first change
      expect(p.finishedMs(1), 3000); // survey and design were closed by the later change
      expect(p.finishedMs(2), 3000);
      expect(p.finishedMs(3), 0); // not done yet
      expect(ProjectInfo.fromJson({'id': 'z', 'done': 99}).complete, isTrue);
      expect(ProjectInfo.fromJson({'id': 'z', 'done': -4}).done, 0);
    });

    test('the WhatsApp update says what is done and what is next', () {
      expect(projectUpdateText(customer: 'Ravi', done: 3, note: 'Dispatch on Monday', sender: 'Veera'), allOf(contains('Dear Ravi'), contains('Done: Design and approval'), contains('Next: Material dispatch (step 4 of 8)'), contains('Dispatch on Monday'), contains('- Veera')));
      expect(projectUpdateText(customer: 'Ravi', done: 8), contains('All 8 steps are complete'));
      expect(projectUpdateText(customer: 'Ravi', done: 0), contains('Next: Order confirmed'));
    });

    testWidgets('a customer sees the steps, the current one, the note and the contact; it works offline too', (t) async {
      final s = await _signedIn(t, UserRole.customer, home: const SizedBox());
      s.projectsOwner = s.loginMobile;
      s.projects = [
        ProjectInfo.fromJson({
          'id': 'l1', 'name': 'Ravi Kumar', 'address': 'Kukatpally', 'kwp': 5, 'done': 3, 'updatedMs': DateTime(2026, 12, 29).millisecondsSinceEpoch,
          'note': 'Our engineer visits on Friday morning', 'ownerName': 'Veera Prasad', 'ownerMobile': '9533334645', 'ownerDesignation': 'Sales Manager',
          'log': [
            {'done': 1, 'ms': DateTime(2026, 12, 10).millisecondsSinceEpoch},
            {'done': 3, 'ms': DateTime(2026, 12, 29).millisecondsSinceEpoch},
          ],
        }),
      ];
      await t.pumpWidget(_Host(s, home: Scaffold(body: CustomerProjectPage(state: s))));
      await t.pump(const Duration(milliseconds: 400));
      expect(t.takeException(), isNull);
      expect(find.text('My solar project'), findsOneWidget);
      expect(find.byKey(const ValueKey('project-count')), findsOneWidget);
      expect(find.text('3/8 steps done'), findsOneWidget);
      expect(find.byKey(const ValueKey('step-done-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('step-done-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('step-now-3')), findsOneWidget);
      expect(find.byKey(const ValueKey('step-todo-4')), findsOneWidget);
      expect(find.text('Material dispatch'), findsOneWidget);
      expect(find.text('Done · 10 Dec 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('project-note')), findsOneWidget);
      expect(find.text('Our engineer visits on Friday morning'), findsOneWidget);
      expect(find.text('Veera Prasad'), findsOneWidget);
      expect(find.byKey(const ValueKey('project-call')), findsOneWidget);
      await _shot(t, 'customer-project');
      await t.pumpWidget(const SizedBox());
      s.dispose();
    });

    testWidgets('a customer with no project yet sees a friendly message, and another customer on the same phone sees nothing of it', (t) async {
      final s = await _signedIn(t, UserRole.customer, home: const SizedBox());
      await t.pumpWidget(_Host(s, home: Scaffold(body: CustomerProjectPage(state: s))));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('project-empty')), findsOneWidget);
      s.projects = [ProjectInfo(id: 'x', done: 2)];
      s.projectsOwner = '9999999999'; // saved for somebody else
      expect(s.myProjects, isEmpty);
      s.projectsOwner = s.loginMobile;
      expect(s.myProjects, hasLength(1));
      await t.pumpWidget(const SizedBox());
      s.dispose();
    });

    testWidgets('the customer bar has a Project tab, and an employee does not', (t) async {
      final c = await _signedIn(t, UserRole.customer);
      expect(c.visibleTabs, [0, 5, 2, 4]);
      expect(find.text('Project'), findsWidgets);
      c.setTab(5);
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('My solar project'), findsOneWidget);
      await _shot(t, 'customer-project-tab');
      await t.pumpWidget(const SizedBox());
      c.dispose();
      final e = await _signedIn(t, UserRole.employee);
      expect(e.visibleTabs, [0, 3, 1, 2, 4]);
      e.setTab(5);
      expect(e.tab, isNot(5)); // an employee follows projects from the Leads page
      await t.pumpWidget(const SizedBox());
      e.dispose();
    });

    testWidgets('staff move a Won lead through the steps; becoming Won starts it at Order confirmed', (t) async {
      final s = await _signedIn(t, UserRole.employee, home: const SizedBox());
      s.emp.upsertLead(_lead('w1', stage: 'Won', name: 'Sita Devi', mobile: '9811111111'));
      await t.pumpWidget(_Host(s, home: LeadsPage(state: s)));
      await t.pump();
      expect(find.byKey(const ValueKey('project-w1')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('project-w1')));
      await t.pumpAndSettle();
      expect(find.text('Project status'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('project-step-2'))); // Design and approval done, with the two above it
      await t.pump();
      await t.enterText(find.byKey(const ValueKey('project-note-field')), 'Design is approved');
      await _shot(t, 'project-staff-sheet');
      await t.ensureVisible(find.byKey(const ValueKey('project-save')));
      await t.tap(find.byKey(const ValueKey('project-save')));
      await t.pumpAndSettle();
      final l = s.emp.leads.single;
      expect(l.projectDone, 3);
      expect(l.projectNote, 'Design is approved');
      expect(l.projectLog.last.done, 3);
      expect(l.projectUpdatedMs, greaterThan(0));
      expect(find.textContaining('Project: 3/8 steps done'), findsOneWidget);
      expect(find.textContaining('next: Material dispatch'), findsOneWidget);
      // tapping the last done step takes it back
      await t.tap(find.byKey(const ValueKey('project-w1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('project-step-2')));
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('project-save')));
      await t.tap(find.byKey(const ValueKey('project-save')));
      await t.pumpAndSettle();
      expect(s.emp.leads.single.projectDone, 2);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    });
  });

  // ---------------------------------------------------------------- WhatsApp share
  group('WhatsApp share', () {
    test('the message carries the customer, the kind of file, the size, the place and the number', () {
      final q = Quotation.build(QuotationInput(
          quoteNumber: 'GS/2026/0042', customerName: 'Ravi Kumar', sitePlace: 'Kukatpally', panelCount: 10, panelWp: 540, preparedBy: 'Veera Prasad', preparedByMobile: '9533334645'));
      final p = whatsAppMessage(q, proposal: true);
      expect(p, allOf(contains('Dear Ravi Kumar'), contains('proposal'), contains('5.4 kW'), contains('Kukatpally'), contains('GS/2026/0042'), contains('Veera Prasad, 9533334645')));
      final d = whatsAppMessage(q, proposal: false);
      expect(d, contains('DPR (detailed quotation)'));
      expect(d, isNot(contains('proposal for')));
    });

    Future<AppState> open(WidgetTester t, {bool short = false}) async {
      final s = await _signedIn(t, UserRole.employee, home: const SizedBox());
      await t.pumpWidget(_Host(s, home: Builder(builder: (context) => Scaffold(body: Center(child: FilledButton(onPressed: () => showQuotationSheet(context, s, QuotationInput(customerName: 'Ravi Kumar', customerMobile: '9876543210', sitePlace: 'Kukatpally'), short: short), child: const Text('open')))))));
      await t.pump();
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return s;
    }

    testWidgets('it asks Proposal or DPR, then shares the one chosen', (t) async {
      final calls = <bool>[];
      final saved = whatsAppSharer;
      whatsAppSharer = (q, {required proposal}) async {
        calls.add(proposal);
        return const WhatsAppShareResult('');
      };
      addTearDown(() => whatsAppSharer = saved);
      final s = await open(t);
      await t.ensureVisible(find.byKey(const ValueKey('quote-whatsapp')));
      await t.tap(find.byKey(const ValueKey('quote-whatsapp')));
      await t.pumpAndSettle();
      expect(find.text('What do you want to send?'), findsOneWidget);
      expect(find.byKey(const ValueKey('wa-proposal')), findsOneWidget);
      expect(find.byKey(const ValueKey('wa-dpr')), findsOneWidget);
      await _shot(t, 'whatsapp-choose');
      await t.tap(find.byKey(const ValueKey('wa-dpr')));
      await t.pumpAndSettle();
      expect(calls, [false]);
      expect(find.textContaining('The DPR is ready'), findsOneWidget);
      expect(s.emp.quotes, hasLength(1));

      await t.ensureVisible(find.byKey(const ValueKey('quote-whatsapp')));
      await t.tap(find.byKey(const ValueKey('quote-whatsapp')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('wa-proposal')));
      await t.pumpAndSettle();
      expect(calls, [false, true]);
      expect(find.textContaining('The Proposal is ready'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    });

    testWidgets('closing the question sends nothing, and a missing customer name stops before asking', (t) async {
      var sent = 0;
      final saved = whatsAppSharer;
      whatsAppSharer = (q, {required proposal}) async {
        sent++;
        return const WhatsAppShareResult('');
      };
      addTearDown(() => whatsAppSharer = saved);
      final s = await open(t, short: true);
      await t.ensureVisible(find.byKey(const ValueKey('quote-whatsapp')));
      await t.tap(find.byKey(const ValueKey('quote-whatsapp')));
      await t.pumpAndSettle();
      expect(find.text('Suggested'), findsOneWidget); // the Quick Estimator suggests the Proposal
      await t.tap(find.byIcon(Icons.close).last);
      await t.pumpAndSettle();
      expect(sent, 0);
      expect(s.emp.quotes, isEmpty);
      await t.enterText(find.widgetWithText(TextField, 'Ravi Kumar'), '');
      await t.ensureVisible(find.byKey(const ValueKey('quote-whatsapp')));
      await t.tap(find.byKey(const ValueKey('quote-whatsapp')));
      await t.pumpAndSettle();
      expect(find.text('Enter the customer name.'), findsOneWidget);
      expect(find.text('What do you want to send?'), findsNothing);
      await t.pumpWidget(const SizedBox());
      s.dispose();
    });
  });
}
