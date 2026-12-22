import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/accounts.dart';
import 'package:solar_plant/core/emp_data.dart';
import 'package:solar_plant/core/server_client.dart';
import 'package:solar_plant/core/store.dart';
import 'package:solar_plant/core/veera.dart';
import 'package:solar_plant/core/veera_chat.dart';
import 'package:solar_plant/ui/theme.dart';
import 'package:solar_plant/ui/veera_ball.dart';

/// Veera: built-in answers, the staff and customer assistants kept apart, the optional real AI, and the floating ball.

VeeraReply _ask(String q, VeeraRole role, {bool manager = false, VeeraFacts facts = const {}}) => VeeraBrain.answer(q, role: role, manager: manager, facts: facts);

Future<AppState> _signedIn(UserRole role, {Map<String, Object>? prefs}) async {
  SharedPreferences.setMockInitialValues(prefs ?? {});
  final s = AppState();
  await s.load();
  s.login(kAccounts.firstWhere((a) => a.role == role));
  return s;
}

/// A server whose Veera route answers like the real one (or does not).
class _Veera {
  final List<Map<String, dynamic>> asked = [];
  int status = 200;
  String code = '';
  String role = 'employee';
  String reply = 'The real AI says hello.';

  ServerClient get client => ServerClient(
        baseUrl: () => 'http://laptop.test',
        token: ({bool force = false}) async => 'token',
        client: MockClient((req) async {
          asked.add(jsonDecode(req.body) as Map<String, dynamic>);
          if (status != 200) return http.Response(jsonEncode({'ok': false, 'error': code, 'message': 'no'}), status);
          return http.Response(jsonEncode({'ok': true, 'reply': reply, 'role': role, 'source': 'ai'}), 200);
        }),
      );
}

