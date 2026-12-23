import 'dart:convert';
import 'dart:io' show Directory, File;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../core/address.dart' show AddressLookup, lookupAddress;
import '../core/attendance_logic.dart';
import '../core/calc.dart';
import '../core/emp_data.dart';
import '../core/leave_rules.dart';
import '../core/store.dart';
import 'attendance_calendar.dart';
import 'photo.dart';
import 'theme.dart';
import 'widgets.dart';

export 'attendance_calendar.dart' show durText;

String _ymd(DateTime d) => dayKey(d);

/// Picks one proof picture for a tour bill and returns where it was saved (null when cancelled).
typedef ProofPicker = Future<String?> Function(BuildContext context, String id);

/// Copies a picture the camera or gallery returned into the app's own folder (a data: URL on the web).
Future<String> saveEmpImage(XFile x, String folder, String id) async {
  if (kIsWeb) {
    final b = await x.readAsBytes();
    return 'data:image/jpeg;base64,${base64Encode(b)}';
  }
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/$folder');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final path = '${dir.path}/$id.jpg';
  await File(x.path).copy(path);
  return path;
}

/// Attendance, Leaves and Tour Bills in one screen.
class AttendancePage extends StatefulWidget {
  final AppState state;
  final int initialTab;

  /// How a tour bill proof is picked (the camera or gallery sheet unless a test replaces it).
  final ProofPicker? pickProof;

  /// Finds the street address of a punch (replaced in tests so no network is used).
  final AddressLookup lookup;
  const AttendancePage({super.key, required this.state, this.initialTab = 0, this.pickProof, this.lookup = lookupAddress});
  @override
  State<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends State<AttendancePage> with SingleTickerProviderStateMixin {
  late final TabController tc = TabController(length: 3, vsync: this, initialIndex: widget.initialTab);

  @override
  void dispose() {
    tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Attendance', style: TextStyle(fontWeight: FontWeight.w800))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: PillTabs(controller: tc, labels: const ['Attendance', 'Leaves', 'Tour Bills'])),
              Expanded(
                child: ListenableBuilder(
                  listenable: widget.state.emp,
                  builder: (context, _) => TabBarView(controller: tc, children: [
                    _AttendanceTab(state: widget.state, lookup: widget.lookup),
                    _LeavesTab(state: widget.state),
                    _ToursTab(state: widget.state, pickProof: widget.pickProof),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// =====================================================================================
// Attendance
// =====================================================================================
class _AttendanceTab extends StatefulWidget {
  final AppState state;
  final AddressLookup lookup;
  const _AttendanceTab({required this.state, required this.lookup});
  @override
  State<_AttendanceTab> createState() => _AttendanceTabState();
}

class _AttendanceTabState extends State<_AttendanceTab> {
  bool busy = false;
  String msg = '';
  bool err = false;

  AppState get s => widget.state;
  EmpData get emp => s.emp;
  OfficeInfo get office => s.office;

  void _say(String m, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      msg = m;
      err = error;
    });
  }

  Future<Position?> _position({bool required = true}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (required) _say('Turn on location (GPS) on your phone and try again.', error: true);
        return null;
      }
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        if (required) _say('Location permission is needed for attendance. Allow it in the phone Settings > Apps > Gensolar.', error: true);
        return null;
      }
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high)).timeout(const Duration(seconds: 20));
      if (pos.isMocked) {
        _say('A fake (mock) location is switched on. Turn it off to continue.', error: true);
        return null;
      }
      if (required && pos.accuracy > 100) {
        _say('GPS signal is weak (about ${pos.accuracy.round()} m). Move to an open area and try again.', error: true);
        return null;
      }
      return pos;
    } catch (_) {
      if (required) _say('Could not read your location. Check GPS and try again.', error: true);
      return null;
    }
  }

  Future<String> _savePhoto(XFile x, String id) => saveEmpImage(x, 'attendance', id);

