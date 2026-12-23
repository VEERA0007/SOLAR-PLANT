import 'package:flutter/material.dart';
import '../core/address.dart';
import '../core/emp_data.dart';
import '../core/leave_rules.dart';
import 'brand.dart';
import 'photo.dart';
import 'theme.dart';
import 'widgets.dart';

String durText(Duration d) => '${d.inHours}h ${(d.inMinutes % 60).toString().padLeft(2, '0')}m';

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// The fill colour of a calendar day, or null for a day that carries no mark.
Color? dayColour(DayKind k) {
  switch (k) {
    case DayKind.present:
      return C.green;
    case DayKind.absent:
      return C.red;
    case DayKind.casual:
      return C.sky;
    case DayKind.sick:
      return C.purple;
    case DayKind.earned:
      return const Color(0xFF14B8A6);
    case DayKind.half:
      return C.amber;
    case DayKind.lop:
      return const Color(0xFFE5487F);
    case DayKind.off:
    case DayKind.none:
      return null;
  }
}

Color _onFill(Color fill) => ThemeData.estimateBrightnessForColor(fill) == Brightness.light ? kBrandInk : Colors.white;

/// A modern month calendar for attendance. Every day with a mark has its own colour (present in green,
/// absent, each kind of leave, half day, loss of pay); tapping a day shows that day's punch in and
/// punch out times and where they were made, below the calendar.
class AttendanceCalendar extends StatefulWidget {
  final EmpData emp;

  /// Looks up the street address of a point (replaced in tests).
  final AddressLookup lookup;
  final DateTime? now;
  const AttendanceCalendar({super.key, required this.emp, this.lookup = lookupAddress, this.now});

  @override
  State<AttendanceCalendar> createState() => _AttendanceCalendarState();
}

class _AttendanceCalendarState extends State<AttendanceCalendar> {
  late DateTime month;
  late DateTime selected;

  DateTime get now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final n = now;
    month = DateTime(n.year, n.month);
    selected = DateTime(n.year, n.month, n.day);
  }

  void _go(int delta) => setState(() {
        month = DateTime(month.year, month.month + delta);
        // keep a day of the new month picked
        final today = DateTime(now.year, now.month, now.day);
        selected = (month.year == today.year && month.month == today.month) ? today : DateTime(month.year, month.month, 1);
      });

  void _today() => setState(() {
        final n = now;
        month = DateTime(n.year, n.month);
        selected = DateTime(n.year, n.month, n.day);
      });

  @override
  Widget build(BuildContext context) {
    final sum = monthSummary(widget.emp, month.year, month.month, now);
    final first = DateTime(month.year, month.month, 1);
    final lead = first.weekday % 7; // Sunday first
    final total = sum.days.length;
    final rows = ((lead + total) / 7).ceil();
    final today = DateTime(now.year, now.month, now.day);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final orange = brandOrange(dark);

    Widget cell(int n) {
      final d = DateTime(month.year, month.month, n);
      final st = sum.days[n]!;
      final fill = dayColour(st.kind);
      final isSel = d == selected;
      final isToday = d == today;
      final waiting = st.pending && fill != null;
      final textColour = fill == null ? (st.kind == DayKind.off ? C.red.withValues(alpha: .8) : C.text) : (waiting ? fill : _onFill(fill));
      final label = '$n ${_months[month.month - 1]}${st.kind == DayKind.none ? '' : ', ${dayKindLabel(st.kind)}${st.pending ? ' (waiting for approval)' : ''}'}';
      return Semantics(
        button: true,
        selected: isSel,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => selected = d),
          child: Center(
            child: Container(
              width: 42,
              height: 42,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(15), border: Border.all(color: isSel ? orange : Colors.transparent, width: 2)),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: fill == null ? null : (waiting ? fill.withValues(alpha: .16) : fill),
                  borderRadius: BorderRadius.circular(11),
                  border: waiting ? Border.all(color: fill, width: 1.4) : null,
                ),
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('$n', style: TextStyle(color: textColour, fontWeight: fill != null || isToday ? FontWeight.w800 : FontWeight.w600, fontSize: 14, height: 1.1)),
                    SizedBox(height: 3, child: isToday ? Container(width: 4, height: 4, decoration: BoxDecoration(color: fill != null && !waiting ? textColour : orange, shape: BoxShape.circle)) : null),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final isCurrent = month.year == today.year && month.month == today.month;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
        decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(24), border: Border.all(color: C.line)),
        child: Column(children: [
          Row(children: [
            _NavButton(icon: Icons.chevron_left_rounded, tooltip: 'Previous month', onTap: () => _go(-1)),
            Expanded(
              child: Column(children: [
                Text('${_months[month.month - 1]} ${month.year}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
                if (!isCurrent)
                  GestureDetector(
                    onTap: _today,
                    child: Padding(padding: const EdgeInsets.only(top: 2), child: Text('Back to today', style: TextStyle(color: orange, fontWeight: FontWeight.w700, fontSize: 12))),
                  ),
              ]),
            ),
            _NavButton(icon: Icons.chevron_right_rounded, tooltip: 'Next month', onTap: () => _go(1)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Center(
                  child: Text('SMTWTFS'[i], style: TextStyle(color: i == 0 ? C.red.withValues(alpha: .85) : C.mute, fontWeight: FontWeight.w800, fontSize: 12)),
                ),
              ),
          ]),
          const SizedBox(height: 6),
          for (var r = 0; r < rows; r++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Row(children: [
                for (var c = 0; c < 7; c++)
                  Expanded(
                    child: () {
                      final n = r * 7 + c - lead + 1;
                      return n < 1 || n > total ? const SizedBox(height: 42) : cell(n);
                    }(),
                  ),
              ]),
            ),
          const SizedBox(height: 10),
          _Legend(sum: sum),
        ]),
      ),
      const SizedBox(height: 12),
      DayDetail(key: ValueKey(dayKey(selected)), emp: widget.emp, day: selected, status: sum.days[selected.month == month.month ? selected.day : 1]!, lookup: widget.lookup, now: now),
    ]);
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _NavButton({required this.icon, required this.tooltip, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: C.chip, shape: BoxShape.circle),
            child: Icon(icon, size: 24, color: C.text),
          ),
        ),
      );
}

