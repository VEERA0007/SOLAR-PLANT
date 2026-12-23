import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_plant/core/connection_category.dart';
import 'package:solar_plant/core/emp_data.dart';
import 'package:solar_plant/core/leave_rules.dart';

/// Leave rules: casual leave carries forward through the year, sick leave does not, earned leave comes
/// from the hours worked outside 9 AM - 6 PM; plus the calendar marks and the tour bill rate.

LeaveReq _leave(String type, String from, [String? to, String status = 'Approved']) =>
    LeaveReq(id: '$type$from', type: type, from: from, to: to ?? from, reason: 'x', status: status, createdMs: 1);

Attendance _session(DateTime inAt, DateTime outAt) =>
    Attendance(id: '${inAt.millisecondsSinceEpoch}', day: dayKey(inAt), inMs: inAt.millisecondsSinceEpoch, outMs: outAt.millisecondsSinceEpoch, inOffice: true, distanceM: 5, lat: 17.4, lng: 78.4);

Future<EmpData> _emp() async {
  SharedPreferences.setMockInitialValues({});
  final e = EmpData();
  e.load(await SharedPreferences.getInstance());
  return e;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('overtime', () {
    test('a normal 9 to 6 day has none', () {
      expect(overtimeOf(_session(DateTime(2026, 12, 9, 9), DateTime(2026, 12, 9, 18))), Duration.zero);
    });
    test('hours after 6 PM and before 9 AM count', () {
      expect(overtimeOf(_session(DateTime(2026, 12, 9, 9), DateTime(2026, 12, 9, 20, 30))), const Duration(hours: 2, minutes: 30));
      expect(overtimeOf(_session(DateTime(2026, 12, 9, 7, 30), DateTime(2026, 12, 9, 18))), const Duration(hours: 1, minutes: 30));
    });
    test('a session still open adds nothing', () {
      final a = Attendance(id: 'o', day: '2026-12-09', inMs: DateTime(2026, 12, 9, 9).millisecondsSinceEpoch, inOffice: true, distanceM: 1, lat: 1, lng: 1);
      expect(overtimeOf(a), Duration.zero);
    });
    test('24 hours of extra work make one earned leave', () async {
      final e = await _emp();
      // 8 working days of 3 extra hours = 24 h
      for (var d = 1; d <= 8; d++) {
        e.addAttendance(_session(DateTime(2026, 12, d, 9), DateTime(2026, 12, d, 21)));
      }
      var b = leaveBalance(e, DateTime(2026, 12, 11));
      expect(b.overtime, 24);
      expect(b.earnedDays, 1);
      // using that day takes it away again
      e.addLeave(_leave('Earned leave', '2026-12-12'));
      b = leaveBalance(e, DateTime(2026, 12, 11));
      expect(b.earnedDays, 0);
    });
    test('23 hours are not enough yet and the balance says how many more are needed', () async {
      final e = await _emp();
      for (var d = 1; d <= 7; d++) {
        e.addAttendance(_session(DateTime(2026, 12, d, 9), DateTime(2026, 12, d, 21))); // 3 extra hours each
      }
      e.addAttendance(_session(DateTime(2026, 12, 8, 9), DateTime(2026, 12, 8, 20))); // 2 more
      final b = leaveBalance(e, DateTime(2026, 12, 11));
      expect(b.earnedDays, 0);
      expect(b.toNextEarned, closeTo(1, .01));
      expect(checkLeave(e, type: 'Earned leave', from: DateTime(2026, 12, 12), to: DateTime(2026, 12, 12), now: DateTime(2026, 12, 11)), contains('Earned leave'));
    });
  });

  group('casual and sick leave', () {
    test('casual leave: one a month, unused days carry forward, and it starts again in January', () async {
      final e = await _emp();
      expect(leaveBalance(e, DateTime(2026, 1, 15)).casualLeft, 1);
      expect(leaveBalance(e, DateTime(2026, 6, 15)).casualLeft, 6); // nothing used in Jan-Jun
      expect(leaveBalance(e, DateTime(2026, 12, 15)).casualLeft, 12);
      e.addLeave(_leave('Casual leave', '2026-03-10', '2026-03-11'));
      expect(leaveBalance(e, DateTime(2026, 3, 20)).casualLeft, 1); // 3 added, 2 used
      expect(leaveBalance(e, DateTime(2026, 12, 20)).casualLeft, 10);
      // a new year starts at one in January
      expect(leaveBalance(e, DateTime(2027, 1, 5)).casualLeft, 1);
    });
    test('casual leave cannot be taken ahead of what has been added', () async {
      final e = await _emp();
      // 2 days in January is one more than January has
      expect(checkLeave(e, type: 'Casual leave', from: DateTime(2026, 1, 20), to: DateTime(2026, 1, 21)), contains('Casual leave'));
      // the same 2 days in February are fine: January carried forward
      expect(checkLeave(e, type: 'Casual leave', from: DateTime(2026, 2, 10), to: DateTime(2026, 2, 11)), isNull);
      // 13 days is beyond a whole year
      expect(checkLeave(e, type: 'Casual leave', from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 13)), contains('Casual leave'));
    });
    test('pending requests hold the balance but rejected ones give it back', () async {
      final e = await _emp();
      e.addLeave(_leave('Casual leave', '2026-01-05', null, 'Pending'));
      expect(checkLeave(e, type: 'Casual leave', from: DateTime(2026, 1, 20), to: DateTime(2026, 1, 20)), isNotNull);
      e.leaves.first.status = 'Rejected';
      expect(checkLeave(e, type: 'Casual leave', from: DateTime(2026, 1, 20), to: DateTime(2026, 1, 20)), isNull);
    });
    test('sick leave: one a month and it does not carry forward', () async {
      final e = await _emp();
      expect(checkLeave(e, type: 'Sick leave', from: DateTime(2026, 5, 4), to: DateTime(2026, 5, 4)), isNull);
      expect(checkLeave(e, type: 'Sick leave', from: DateTime(2026, 5, 4), to: DateTime(2026, 5, 5)), contains('Sick leave'));
      e.addLeave(_leave('Sick leave', '2026-05-04'));
      expect(checkLeave(e, type: 'Sick leave', from: DateTime(2026, 5, 20), to: DateTime(2026, 5, 20)), contains('Sick leave'));
      // the next month starts with a fresh day, and May's unused days never pile up
      expect(checkLeave(e, type: 'Sick leave', from: DateTime(2026, 6, 2), to: DateTime(2026, 6, 2)), isNull);
      expect(leaveBalance(e, DateTime(2026, 6, 3)).sickLeft, 1);
      expect(leaveBalance(e, DateTime(2026, 5, 9)).sickLeft, 0);
    });
    test('half day and loss of pay have no limit, but a day cannot have two leaves', () async {
      final e = await _emp();
      expect(checkLeave(e, type: 'Half day', from: DateTime(2026, 2, 3), to: DateTime(2026, 2, 3)), isNull);
      expect(checkLeave(e, type: 'Loss of pay', from: DateTime(2026, 2, 3), to: DateTime(2026, 2, 9)), isNull);
      e.addLeave(_leave('Half day', '2026-02-03'));
      expect(checkLeave(e, type: 'Loss of pay', from: DateTime(2026, 2, 3), to: DateTime(2026, 2, 4)), contains('already have'));
      expect(leaveUnits(e.leaves.first), 0.5);
    });
  });

  group('calendar marks', () {
    test('present, absent, leave kinds, half day, loss of pay and the weekly off', () async {
      final e = await _emp();
      // Dec 2026: the 1st is a Tuesday, the 6th a Sunday
      e.addAttendance(_session(DateTime(2026, 12, 1, 9), DateTime(2026, 12, 1, 18)));
      e.addAttendance(_session(DateTime(2026, 12, 2, 9), DateTime(2026, 12, 2, 18)));
      e.addLeave(_leave('Casual leave', '2026-12-03'));
      e.addLeave(_leave('Sick leave', '2026-12-04'));
      e.addLeave(_leave('Half day', '2026-12-07'));
      e.addLeave(_leave('Loss of pay', '2026-12-08'));
      e.addLeave(_leave('Earned leave', '2026-12-09', null, 'Pending'));
      final m = monthSummary(e, 2026, 12, DateTime(2026, 12, 11, 12));
      expect(m.days[1]!.kind, DayKind.present);
      expect(m.days[2]!.kind, DayKind.present);
      expect(m.days[3]!.kind, DayKind.casual);
      expect(m.days[4]!.kind, DayKind.sick);
      expect(m.days[5]!.kind, DayKind.absent); // Saturday, no punch, no leave
      expect(m.days[6]!.kind, DayKind.off);
      expect(m.days[7]!.kind, DayKind.half);
      expect(m.days[8]!.kind, DayKind.lop);
      expect(m.days[9]!.kind, DayKind.earned);
      expect(m.days[9]!.pending, isTrue);
      expect(m.days[10]!.kind, DayKind.absent); // Thursday
      expect(m.days[11]!.kind, DayKind.none); // today is not over
      expect(m.days[12]!.kind, DayKind.none); // the future
      expect(m.count(DayKind.present), 2);
      expect(m.count(DayKind.absent), 2);
    });
    test('a phone with no punches yet shows no absences', () async {
      final e = await _emp();
      final m = monthSummary(e, 2026, 12, DateTime(2026, 12, 11));
      expect(m.count(DayKind.absent), 0);
    });
    test('days before the first punch are not absent', () async {
      final e = await _emp();
      e.addAttendance(_session(DateTime(2026, 12, 8, 9), DateTime(2026, 12, 8, 18)));
      final m = monthSummary(e, 2026, 12, DateTime(2026, 12, 11));
      expect(m.days[2]!.kind, DayKind.none);
      expect(m.days[9]!.kind, DayKind.absent);
    });
  });

  group('tour bill', () {
    test('default rate is 3 rupees a km and the amount follows the distance', () {
      expect(kTourRatePerKm, 3);
      expect(tourAmount(40), 120);
      expect(tourAmount(12.5), 37.5);
      expect(tourAmount(0), 0);
    });
    test('proofs stay on the phone, only the count goes to the server', () {
      final t = TourBill(id: 't', date: '2026-12-09', site: 'A', category: 'Travel / fuel', km: 10, amount: 30, proofs: ['a.jpg', 'b.jpg']);
      expect(t.pushJson()['proofs'], 2);
      expect(t.pushJson().containsKey('decidedBy'), isFalse);
      final back = TourBill.fromJson(t.toJson());
      expect(back.proofs, ['a.jpg', 'b.jpg']);
      // the server copy only knows the count
      final fromServer = TourBill.fromJson({'id': 't', 'km': 10, 'amount': 30, 'proofs': 2, 'rate': 3});
      expect(fromServer.proofs, isEmpty);
      expect(fromServer.proofTotal, 2);
    });
  });

  group('connection category', () {
    test('portal wording maps to the four categories', () {
      expect(connectionCategoryFrom('Domestic'), 'residential');
      expect(connectionCategoryFrom('LT-I (A) Domestic'), 'residential');
      expect(connectionCategoryFrom('Non-Domestic'), 'commercial');
      expect(connectionCategoryFrom('LT - II Commercial'), 'commercial');
      expect(connectionCategoryFrom('Industry (LT)'), 'industrial');
      expect(connectionCategoryFrom('Agricultural pumpset'), 'agricultural');
      expect(connectionCategoryFrom(''), isNull);
      expect(connectionCategoryFrom('HT'), isNull);
    });
    test('tariff follows the category and only residential gets the subsidy', () {
      expect(tariffCategoryOf('residential'), 'domestic');
      expect(tariffCategoryOf('commercial'), 'commercial');
      expect(tariffCategoryOf('industrial'), 'industrial');
      expect(subsidyAllowedFor('residential'), isTrue);
      for (final c in ['commercial', 'industrial', 'agricultural']) {
        expect(subsidyAllowedFor(c), isFalse);
      }
    });
  });
}