  /// Opens the camera (no gallery), shows the photo for the face check, and returns the saved path.
  Future<String> _livePhoto(String id) async {
    final picker = ImagePicker();
    while (mounted) {
      XFile? x;
      try {
        x = await picker.pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, maxWidth: 900, imageQuality: 70);
      } catch (_) {
        _say('Could not open the camera. Allow Camera in the phone Settings and try again.', error: true);
        return '';
      }
      if (x == null || !mounted) return '';
      final saved = await _savePhoto(x, id);
      if (!mounted) return '';
      final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirm your face'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 260,
                width: 260,
                child: photoImage(saved) == null ? const Icon(Icons.person, size: 80) : Image(image: photoImage(saved)!, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 10),
            Text('Your face should be clear and fully visible.', textAlign: TextAlign.center, style: TextStyle(color: C.mute, fontSize: 13)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('Retake')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Use this photo')),
          ],
        ),
      );
      if (ok == true) return saved;
      if (!kIsWeb) {
        try {
          File(saved).deleteSync();
        } catch (_) {}
      }
      // Retake loops; the dialog returns null for retake. Stop when the screen is gone.
    }
    return '';
  }

  Future<void> _checkIn() async {
    if (emp.open != null || busy) return;
    setState(() {
      busy = true;
      msg = 'Finding your location...';
      err = false;
    });
    try {
      final pos = await _position();
      if (pos == null) return;
      final cls = classifyCheckIn(lat: pos.latitude, lng: pos.longitude, officeLat: office.lat, officeLng: office.lng, radiusM: office.radiusM);
      final id = DateTime.now().millisecondsSinceEpoch.toString();
      var photo = '';
      if (cls.kind == CheckKind.field) {
        _say('You are ${cls.distanceM.round()} m from the office. A live photo is needed.');
        photo = await _livePhoto(id);
        if (photo.isEmpty) {
          _say('Check-in cancelled. Away from the office a live photo is needed.', error: true);
          return;
        }
      }
      final now = DateTime.now();
      emp.addAttendance(Attendance(
        id: id,
        day: _ymd(now),
        inMs: now.millisecondsSinceEpoch,
        inOffice: cls.kind == CheckKind.office,
        distanceM: cls.distanceM,
        lat: pos.latitude,
        lng: pos.longitude,
        photo: photo,
      ));
      _say(cls.kind == CheckKind.office ? 'Office Check In done at ${clockText(now.millisecondsSinceEpoch)}.' : 'Field check-in done at ${clockText(now.millisecondsSinceEpoch)}. Photo and location saved.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _checkOut() async {
    if (emp.open == null || busy) return;
    setState(() {
      busy = true;
      msg = 'Checking out...';
      err = false;
    });
    try {
      final pos = await _position(required: false);
      emp.checkOut(lat: pos?.latitude, lng: pos?.longitude);
      _say('Checked out at ${clockText(DateTime.now().millisecondsSinceEpoch)}. You can check in again when you are back.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final open = emp.open;
    final today = emp.sessionsOn(_ymd(now));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Panel(
          radius: 24,
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: (open != null ? C.green : C.amber).withValues(alpha: .16), shape: BoxShape.circle),
                child: Icon(open != null ? Icons.how_to_reg : Icons.fingerprint, color: open != null ? C.green : C.amber),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(dateText(now), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  Text(
                    open == null ? (today.isEmpty ? 'Not checked in' : 'Checked out') : 'Checked in ${clockText(open.inMs)} · ${open.inOffice ? 'Office' : 'Field'}',
                    style: TextStyle(color: open != null ? C.green : C.mute, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(durText(emp.workedOn(_ymd(now))), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                Text('worked today', style: TextStyle(color: C.mute, fontSize: 11.5)),
              ]),
            ]),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: busy ? null : (open == null ? _checkIn : _checkOut),
              icon: busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                  : Icon(open == null ? Icons.login : Icons.logout),
              label: Text(open == null ? (today.isEmpty ? 'Check In' : 'Check In again') : 'Check Out', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
                backgroundColor: open == null ? C.green : C.red,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
            ),
            if (msg.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: (err ? C.red : C.green).withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: (err ? C.red : C.green).withValues(alpha: .45)),
                ),
                child: Text(msg, style: TextStyle(color: err ? C.red : C.green, fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            if (s.live) ...[
              const SizedBox(height: 6),
              _SyncLine(state: s),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        AttendanceCalendar(emp: emp, lookup: widget.lookup),
      ],
    );
  }
}

// =====================================================================================
// Leaves
// =====================================================================================
String _unitsText(double u) => u == 0.5 ? 'Half day' : '${u.toInt()} day${u == 1 ? '' : 's'}';

String _hoursText(double h) => h == h.roundToDouble() ? '${h.toInt()} h' : '${h.toStringAsFixed(1)} h';

class _LeavesTab extends StatefulWidget {
  final AppState state;
  const _LeavesTab({required this.state});
  @override
  State<_LeavesTab> createState() => _LeavesTabState();
}

class _LeavesTabState extends State<_LeavesTab> {
  String type = kLeaveTypes.first;
  DateTime from = DateTime.now();
  DateTime to = DateTime.now();
  final reason = TextEditingController();
  String error = '';
  String reasonError = '';

  EmpData get emp => widget.state.emp;

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> _pick(bool isFrom) async {
    final d = await showDatePicker(
      context: context,
      initialDate: isFrom ? from : to,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (d == null) return;
    setState(() {
      error = '';
      if (isFrom) {
        from = d;
        if (to.isBefore(from)) to = from;
      } else {
        to = d;
        if (to.isBefore(from)) from = to;
      }
    });
  }

  void _apply() {
    if (reason.text.trim().isEmpty) {
      setState(() {
        reasonError = 'Write the reason for the leave.';
        error = '';
      });
      return;
    }
    final why = checkLeave(emp, type: type, from: from, to: type == 'Half day' ? from : to);
    if (why != null) {
      setState(() {
        error = why;
        reasonError = '';
      });
      return;
    }
    emp.addLeave(LeaveReq(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      type: type,
      from: _ymd(from),
      to: type == 'Half day' ? _ymd(from) : _ymd(to),
      reason: reason.text.trim(),
      createdMs: DateTime.now().millisecondsSinceEpoch,
    ));
    reason.clear();
    setState(() {
      error = '';
      reasonError = '';
    });
    toast(context, 'Leave request saved');
  }

  Color _statusColor(String s) => s == 'Approved' || s == 'Reimbursed' ? C.green : (s == 'Rejected' || s == 'Cancelled' ? C.red : C.amber);

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final b = leaveBalance(emp, now);
    const monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        SectionCard(
          icon: Icons.event_available_outlined,
          title: 'Leave balance',
          tag: Text('${monthNames[now.month - 1]} ${now.year}', style: TextStyle(color: C.mute, fontWeight: FontWeight.w700, fontSize: 12)),
          child: Column(children: [
            _BalanceRow(
              colour: dayColour(DayKind.casual)!,
              title: 'Casual leave',
              rule: '1 day each month. Unused days carry forward to the next month and start again at 1 in January.',
              big: _unitsText(b.casualLeft),
              small: '${_num(b.casualAccrued)} added so far this year, ${_num(b.casualUsed)} used',
            ),
            Divider(color: C.line, height: 20),
            _BalanceRow(
              colour: dayColour(DayKind.sick)!,
              title: 'Sick leave',
              rule: '1 day each month. It does not carry forward to the next month.',
              big: _unitsText(b.sickLeft),
              small: 'left in ${monthNames[now.month - 1]}',
            ),
            Divider(color: C.line, height: 20),
            _BalanceRow(
              colour: dayColour(DayKind.earned)!,
              title: 'Earned leave',
              rule: 'Hours worked before 9 AM or after 6 PM. Every ${kEarnedLeaveHours.round()} hours make 1 day.',
              big: _unitsText(b.earnedDays.toDouble()),
              small: '${_hoursText(b.earnedHoursLeft)} worked outside office hours, ${_hoursText(b.toNextEarned)} more for the next day',
              progress: (b.earnedHoursLeft % kEarnedLeaveHours) / kEarnedLeaveHours,
            ),
          ]),
        ),
        SectionCard(
          icon: Icons.event_busy_outlined,
          title: 'Apply for leave',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<String>(
              initialValue: type,
              isExpanded: true,
              decoration: plainField(),
              items: [for (final t in kLeaveTypes) DropdownMenuItem(value: t, child: Text(t))],
              onChanged: (v) => setState(() {
                type = v ?? type;
                error = '';
              }),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _DateBox(label: type == 'Half day' ? 'Date' : 'From', value: from, onTap: () => _pick(true))),
              if (type != 'Half day') ...[
                const SizedBox(width: 10),
                Expanded(child: _DateBox(label: 'To', value: to, onTap: () => _pick(false))),
              ],
            ]),
            const SizedBox(height: 10),
            TextField(controller: reason, maxLines: 2, decoration: plainField(error: reasonError.isEmpty ? null : reasonError).copyWith(hintText: 'Reason')),
            if (error.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(color: C.red.withValues(alpha: .1), borderRadius: BorderRadius.circular(14), border: Border.all(color: C.red.withValues(alpha: .45))),
                child: Text(error, style: TextStyle(color: C.red, fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.3)),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _apply,
              icon: const Icon(Icons.send_outlined, size: 18),
              label: const Text('Submit leave request', style: TextStyle(fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: C.orange, foregroundColor: Colors.white),
            ),
            const SizedBox(height: 6),
            Text(
              widget.state.live
                  ? 'Your manager approves or rejects the request. The answer shows here once your phone has synced. Approved leave shows in your attendance calendar.'
                  : 'Demo mode: requests are saved on this phone only, so they stay Pending.',
              style: TextStyle(color: C.mute, fontSize: 11.5),
            ),
          ]),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 8), child: Text('My requests', style: TextStyle(color: C.mute, fontWeight: FontWeight.w800, fontSize: 12.5))),
        if (emp.leaves.isEmpty) Panel(child: Text('No leave requests yet.', style: TextStyle(color: C.mute))),
        for (final l in emp.leaves)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              radius: 18,
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: dayColour(leaveKind(l.type)), borderRadius: BorderRadius.circular(3))),
                  const SizedBox(width: 8),
                  Expanded(child: Text(l.type, style: const TextStyle(fontWeight: FontWeight.w800))),
                  Tag(l.status, _statusColor(l.status)),
                ]),
                const SizedBox(height: 4),
                Text('${l.from == l.to ? l.from : '${l.from} to ${l.to}'} · ${_unitsText(leaveUnits(l))}', style: TextStyle(color: C.sky, fontWeight: FontWeight.w700, fontSize: 12.5)),
                const SizedBox(height: 4),
                Text(l.reason, style: TextStyle(color: C.mute, fontSize: 12.5)),
                if (l.decidedBy.isNotEmpty) Text('${l.status} by ${l.decidedBy}${l.decisionNote.isEmpty ? '' : ' - ${l.decisionNote}'}', style: TextStyle(color: C.mute, fontSize: 12, fontStyle: FontStyle.italic)),
                if (l.status == 'Pending')
                  Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => emp.cancelLeave(l.id), child: Text('Cancel request', style: TextStyle(color: C.red)))),
              ]),
            ),
          ),
      ],
    );
  }
}