class _Legend extends StatelessWidget {
  final MonthSummary sum;
  const _Legend({required this.sum});

  @override
  Widget build(BuildContext context) {
    final items = <(DayKind, String, int)>[
      (DayKind.present, 'Present', sum.count(DayKind.present)),
      (DayKind.absent, 'Absent', sum.count(DayKind.absent)),
      (DayKind.casual, 'Casual', sum.count(DayKind.casual)),
      (DayKind.sick, 'Sick', sum.count(DayKind.sick)),
      (DayKind.earned, 'Earned', sum.count(DayKind.earned)),
      (DayKind.half, 'Half day', sum.count(DayKind.half)),
      (DayKind.lop, 'Loss of pay', sum.count(DayKind.lop)),
    ];
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 14,
      runSpacing: 6,
      children: [
        for (final i in items)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 11, height: 11, decoration: BoxDecoration(color: dayColour(i.$1), borderRadius: BorderRadius.circular(4))),
            const SizedBox(width: 5),
            Text('${i.$2} ', style: TextStyle(color: C.mute, fontSize: 12, fontWeight: FontWeight.w600)),
            Text('${i.$3}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ]),
      ],
    );
  }
}

/// The picked day: what it was (present, leave, ...), the hours worked, and every punch in and punch
/// out with the place it was made.
class DayDetail extends StatefulWidget {
  final EmpData emp;
  final DateTime day;
  final DayStatus status;
  final AddressLookup lookup;
  final DateTime now;
  const DayDetail({super.key, required this.emp, required this.day, required this.status, required this.lookup, required this.now});

  @override
  State<DayDetail> createState() => _DayDetailState();
}

class _DayDetailState extends State<DayDetail> {
  final Map<String, Future<Address?>> _addr = {};

  Future<Address?> _address(double lat, double lng) => _addr.putIfAbsent('$lat,$lng', () => widget.lookup(lat, lng));

  @override
  Widget build(BuildContext context) {
    final d = widget.day;
    final key = dayKey(d);
    final sessions = widget.emp.sessionsOn(key).toList()..sort((a, b) => a.inMs.compareTo(b.inMs));
    final st = widget.status;
    final fill = dayColour(st.kind);
    final worked = sessions.fold(Duration.zero, (t, a) => t + a.worked);
    final extra = sessions.fold(Duration.zero, (t, a) => t + overtimeOf(a));
    LeaveReq? leave;
    for (final l in widget.emp.leaves) {
      if ((l.status == 'Approved' || l.status == 'Pending') && leaveDates(l).any((x) => dayKey(x) == key)) {
        if (leave == null || l.status == 'Approved') leave = l;
      }
    }
    final isToday = key == dayKey(widget.now);
    final title = '${_weekdays[d.weekday - 1]}, ${dateText(d)}';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(22), border: Border.all(color: C.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          if (st.kind != DayKind.none && st.kind != DayKind.off) Tag('${dayKindLabel(st.kind)}${st.pending ? ' · waiting' : ''}', fill ?? C.mute)
          else if (st.kind == DayKind.off) Tag(dayKindLabel(st.kind), C.mute),
        ]),
        if (leave != null) ...[
          const SizedBox(height: 6),
          Text(
            '${leave.type} · ${leave.status == 'Approved' ? 'approved' : 'waiting for your manager'}${leave.reason.isEmpty ? '' : ' · ${leave.reason}'}',
            style: TextStyle(color: C.mute, fontSize: 12.5),
          ),
        ],
        if (sessions.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _Figure(label: 'Worked', value: durText(worked))),
            Expanded(child: _Figure(label: 'Sessions', value: '${sessions.length}')),
            Expanded(child: _Figure(label: 'Extra hours', value: extra.inMinutes > 0 ? durText(extra) : '-')),
          ]),
          const SizedBox(height: 4),
          for (var i = 0; i < sessions.length; i++) ...[
            if (i > 0) Divider(color: C.line, height: 18),
            _Session(a: sessions[i], address: _address),
          ],
        ] else ...[
          const SizedBox(height: 8),
          Text(
            isToday ? 'No check-in yet today.' : (d.isAfter(widget.now) ? 'This day has not come yet.' : (st.kind == DayKind.off ? 'Weekly off.' : 'No check-in on this day.')),
            style: TextStyle(color: C.mute, fontSize: 13),
          ),
        ],
      ]),
    );
  }
}

