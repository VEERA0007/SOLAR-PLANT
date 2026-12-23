import 'dart:math' as math;
import 'emp_data.dart';

/// Office hours. Time worked outside this window is what earns Earned leave.
const int kWorkStartHour = 9;
const int kWorkEndHour = 18;

/// 24 hours of extra work make one day of Earned leave.
const double kEarnedLeaveHours = 24;

/// Casual leave: one day is added at the start of every month, unused days carry forward to the
/// next month, and the balance starts again at one in January.
const int kCasualPerMonth = 1;

/// Sick leave: one day for each month, never carried forward.
const int kSickPerMonth = 1;

/// Default tour bill rate, rupees per kilometre.
const double kTourRatePerKm = 3;

const List<String> kLeaveTypes = ['Casual leave', 'Sick leave', 'Earned leave', 'Half day', 'Loss of pay'];

const List<String> _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// A leave that still counts against the balance: waiting for a decision or approved.
bool leaveHolds(LeaveReq l) => l.status == 'Approved' || l.status == 'Pending';

/// Every calendar day a request covers (a half day covers only its first date).
List<DateTime> leaveDates(LeaveReq l) => datesBetween(l.from, l.to, single: l.type == 'Half day');

List<DateTime> datesBetween(String from, String to, {bool single = false}) {
  final a = DateTime.tryParse(from);
  final b = DateTime.tryParse(to);
  if (a == null) return [];
  var d = DateTime(a.year, a.month, a.day);
  if (single || b == null) return [d];
  final end = DateTime(b.year, b.month, b.day);
  final out = <DateTime>[];
  while (!d.isAfter(end) && out.length < 366) {
    out.add(d);
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return out.isEmpty ? [DateTime(a.year, a.month, a.day)] : out;
}

/// Days a request takes off the balance (a half day is half a day).
double leaveUnits(LeaveReq l) => leaveDates(l).length * (l.type == 'Half day' ? 0.5 : 1.0);

/// The part of one finished session that lies outside office hours (before 9 AM or after 6 PM).
Duration overtimeOf(Attendance a) {
  final out = a.outMs;
  if (out == null || out <= a.inMs) return Duration.zero;
  final start = DateTime.fromMillisecondsSinceEpoch(a.inMs);
  final end = DateTime.fromMillisecondsSinceEpoch(out);
  var inside = 0;
  var d = DateTime(start.year, start.month, start.day);
  while (!d.isAfter(end)) {
    final ws = DateTime(d.year, d.month, d.day, kWorkStartHour).millisecondsSinceEpoch;
    final we = DateTime(d.year, d.month, d.day, kWorkEndHour).millisecondsSinceEpoch;
    final s = math.max(ws, a.inMs);
    final e = math.min(we, out);
    if (e > s) inside += e - s;
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return Duration(milliseconds: (out - a.inMs) - inside);
}

/// All the extra hours worked, over every finished session.
double overtimeHours(Iterable<Attendance> sessions) => sessions.fold<double>(0, (t, a) => t + overtimeOf(a).inMinutes / 60);

class LeaveBalance {
  final int year, month;
  final double casualAccrued, casualUsed;
  final double sickUsed;
  final double overtime;
  final double earnedUsed;
  const LeaveBalance({
    required this.year,
    required this.month,
    required this.casualAccrued,
    required this.casualUsed,
    required this.sickUsed,
    required this.overtime,
    required this.earnedUsed,
  });

  double get casualLeft => math.max(0, casualAccrued - casualUsed);
  double get sickLeft => math.max(0, kSickPerMonth - sickUsed);

  /// Extra hours not yet used up by approved or waiting Earned leave.
  double get earnedHoursLeft => math.max(0, overtime - earnedUsed * kEarnedLeaveHours);
  int get earnedDays => (earnedHoursLeft / kEarnedLeaveHours).floor();

  /// Hours of extra work still needed for the next Earned leave day.
  double get toNextEarned => kEarnedLeaveHours - (earnedHoursLeft % kEarnedLeaveHours);
}

/// Leave balances for the month of [now], worked out from the saved requests and attendance.
LeaveBalance leaveBalance(EmpData emp, DateTime now) {
  var casualUsed = 0.0;
  var sickUsed = 0.0;
  var earnedUsed = 0.0;
  for (final l in emp.leaves.where(leaveHolds)) {
    final u = l.type == 'Half day' ? 0.5 : 1.0;
    for (final d in leaveDates(l)) {
      if (l.type == 'Casual leave' && d.year == now.year && d.month <= now.month) casualUsed += u;
      if (l.type == 'Sick leave' && d.year == now.year && d.month == now.month) sickUsed += u;
      if (l.type == 'Earned leave') earnedUsed += u;
    }
  }
  return LeaveBalance(
    year: now.year,
    month: now.month,
    casualAccrued: (kCasualPerMonth * now.month).toDouble(),
    casualUsed: casualUsed,
    sickUsed: sickUsed,
    overtime: overtimeHours(emp.attendance),
    earnedUsed: earnedUsed,
  );
}

String _dm(DateTime d) => '${d.day.toString().padLeft(2, '0')} ${_mon[d.month - 1]} ${d.year}';

String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// Null when the request is allowed, otherwise the reason it is not.
String? checkLeave(EmpData emp, {required String type, required DateTime from, required DateTime to, DateTime? now}) {
  final dates = datesBetween(dayKey(from), dayKey(to), single: type == 'Half day');
  if (dates.isEmpty) return 'Pick the leave dates.';

  // one leave per day
  final taken = <String>{};
  for (final l in emp.leaves.where(leaveHolds)) {
    for (final d in leaveDates(l)) {
      taken.add(dayKey(d));
    }
  }
  for (final d in dates) {
    if (taken.contains(dayKey(d))) return 'You already have a leave request for ${_dm(d)}.';
  }

  final units = type == 'Half day' ? 0.5 : 1.0;
  switch (type) {
    case 'Casual leave':
      for (final y in dates.map((d) => d.year).toSet()) {
        final mine = dates.where((d) => d.year == y);
        for (var m = 1; m <= 12; m++) {
          final asked = mine.where((d) => d.month <= m).length * units;
          if (asked == 0) continue;
          var used = 0.0;
          for (final l in emp.leaves.where((l) => leaveHolds(l) && l.type == 'Casual leave')) {
            for (final d in leaveDates(l)) {
              if (d.year == y && d.month <= m) used += l.type == 'Half day' ? 0.5 : 1.0;
            }
          }
          final left = kCasualPerMonth * m - used;
          if (asked > left) {
            return 'Casual leave: you have ${_num(math.max(0, left))} day${left == 1 ? '' : 's'} up to ${_mon[m - 1]} $y. '
                'One day is added each month and unused days carry forward within the year.';
          }
        }
      }
    case 'Sick leave':
      for (final key in dates.map((d) => d.year * 100 + d.month).toSet()) {
        final y = key ~/ 100, m = key % 100;
        final asked = dates.where((d) => d.year == y && d.month == m).length * units;
        var used = 0.0;
        for (final l in emp.leaves.where((l) => leaveHolds(l) && l.type == 'Sick leave')) {
          for (final d in leaveDates(l)) {
            if (d.year == y && d.month == m) used += 1;
          }
        }
        if (used + asked > kSickPerMonth) {
          return 'Sick leave is $kSickPerMonth day a month and does not carry forward (${_mon[m - 1]} $y is already used).';
        }
      }
    case 'Earned leave':
      final b = leaveBalance(emp, now ?? DateTime.now());
      if (dates.length > b.earnedDays) {
        return 'Earned leave: you have ${b.earnedDays} day${b.earnedDays == 1 ? '' : 's'}. '
            'Every ${kEarnedLeaveHours.round()} hours worked outside 9 AM - 6 PM make one day.';
      }
  }
  return null;
}

// ---------------------------------------------------------------------------------------
// Calendar
// ---------------------------------------------------------------------------------------
enum DayKind { none, off, present, absent, casual, sick, earned, half, lop }

class DayStatus {
  final DayKind kind;

  /// The leave on this day has not been approved yet.
  final bool pending;

  /// There is at least one check-in on this day.
  final bool worked;
  const DayStatus(this.kind, {this.pending = false, this.worked = false});
}

DayKind leaveKind(String type) {
  switch (type) {
    case 'Casual leave':
      return DayKind.casual;
    case 'Sick leave':
      return DayKind.sick;
    case 'Earned leave':
      return DayKind.earned;
    case 'Half day':
      return DayKind.half;
    case 'Loss of pay':
      return DayKind.lop;
  }
  return DayKind.casual;
}

String dayKindLabel(DayKind k) {
  switch (k) {
    case DayKind.present:
      return 'Present';
    case DayKind.absent:
      return 'Absent';
    case DayKind.casual:
      return 'Casual leave';
    case DayKind.sick:
      return 'Sick leave';
    case DayKind.earned:
      return 'Earned leave';
    case DayKind.half:
      return 'Half day';
    case DayKind.lop:
      return 'Loss of pay';
    case DayKind.off:
      return 'Weekly off';
    case DayKind.none:
      return '';
  }
}

class MonthSummary {
  final int year, month;
  final Map<int, DayStatus> days;
  const MonthSummary(this.year, this.month, this.days);

  int count(DayKind k) => days.values.where((d) => d.kind == k).length;
  int get leaves => days.values.where((d) => const {DayKind.casual, DayKind.sick, DayKind.earned}.contains(d.kind)).length;
}

/// What each day of [month] was: present, absent, a kind of leave, half day or loss of pay.
/// Days before the first record on this phone, today and days to come carry no mark (a day only
/// counts as absent once it is over); Sundays are the weekly off.
MonthSummary monthSummary(EmpData emp, int year, int month, DateTime now) {
  final worked = <String>{for (final a in emp.attendance) a.day};
  final firstWorked = worked.isEmpty ? null : (worked.toList()..sort()).first;
  final byDay = <String, LeaveReq>{};
  final pendingByDay = <String, LeaveReq>{};
  for (final l in emp.leaves) {
    if (l.status != 'Approved' && l.status != 'Pending') continue;
    for (final d in leaveDates(l)) {
      (l.status == 'Approved' ? byDay : pendingByDay).putIfAbsent(dayKey(d), () => l);
    }
  }
  final today = DateTime(now.year, now.month, now.day);
  final last = DateTime(year, month + 1, 0).day;
  final out = <int, DayStatus>{};
  for (var n = 1; n <= last; n++) {
    final d = DateTime(year, month, n);
    final k = dayKey(d);
    final w = worked.contains(k);
    final approved = byDay[k];
    final waiting = pendingByDay[k];
    if (approved != null) {
      out[n] = DayStatus(leaveKind(approved.type), worked: w);
    } else if (waiting != null) {
      out[n] = DayStatus(leaveKind(waiting.type), pending: true, worked: w);
    } else if (w) {
      out[n] = const DayStatus(DayKind.present, worked: true);
    } else if (d.weekday == DateTime.sunday) {
      out[n] = const DayStatus(DayKind.off);
    } else if (!d.isBefore(today) || firstWorked == null || k.compareTo(firstWorked) < 0) {
      out[n] = const DayStatus(DayKind.none);
    } else {
      out[n] = const DayStatus(DayKind.absent);
    }
  }
  return MonthSummary(year, month, out);
}

/// Tour bill amount from the distance.
double tourAmount(double km, [double rate = kTourRatePerKm]) => (km * rate * 100).round() / 100;