String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// One line of the balance card: coloured marker, the rule in a sentence, and what is left.
class _BalanceRow extends StatelessWidget {
  final Color colour;
  final String title, rule, big, small;
  final double? progress;
  const _BalanceRow({required this.colour, required this.title, required this.rule, required this.big, required this.small, this.progress});

  @override
  Widget build(BuildContext context) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(margin: const EdgeInsets.only(top: 4), width: 12, height: 12, decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(4))),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          const SizedBox(height: 2),
          Text(rule, style: TextStyle(color: C.mute, fontSize: 11.5, height: 1.3)),
          if (progress != null) ...[
            const SizedBox(height: 6),
            ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: progress, minHeight: 5, color: colour, backgroundColor: colour.withValues(alpha: .18))),
          ],
        ]),
      ),
      const SizedBox(width: 10),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 120),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(big, style: TextStyle(color: colour, fontWeight: FontWeight.w900, fontSize: 17)),
          Text(small, textAlign: TextAlign.end, style: TextStyle(color: C.mute, fontSize: 10.5, height: 1.25)),
        ]),
      ),
    ]);
  }
}

class _DateBox extends StatelessWidget {
  final String label;
  final DateTime value;
  final VoidCallback onTap;
  const _DateBox({required this.label, required this.value, required this.onTap});
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: C.mute, fontSize: 11.5, fontWeight: FontWeight.w700)),
            Row(children: [
              Expanded(child: Text(dateText(value), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
              Icon(Icons.calendar_today_outlined, size: 16, color: C.mute),
            ]),
          ]),
        ),
      );
}