class _Figure extends StatelessWidget {
  final String label, value;
  const _Figure({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Column(children: [
        Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
        Text(label, style: TextStyle(color: C.mute, fontSize: 11.5)),
      ]);
}

class _Session extends StatelessWidget {
  final Attendance a;
  final Future<Address?> Function(double lat, double lng) address;
  const _Session({required this.a, required this.address});

  @override
  Widget build(BuildContext context) {
    final img = photoImage(a.photo);
    final hasOut = a.outMs != null;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GestureDetector(
        onTap: img == null ? null : () => showDialog<void>(context: context, builder: (_) => Dialog(child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image(image: img, fit: BoxFit.contain)))),
        child: CircleAvatar(radius: 22, backgroundColor: C.chip, backgroundImage: img, child: img == null ? Icon(a.inOffice ? Icons.business : Icons.person_pin_circle_outlined, color: C.mute) : null),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Punch(
            icon: Icons.login_rounded,
            colour: C.green,
            label: 'Punch in',
            time: clockText(a.inMs),
            tag: Tag(a.inOffice ? 'Office' : 'Field', a.inOffice ? C.green : C.amber),
            lat: a.lat,
            lng: a.lng,
            address: address,
          ),
          const SizedBox(height: 8),
          if (hasOut)
            _Punch(icon: Icons.logout_rounded, colour: C.red, label: 'Punch out', time: clockText(a.outMs!), lat: a.outLat, lng: a.outLng, address: address)
          else
            Row(children: [
              Icon(Icons.logout_rounded, size: 17, color: C.mute),
              const SizedBox(width: 6),
              Text('Punch out  ', style: TextStyle(color: C.mute, fontWeight: FontWeight.w700, fontSize: 12.5)),
              Text('not yet', style: TextStyle(color: C.amber, fontWeight: FontWeight.w800, fontSize: 13)),
            ]),
        ]),
      ),
    ]);
  }
}

class _Punch extends StatelessWidget {
  final IconData icon;
  final Color colour;
  final String label, time;
  final Widget? tag;
  final double? lat, lng;
  final Future<Address?> Function(double lat, double lng) address;
  const _Punch({required this.icon, required this.colour, required this.label, required this.time, this.tag, this.lat, this.lng, required this.address});

  @override
  Widget build(BuildContext context) {
    final known = lat != null && lng != null && !(lat == 0 && lng == 0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(icon, size: 17, color: colour),
        const SizedBox(width: 6),
        Text('$label  ', style: TextStyle(color: C.mute, fontWeight: FontWeight.w700, fontSize: 12.5)),
        Text(time, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
        if (tag != null) ...[const SizedBox(width: 8), tag!],
      ]),
      Padding(
        padding: const EdgeInsets.only(left: 23, top: 2),
        child: known
            ? _Place(lat: lat!, lng: lng!, address: address)
            : Text('Location not recorded', style: TextStyle(color: C.mute, fontSize: 12)),
      ),
    ]);
  }
}

/// The street address of a point, with the coordinates under it. While the address is being found, or
/// when it cannot be found (no internet), the coordinates alone are shown.
class _Place extends StatelessWidget {
  final double lat, lng;
  final Future<Address?> Function(double lat, double lng) address;
  const _Place({required this.lat, required this.lng, required this.address});

  @override
  Widget build(BuildContext context) {
    final coords = '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
    return FutureBuilder<Address?>(
      future: address(lat, lng),
      builder: (context, snap) {
        final line = snap.data?.line ?? '';
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.place_outlined, size: 15, color: C.sky)),
          const SizedBox(width: 4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(line.isEmpty ? (snap.connectionState == ConnectionState.done ? 'Address not available' : 'Finding the address...') : line, style: const TextStyle(fontSize: 12.5, height: 1.3)),
              Text(coords, style: TextStyle(color: C.mute, fontSize: 11)),
            ]),
          ),
        ]);
      },
    );
  }
}
