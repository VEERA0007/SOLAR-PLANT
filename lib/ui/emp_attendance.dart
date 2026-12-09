import 'dart:convert';
import 'dart:io' show Directory, File;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../core/accounts.dart';
import '../core/attendance_logic.dart';
import '../core/calc.dart';
import '../core/emp_data.dart';
import '../core/store.dart';
import 'photo.dart';
import 'theme.dart';
import 'widgets.dart';

String durText(Duration d) => '${d.inHours}h ${(d.inMinutes % 60).toString().padLeft(2, '0')}m';
String _ymd(DateTime d) => dayKey(d);

/// Attendance, Leaves and Tour Bills in one screen.
class AttendancePage extends StatefulWidget {
  final AppState state;
  final int initialTab;
  const AttendancePage({super.key, required this.state, this.initialTab = 0});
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
                    _AttendanceTab(state: widget.state),
                    _LeavesTab(state: widget.state),
                    _ToursTab(state: widget.state),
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
  const _AttendanceTab({required this.state});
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

  Future<String> _savePhoto(XFile x, String id) async {
    if (kIsWeb) {
      final b = await x.readAsBytes();
      return 'data:image/jpeg;base64,${base64Encode(b)}';
    }
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/attendance');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final path = '${dir.path}/$id.jpg';
    await File(x.path).copy(path);
    return path;
  }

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
    final days = <String, List<Attendance>>{};
    for (final a in emp.attendance) {
      days.putIfAbsent(a.day, () => []).add(a);
    }
    final dayKeys = days.keys.toList()..sort((a, b) => b.compareTo(a));
    final monthPrefix = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final presentDays = days.keys.where((d) => d.startsWith(monthPrefix)).length;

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
          ]),
        ),
        const SizedBox(height: 12),
        Panel(
          radius: 20,
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.business, color: C.sky),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${office.label} · ${office.radiusM.round()} m radius', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
              ),
            ]),
            const SizedBox(height: 6),
            Text(
              'Inside ${office.radiusM.round()} m of the office you get Office Check In. Anywhere else the camera opens for a live face photo, and the location is saved with it. The office position is set by the company and cannot be changed on the phone.',
              style: TextStyle(color: C.mute, fontSize: 12.5, height: 1.35),
            ),
            if (s.live) ...[
              const SizedBox(height: 8),
              _SyncLine(state: s),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        StatGrid([
          StatTile('Days present (this month)', '$presentDays'),
          StatTile('Sessions today', '${today.length}'),
        ]),
        Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 8), child: Text('History', style: TextStyle(color: C.mute, fontWeight: FontWeight.w800, fontSize: 12.5))),
        if (dayKeys.isEmpty) Panel(child: Text('No attendance recorded yet.', style: TextStyle(color: C.mute))),
        for (final k in dayKeys.take(30))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              radius: 18,
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(dateText(DateTime.tryParse(k) ?? now), style: const TextStyle(fontWeight: FontWeight.w800))),
                  Text(durText(emp.workedOn(k)), style: TextStyle(color: C.sky, fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(height: 6),
                for (final a in days[k]!.reversed) _SessionRow(a: a),
              ]),
            ),
          ),
      ],
    );
  }
}