// =====================================================================================
// Tour bills
// =====================================================================================
const _maxProofs = 4;

class _ToursTab extends StatefulWidget {
  final AppState state;
  final ProofPicker? pickProof;
  const _ToursTab({required this.state, this.pickProof});
  @override
  State<_ToursTab> createState() => _ToursTabState();
}

class _ToursTabState extends State<_ToursTab> {
  DateTime date = DateTime.now();
  final site = TextEditingController();
  final km = TextEditingController();
  final notes = TextEditingController();
  final List<String> proofs = [];
  String error = '';

  EmpData get emp => widget.state.emp;

  double get kmValue => double.tryParse(km.text.trim()) ?? 0;

  @override
  void dispose() {
    for (final c in [site, km, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    final d = await showDatePicker(context: context, initialDate: date, firstDate: DateTime.now().subtract(const Duration(days: 120)), lastDate: DateTime.now());
    if (d != null) setState(() => date = d);
  }

  Future<String?> _defaultPicker(BuildContext context, String id) async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo'), onTap: () => Navigator.pop(ctx, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose from gallery'), onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
        ]),
      ),
    );
    if (src == null) return null;
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1400, imageQuality: 75);
      if (x == null) return null;
      return await saveEmpImage(x, 'tour_proofs', id);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not open the camera or gallery. Allow it in the phone Settings and try again.');
      return null;
    }
  }

  Future<void> _addProof() async {
    if (proofs.length >= _maxProofs) return;
    final id = '${DateTime.now().microsecondsSinceEpoch}_${proofs.length}';
    final ProofPicker pick = widget.pickProof ?? _defaultPicker;
    final path = await pick(context, id);
    if (path == null || !mounted) return;
    setState(() {
      proofs.add(path);
      error = '';
    });
  }

  void _add() {
    if (site.text.trim().isEmpty) {
      setState(() => error = 'Enter the place or site visited.');
      return;
    }
    if (kmValue <= 0) {
      setState(() => error = 'Enter the distance in km.');
      return;
    }
    if (proofs.isEmpty) {
      setState(() => error = 'Add at least one proof picture (meter reading, site or ticket). The bill cannot be saved without it.');
      return;
    }
    emp.addTour(TourBill(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      date: _ymd(date),
      site: site.text.trim(),
      category: 'Travel / fuel',
      km: kmValue,
      rate: kTourRatePerKm,
      amount: tourAmount(kmValue),
      proofs: List<String>.of(proofs),
      notes: notes.text.trim(),
    ));
    for (final c in [site, km, notes]) {
      c.clear();
    }
    setState(() {
      error = '';
      proofs.clear();
    });
    toast(context, 'Tour bill added');
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final prefix = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final monthTotal = emp.tours.where((t) => t.date.startsWith(prefix)).fold<double>(0, (a, t) => a + t.amount);
    final monthKm = emp.tours.where((t) => t.date.startsWith(prefix)).fold<double>(0, (a, t) => a + t.km);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        StatGrid([StatTile('This month', inr(monthTotal), hi: true), StatTile('Distance this month', '${fmt1(monthKm)} km')]),
        SectionCard(
          icon: Icons.receipt_long_outlined,
          title: 'Add tour bill',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _DateBox(label: 'Date', value: date, onTap: _pick),
            const SizedBox(height: 10),
            TextField(controller: site, textCapitalization: TextCapitalization.words, decoration: plainField().copyWith(hintText: 'Place / site visited')),
            const SizedBox(height: 10),
            TextField(
              controller: km,
              onChanged: (_) => setState(() => error = ''),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: plainField().copyWith(hintText: 'Distance travelled (km)'),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: C.orange.withValues(alpha: .1), borderRadius: BorderRadius.circular(14), border: Border.all(color: C.orange.withValues(alpha: .4))),
              child: Row(children: [
                Icon(Icons.calculate_outlined, color: C.orange, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('${fmt1(kmValue)} km x ${inr(kTourRatePerKm)} per km', style: TextStyle(color: C.mute, fontWeight: FontWeight.w600, fontSize: 13)),
                ),
                Text(inr(tourAmount(kmValue)), key: const ValueKey('tour-amount'), style: TextStyle(color: C.orange, fontWeight: FontWeight.w900, fontSize: 18)),
              ]),
            ),
            const SizedBox(height: 12),
            Text('Proof (required)', style: TextStyle(color: C.mute, fontWeight: FontWeight.w800, fontSize: 12.5)),
            const SizedBox(height: 6),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (var i = 0; i < proofs.length; i++)
                _ProofThumb(path: proofs[i], onRemove: () => setState(() => proofs.removeAt(i))),
              if (proofs.length < _maxProofs)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _addProof,
                  child: Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(color: C.chip, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.line)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.add_a_photo_outlined, color: C.sky, size: 24),
                      const SizedBox(height: 4),
                      Text('Add proof', style: TextStyle(color: C.mute, fontSize: 11, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
            ]),
            const SizedBox(height: 10),
            TextField(controller: notes, decoration: plainField().copyWith(hintText: 'Notes (optional)')),
            if (error.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(color: C.red.withValues(alpha: .1), borderRadius: BorderRadius.circular(14), border: Border.all(color: C.red.withValues(alpha: .45))),
                child: Text(error, style: TextStyle(color: C.red, fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.3)),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Add bill', style: TextStyle(fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: C.orange, foregroundColor: Colors.white),
            ),
          ]),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 8), child: Text('My bills', style: TextStyle(color: C.mute, fontWeight: FontWeight.w800, fontSize: 12.5))),
        if (emp.tours.isEmpty) Panel(child: Text('No tour bills yet.', style: TextStyle(color: C.mute))),
        for (final t in emp.tours)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              radius: 18,
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.site, style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text('${t.date}${t.km > 0 ? ' · ${fmt1(t.km)} km x ${inr(t.rate)}' : ''}', style: TextStyle(color: C.mute, fontSize: 12)),
                      if (t.notes.isNotEmpty) Text(t.notes, style: TextStyle(color: C.mute, fontSize: 12)),
                      if (t.decidedBy.isNotEmpty) Text('${t.status} by ${t.decidedBy}${t.decisionNote.isEmpty ? '' : ' - ${t.decisionNote}'}', style: TextStyle(color: C.mute, fontSize: 12, fontStyle: FontStyle.italic)),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(inr(t.amount), style: TextStyle(color: C.orange, fontWeight: FontWeight.w800)),
                    Tag(t.status, t.status == 'Approved' || t.status == 'Reimbursed' ? C.green : (t.status == 'Rejected' ? C.red : C.sky)),
                  ]),
                  if (emp.canRemoveTour(t))
                    IconButton(onPressed: () => emp.removeTour(t.id), icon: Icon(Icons.delete_outline, color: C.red, size: 20))
                  else
                    const SizedBox(width: 14),
                ]),
                if (t.proofs.isNotEmpty || t.proofTotal > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 8),
                    child: t.proofs.isNotEmpty
                        ? Wrap(spacing: 8, runSpacing: 8, children: [for (final p in t.proofs) _ProofThumb(path: p, size: 52)])
                        : Row(children: [
                            Icon(Icons.photo_library_outlined, size: 15, color: C.mute),
                            const SizedBox(width: 6),
                            Text('${t.proofTotal} proof picture${t.proofTotal == 1 ? '' : 's'} saved at the office', style: TextStyle(color: C.mute, fontSize: 12)),
                          ]),
                  ),
              ]),
            ),
          ),
      ],
    );
  }
}

