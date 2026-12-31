import 'emp_data.dart';

/// Where a lead's follow-up reminder stands.
enum FollowUpState { none, overdue, today, upcoming }

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// A lead without a reminder is [FollowUpState.none]. A reminder whose time has passed is overdue (also when it was
/// earlier today); one later today is "today"; any later day is upcoming.
FollowUpState followUpState(Lead l, DateTime now) {
  if (l.followUpMs <= 0) return FollowUpState.none;
  final at = DateTime.fromMillisecondsSinceEpoch(l.followUpMs);
  if (!at.isAfter(now)) return FollowUpState.overdue;
  return _day(at) == _day(now) ? FollowUpState.today : FollowUpState.upcoming;
}

/// Open leads (not Won or Lost) whose reminder is overdue or due today, the earliest first.
List<Lead> dueFollowUps(Iterable<Lead> leads, DateTime now) {
  final out = [
    for (final l in leads)
      if (l.stage != 'Won' && l.stage != 'Lost' && (followUpState(l, now) == FollowUpState.overdue || followUpState(l, now) == FollowUpState.today)) l
  ];
  out.sort((a, b) => a.followUpMs.compareTo(b.followUpMs));
  return out;
}

String _time(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Today 4:30 PM", "Tomorrow 10:00 AM", "Overdue since 28 Dec, 5:00 PM", "02 Jan, 11:00 AM".
String followUpText(int ms, DateTime now) {
  final at = DateTime.fromMillisecondsSinceEpoch(ms);
  final day = _day(at);
  final today = _day(now);
  final dm = '${at.day.toString().padLeft(2, '0')} ${_mon[at.month - 1]}';
  if (!at.isAfter(now)) {
    return day == today ? 'Overdue since ${_time(at)}' : 'Overdue since $dm, ${_time(at)}';
  }
  if (day == today) return 'Today ${_time(at)}';
  if (day == _day(today.add(const Duration(days: 1, hours: 12)))) return 'Tomorrow ${_time(at)}';
  return '$dm, ${_time(at)}';
}