class _SessionRow extends StatelessWidget {
  final Attendance a;
  const _SessionRow({required this.a});
  @override
  Widget build(BuildContext context) {
    final img = photoImage(a.photo);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: img == null
              ? null
              : () => showDialog<void>(context: context, builder: (_) => Dialog(child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image(image: img, fit: BoxFit.contain)))),
          child: CircleAvatar(radius: 22, backgroundColor: C.card2, backgroundImage: img, child: img == null ? Icon(a.inOffice ? Icons.business : Icons.person_pin_circle_outlined, color: C.mute) : null),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('${clockText(a.inMs)} - ${a.outMs == null ? 'now' : clockText(a.outMs!)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              const SizedBox(width: 8),
              Tag(a.inOffice ? 'Office' : 'Field', a.inOffice ? C.green : C.amber),
            ]),
            Text(
              '${a.distanceM >= 0 ? '${a.distanceM.round()} m from office · ' : ''}${a.lat.toStringAsFixed(5)}, ${a.lng.toStringAsFixed(5)}',
              style: TextStyle(color: C.mute, fontSize: 11.5),
            ),
          ]),
        ),
        Text(durText(a.worked), style: TextStyle(color: C.mute, fontSize: 12, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

// =====================================================================================
// Leaves
// =====================================================================================
const _leaveTypes = ['Casual leave', 'Sick leave', 'Earned leave', 'Half day', 'Loss of pay'];

class _LeavesTab extends StatefulWidget {
  final AppState state;
  const _LeavesTab({required this.state});
  @override
  State<_LeavesTab> createState() => _LeavesTabState();
}

class _LeavesTabState extends State<_LeavesTab> {
  String type = _leaveTypes.first;
  DateTime from = DateTime.now();
  DateTime to = DateTime.now();
  final reason = TextEditingController();
  String error = '';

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
      setState(() => error = 'Write the reason for the leave.');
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
    setState(() => error = '');
    toast(context, 'Leave request saved');
  }

  Color _statusColor(String s) => s == 'Approved' || s == 'Reimbursed' ? C.green : (s == 'Rejected' || s == 'Cancelled' ? C.red : C.amber);

  @override
  Widget build(BuildContext context) {
    final pending = emp.leaves.where((l) => l.status == 'Pending').length;
    final approved = emp.leaves.where((l) => l.status == 'Approved').fold<int>(0, (a, l) => a + l.days);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        StatGrid([StatTile('Pending requests', '$pending'), StatTile('Approved days', '$approved')]),
        SectionCard(
          icon: Icons.event_busy_outlined,
          title: 'Apply for leave',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<String>(
              initialValue: type,
              isExpanded: true,
              decoration: plainField(),
              items: [for (final t in _leaveTypes) DropdownMenuItem(value: t, child: Text(t))],
              onChanged: (v) => setState(() => type = v ?? type),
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
            TextField(controller: reason, maxLines: 2, decoration: plainField(error: error.isEmpty ? null : error).copyWith(hintText: 'Reason')),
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
                  ? 'Your manager approves or rejects the request. The answer shows here once your phone has synced.'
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
                  Expanded(child: Text(l.type, style: const TextStyle(fontWeight: FontWeight.w800))),
                  Tag(l.status, _statusColor(l.status)),
                ]),
                const SizedBox(height: 4),
                Text('${l.from == l.to ? l.from : '${l.from} to ${l.to}'} · ${l.days} day${l.days == 1 ? '' : 's'}', style: TextStyle(color: C.sky, fontWeight: FontWeight.w700, fontSize: 12.5)),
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
const _tourCats = ['Travel / fuel', 'Food', 'Lodging', 'Toll / parking', 'Other'];

class _ToursTab extends StatefulWidget {
  final AppState state;
  const _ToursTab({required this.state});
  @override
  State<_ToursTab> createState() => _ToursTabState();
}

class _ToursTabState extends State<_ToursTab> {
  DateTime date = DateTime.now();
  String cat = _tourCats.first;
  final site = TextEditingController();
  final km = TextEditingController();
  final amount = TextEditingController();
  final notes = TextEditingController();
  String error = '';

  EmpData get emp => widget.state.emp;

  @override
  void dispose() {
    for (final c in [site, km, amount, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    final d = await showDatePicker(context: context, initialDate: date, firstDate: DateTime.now().subtract(const Duration(days: 120)), lastDate: DateTime.now());
    if (d != null) setState(() => date = d);
  }

  void _add() {
    final amt = double.tryParse(amount.text.trim()) ?? 0;
    if (site.text.trim().isEmpty) {
      setState(() => error = 'Enter the place or site visited.');
      return;
    }
    if (amt <= 0) {
      setState(() => error = 'Enter the amount.');
      return;
    }
    emp.addTour(TourBill(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      date: _ymd(date),
      site: site.text.trim(),
      category: cat,
      km: double.tryParse(km.text.trim()) ?? 0,
      amount: amt,
      notes: notes.text.trim(),
    ));
    for (final c in [site, km, amount, notes]) {
      c.clear();
    }
    setState(() => error = '');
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
            DropdownButtonFormField<String>(
              initialValue: cat,
              isExpanded: true,
              decoration: plainField(),
              items: [for (final t in _tourCats) DropdownMenuItem(value: t, child: Text(t))],
              onChanged: (v) => setState(() => cat = v ?? cat),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: km,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: plainField().copyWith(hintText: 'Distance (km)'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: plainField().copyWith(hintText: 'Amount (Rs.)'),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            TextField(controller: notes, decoration: plainField(error: error.isEmpty ? null : error).copyWith(hintText: 'Notes (optional)')),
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
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t.site, style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text('${t.date} · ${t.category}${t.km > 0 ? ' · ${fmt1(t.km)} km' : ''}', style: TextStyle(color: C.mute, fontSize: 12)),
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
            ),
          ),
      ],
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