VeeraChat _chat(VeeraRole role, {ServerClient? server, VeeraFacts facts = const {}, bool manager = false, SharedPreferences? prefs}) =>
    VeeraChat(role: role, prefs: prefs, isManager: () => manager, facts: () => facts, aiServer: () => server);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('built-in answers', () {
    test('staff questions get staff answers', () {
      expect(_ask('How do I check in?', VeeraRole.employee).text, contains('Check in'));
      expect(_ask('how many leaves do I have', VeeraRole.employee).text, contains('Casual leave: 1 day is added every month'));
      expect(_ask('tour bill rate', VeeraRole.employee).text, contains('Rs 3'));
      expect(_ask('where do I upload the aadhaar', VeeraRole.employee).text, contains('Documents'));
      expect(_ask('add a lead', VeeraRole.employee).text, contains('tap + to add one'));
      expect(_ask('what is overtime', VeeraRole.employee).text, contains('24 hours'));
      expect(_ask('what is my salary', VeeraRole.employee).text, contains('only with the office admin'));
    });

    test('a question about the person\'s own data is answered from that data, a "how do I" from the guide', () {
      const facts = {'leaves': 'Casual leave left: 2.', 'docs': '2 of your 5 open leads still need documents: Ravi (3/9).'};
      final status = _ask('how many leaves are left', VeeraRole.employee, facts: facts);
      expect(status.text, 'Casual leave left: 2.');
      expect(status.settled, isTrue);
      final how = _ask('how do I apply leave', VeeraRole.employee, facts: facts);
      expect(how.text, contains('New request'));
      expect(how.settled, isFalse);
      expect(_ask('which leads need documents', VeeraRole.employee, facts: facts).text, contains('Ravi (3/9)'));
    });

    test('customers get customer answers and are turned away from staff matters', () {
      expect(_ask('what subsidy will I get', VeeraRole.customer).text, contains('Rs 78,000'));
      expect(_ask('how do I clean my panels', VeeraRole.customer).text, contains('plain water'));
      expect(_ask('my inverter is not working', VeeraRole.customer).text, contains('Gensolar office'));
      for (final q in ['how do I apply leave', 'check in attendance', 'show my salary', 'approve a tour bill', 'add a lead']) {
        final c = _ask(q, VeeraRole.customer);
        expect(c.text, contains('for Gensolar staff'), reason: q);
        expect(c.text, isNot(contains('Tap Check in')), reason: q);
        expect(c.text, isNot(equals(_ask(q, VeeraRole.employee).text)), reason: q);
      }
    });

    test('staff never get the customer wording, and only managers get manager topics', () {
      final staffSubsidy = _ask('subsidy', VeeraRole.employee).text;
      final custSubsidy = _ask('subsidy', VeeraRole.customer).text;
      expect(staffSubsidy, contains('Tell the customer'));
      expect(custSubsidy, isNot(contains('Tell the customer')));
      expect(_ask('approvals', VeeraRole.employee).text, isNot(contains('It lists the leaves and tour bills of your team')));
      expect(_ask('approvals', VeeraRole.employee, manager: true).text, contains('It lists the leaves and tour bills of your team'));
      expect(_ask('shared plants', VeeraRole.employee).text, isNot(contains('shared among managers')));
      expect(_ask('shared plants', VeeraRole.employee, manager: true).text, contains('shared among managers'));
    });

    test('greetings, thanks and help; an unknown question gets a gentle fallback', () {
      expect(_ask('hi', VeeraRole.employee, facts: {'name': 'Veera'}).text, startsWith('Hi, Veera!'));
      expect(_ask('hindi language', VeeraRole.customer).text, contains('language'));
      expect(_ask('thank you', VeeraRole.customer).text, contains('welcome'));
      expect(_ask('help me add a lead', VeeraRole.employee).text, contains('tap + to add one'));
      final help = _ask('what can you do', VeeraRole.customer);
      expect(help.text, contains('estimator'));
      expect(help.chips, isNotEmpty);
      expect(_ask('zzz qqq', VeeraRole.employee).text, contains('not sure'));
      expect(_ask('', VeeraRole.customer).text, startsWith('Hi'));
    });
  });

  group('facts from the phone', () {
    test('an employee hears where they stand: attendance, leaves, leads and documents', () async {
      final s = await _signedIn(UserRole.employee);
      final now = DateTime.now();
      s.emp.addAttendance(Attendance(id: 'a1', day: dayKey(now), inMs: now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch, inOffice: true, distanceM: 5, lat: 17.4, lng: 78.4));
      s.emp.leads.add(Lead(id: 'l1', name: 'Ravi', mobile: '9000000001', address: 'Hyd', state: 'Telangana', kwp: 3, createdMs: 1, updatedMs: 1));
      s.emp.leads.add(Lead(id: 'l2', name: 'Sita', mobile: '9000000002', address: 'Hyd', state: 'Telangana', kwp: 3, createdMs: 1, updatedMs: 1, stage: 'Won'));
      final f = veeraFactsOf(s);
      expect(f['attendance'], startsWith('You are checked in since'));
      expect(f['leaves'], contains('Casual leave left:'));
      expect(f['leads'], 'You have 1 open lead (1 won, 0 lost).');
      expect(f['docs'], contains('1 of your 1 open lead still needs documents: Ravi (0/'));
      expect(f['quotes'], 'You made 0 quotations this month.');
      expect(f['plants'], startsWith('No inverter plant is added'));
      expect(f.containsKey('generation'), isFalse); // customer wording is not even prepared for staff
    });

    test('a customer hears about their own plant only', () async {
      final s = await _signedIn(UserRole.customer);
      final f = veeraFactsOf(s);
      expect(f['generation'], startsWith('No inverter is connected yet'));
      expect(f.containsKey('attendance'), isFalse);
      expect(f.containsKey('leaves'), isFalse);
      expect(f.containsKey('leads'), isFalse);
    });
  });

  group('the chat', () {
    test('without the AI the built-in answer is given and the server is never asked', () async {
      final srv = _Veera();
      final chat = _chat(VeeraRole.employee);
      await chat.ask('how do I check in');
      expect(chat.messages.map((m) => m.fromUser), [true, false]);
      expect(chat.messages.last.source, 'app');
      expect(srv.asked, isEmpty);
      expect(chat.chips, isNotEmpty);
    });

    test('with the AI on, an open question goes to the laptop; the answer is shown as AI', () async {
      final srv = _Veera();
      final chat = _chat(VeeraRole.employee, server: srv.client);
      await chat.ask('hello there');
      await chat.ask('Why is my inverter plant showing a low reading in the afternoon?');
      expect(srv.asked.length, 1); // the greeting was answered on the phone
      expect(srv.asked.single['message'], contains('low reading'));
      expect(chat.messages.last.text, 'The real AI says hello.');
      expect(chat.messages.last.source, 'ai');
      expect((srv.asked.single['history'] as List).map((h) => (h as Map)['from']), ['user', 'veera']);
    });

    test('a question about the person\'s own figures is answered from the phone, even with the AI on', () async {
      final srv = _Veera();
      final chat = _chat(VeeraRole.employee, server: srv.client, facts: {'leaves': 'Casual leave left: 2.'});
      await chat.ask('how many leaves are left');
      expect(srv.asked, isEmpty);
      expect(chat.messages.last.text, 'Casual leave left: 2.');
    });

    test('an answer from the wrong assistant, a switched-off AI or no network all fall back to the built-in answer', () async {
      final srv = _Veera()..role = 'customer';
      final chat = _chat(VeeraRole.employee, server: srv.client);
      await chat.ask('Tell me about quotations and GST for a big factory');
      expect(chat.messages.last.source, 'app'); // the customer answer for a staff phone was thrown away
      expect(chat.messages.last.text, isNot('The real AI says hello.'));

      final off = _Veera()
        ..status = 503
        ..code = 'veera_ai_off';
      final c2 = _chat(VeeraRole.customer, server: off.client);
      await c2.ask('is my panel dusty?');
      expect(c2.messages.last.source, 'app');

      final c3 = _chat(VeeraRole.customer, server: ServerClient(baseUrl: () => '', token: ({bool force = false}) async => 't'));
      await c3.ask('is my panel dusty?');
      expect(c3.messages.last.source, 'app');
    });

    test('after the daily limit Veera stops asking the AI until tomorrow', () async {
      final srv = _Veera()
        ..status = 429
        ..code = 'veera_daily_limit';
      final chat = _chat(VeeraRole.customer, server: srv.client);
      await chat.ask('is my panel dusty?');
      await chat.ask('is my roof suitable for solar panels?');
      expect(srv.asked.length, 1);
      expect(chat.messages.last.source, 'app');
    });

    test('staff and customers have separate conversations; they are saved, and wiped at sign-out', () async {
      final emp = await _signedIn(UserRole.employee);
      await emp.veera.ask('how do I check in');
      expect(emp.veera.role, VeeraRole.employee);
      expect(emp.veera.messages.length, 2);
      final saved = (await SharedPreferences.getInstance());
      expect(saved.getString('veera_chat_employee'), isNotNull);
      expect(saved.getString('veera_chat_customer'), isNull);

      // the same phone later opened by a customer: a different chat, empty
      final cust = AppState();
      await cust.load();
      cust.login(kAccounts.firstWhere((a) => a.role == UserRole.customer));
      expect(cust.veera.role, VeeraRole.customer);
      expect(cust.veera.messages, isEmpty);
      await cust.veera.ask('what subsidy will I get');
      expect(cust.veera.messages.map((m) => m.text).join(' '), isNot(contains('Check in')));
      expect(saved.getString('veera_chat_customer'), isNotNull);

      // a new chat object for the staff role finds the saved conversation
      final again = _chat(VeeraRole.employee, prefs: saved);
      expect(again.messages.length, 2);

      await VeeraChat.wipeSaved(saved);
      expect(saved.getString('veera_chat_employee'), isNull);
      expect(saved.getString('veera_chat_customer'), isNull);
    });
  });

  group('the floating ball', () {
    Future<void> show(WidgetTester t, AppState s) async {
      t.view.physicalSize = const Size(412, 915);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: buildTheme(false), home: Scaffold(body: VeeraOverlay(state: s, child: const Center(child: Text('the page'))))));
      await t.pump();
    }

    testWidgets('tap opens the staff helper; a question is answered; the customer helper is a different one', (t) async {
      final s = await t.runAsync(() => _signedIn(UserRole.employee)) as AppState;
      await show(t, s);
      expect(find.text('the page'), findsOneWidget);
      expect(find.byKey(const ValueKey('veera-ball')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('veera-ball')));
      await t.pumpAndSettle();
      expect(find.text('Staff helper'), findsOneWidget);
      expect(find.textContaining('attendance, leaves, tour bills'), findsOneWidget);
      expect(find.text('Leave balance'), findsOneWidget);

      await t.enterText(find.byKey(const ValueKey('veera-input')), 'what is overtime');
      await t.tap(find.byKey(const ValueKey('veera-send')));
      await t.pumpAndSettle();
      expect(find.text('what is overtime'), findsOneWidget);
      expect(find.textContaining('Every 24 hours of extra work'), findsOneWidget);

      await t.tap(find.byTooltip('Clear the chat'));
      await t.pumpAndSettle();
      expect(find.textContaining('Every 24 hours of extra work'), findsNothing);
    });

    testWidgets('a customer sees the customer helper and its own suggestions', (t) async {
      final s = await t.runAsync(() => _signedIn(UserRole.customer)) as AppState;
      await show(t, s);
      await t.tap(find.byKey(const ValueKey('veera-ball')));
      await t.pumpAndSettle();
      expect(find.text('Customer helper'), findsOneWidget);
      expect(find.textContaining('the estimator, the subsidy'), findsOneWidget);
      expect(find.text('Subsidy'), findsOneWidget);
      expect(find.text('Leave balance'), findsNothing);
      await t.tap(find.text('Subsidy'));
      await t.pumpAndSettle();
      expect(find.textContaining('Rs 78,000'), findsOneWidget);
    });

    testWidgets('the ball can be dragged to the other edge and stays there', (t) async {
      final s = await t.runAsync(() => _signedIn(UserRole.employee)) as AppState;
      await show(t, s);
      expect(s.veeraLeft, isFalse);
      final before = t.getCenter(find.byKey(const ValueKey('veera-ball')));
      await t.drag(find.byKey(const ValueKey('veera-ball')), const Offset(-360, -200));
      await t.pump();
      final after = t.getCenter(find.byKey(const ValueKey('veera-ball')));
      expect(s.veeraLeft, isTrue);
      expect(after.dx, lessThan(before.dx - 200));
      expect(after.dy, lessThan(before.dy));
      final prefs = await t.runAsync(SharedPreferences.getInstance) as SharedPreferences;
      expect(prefs.getString('veera_pos'), startsWith('L,'));
    });
  });
}