/// A small picture of a proof; tap to see it large. [onRemove] adds a corner button to take it off.
class _ProofThumb extends StatelessWidget {
  final String path;
  final double size;
  final VoidCallback? onRemove;
  const _ProofThumb({required this.path, this.size = 76, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final img = photoImage(path);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: img == null ? null : () => showDialog<void>(context: context, builder: (_) => Dialog(child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image(image: img, fit: BoxFit.contain)))),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: DecoratedBox(
                decoration: BoxDecoration(color: C.chip, border: Border.all(color: C.line), borderRadius: BorderRadius.circular(14)),
                child: img == null ? Icon(Icons.image_outlined, color: C.mute) : Image(image: img, fit: BoxFit.cover),
              ),
            ),
          ),
        ),
        if (onRemove != null)
          Positioned(
            top: -6,
            right: -6,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(color: C.red, shape: BoxShape.circle),
                child: const Icon(Icons.close, size: 14, color: Colors.white),
              ),
            ),
          ),
      ]),
    );
  }
}

/// A one-line sync status for the attendance screen (live build only).
class _SyncLine extends StatelessWidget {
  final AppState state;
  const _SyncLine({required this.state});
  @override
  Widget build(BuildContext context) {
    final svc = state.syncSvc;
    final pending = state.emp.pendingCount;
    String text;
    Color c;
    if (svc != null && svc.running) {
      text = 'Syncing with the office...';
      c = C.sky;
    } else if (svc != null && svc.hasError) {
      text = pending > 0 ? '$pending change${pending == 1 ? '' : 's'} waiting - ${svc.error}' : svc.error;
      c = C.amber;
    } else if (pending > 0) {
      text = '$pending change${pending == 1 ? '' : 's'} waiting to be sent';
      c = C.amber;
    } else if (svc?.lastOk != null) {
      text = 'Synced with the office at ${clockText(svc!.lastOk!.millisecondsSinceEpoch)}';
      c = C.green;
    } else {
      text = 'Not synced yet';
      c = C.mute;
    }
    return Row(children: [
      Icon(Icons.cloud_sync_outlined, size: 16, color: c),
      const SizedBox(width: 6),
      Expanded(child: Text(text, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w700))),
      TextButton(onPressed: () => state.syncNow(), child: const Text('Sync now')),
    ]);
  }
}
