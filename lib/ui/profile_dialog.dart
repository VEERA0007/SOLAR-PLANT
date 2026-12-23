import 'dart:convert';
import 'dart:io' show Directory, File;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../core/calc.dart';
import '../core/store.dart';
import 'inv_widgets.dart';
import 'photo.dart';
import 'photo_crop.dart';
import 'theme.dart';
import 'widgets.dart';

/// Profile. A customer's details come from the account record and from the connected inverter, so
/// they are read-only. An employee changes the photo and the personal details (date of birth, home
/// address, ...); the company's own record (designation, employee ID, ...) is not shown or edited here.
Future<void> showProfileDialog(BuildContext context, AppState s) =>
    showDialog<void>(context: context, builder: (_) => s.isEmployee ? _EmployeeProfile(state: s) : _CustomerProfile(state: s));

String fmtDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _or(String v) => v.trim().isEmpty ? 'NA' : v.trim();

Widget _shell(BuildContext context, {required Widget header, required List<Widget> body, TabController? tabs, List<String>? labels}) {
  final h = MediaQuery.of(context).size.height;
  return Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 560, maxHeight: h * .9),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 18, 16, 12), child: header),
        Divider(color: C.line, height: 1),
        if (tabs != null && labels != null) Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: PillTabs(controller: tabs, labels: labels)),
        Flexible(
          child: SizedBox(
            height: h * .56,
            child: tabs != null ? TabBarView(controller: tabs, children: body) : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), children: body),
          ),
        ),
        Divider(color: C.line, height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: TextButton(
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(backgroundColor: C.chip, foregroundColor: C.text, minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
            child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      ]),
    ),
  );
}

Widget _closeBtn(BuildContext context) => Material(
      color: C.chip,
      shape: const CircleBorder(),
      child: InkWell(customBorder: const CircleBorder(), onTap: () => Navigator.pop(context), child: const SizedBox(width: 42, height: 42, child: Icon(Icons.close, size: 20))),
    );

Widget _lockNote(String text) => Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: C.chipBlue, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Icon(Icons.lock_outline, size: 16, color: C.sky),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(color: C.sky, fontSize: 12))),
      ]),
    );

// =====================================================================================
// Customer
// =====================================================================================
class _CustomerProfile extends StatefulWidget {
  final AppState state;
  const _CustomerProfile({required this.state});
  @override
  State<_CustomerProfile> createState() => _CustomerProfileState();
}

class _CustomerProfileState extends State<_CustomerProfile> with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(length: 2, vsync: this);
  AppState get s => widget.state;

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = s.profile;
    final a = s.account;
    final snap = s.inverterSnap;
    final name = _or(a?.name.isNotEmpty == true ? a!.name : p.name);
    final owner = ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), children: [
      _lockNote('These details are fixed. Contact Gensolar to change them.'),
      SectionCard(
        child: Column(children: [
          InfoRow('Name', name),
          InfoRow('Service number (USC)', _or(a?.usc.isNotEmpty == true ? a!.usc : p.serviceNo)),
          InfoRow('Mobile', '+91 ${s.loginMobile}'),
          InfoRow('PIN code', _or(a?.pin.isNotEmpty == true ? a!.pin : p.pin)),
          InfoRow('Email', _or(a?.email.isNotEmpty == true ? a!.email : p.email)),
          InfoRow('Address', _or(a?.address.isNotEmpty == true ? a!.address : p.address)),
        ]),
      ),
    ]);

    final plant = ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), children: [
      _lockNote(snap == null ? 'Connect your inverter on Home to fill in the plant details.' : 'Plant details are read from your inverter portal.'),
      if (snap != null) InverterSpecCard(snap: snap) else SectionCard(
        icon: Icons.memory_outlined,
        title: 'Inverter model & specification',
        child: Column(children: const [
          InfoRow('Manufacturer', 'NA'),
          InfoRow('Model', 'NA'),
          InfoRow('Serial number', 'NA'),
          InfoRow('Rated power', 'NA'),
        ]),
      ),
      SectionCard(
        icon: Icons.solar_power_outlined,
        title: 'Plant',
        child: Column(children: [
          InfoRow('System capacity', snap != null && snap.ratedKw > 0 ? '${fmtTrim2(snap.ratedKw)} kWp' : 'NA'),
          InfoRow('Commissioned', _or(p.commission)),
          InfoRow('Warranty ends', p.warrantyEnds == null ? 'NA' : fmtDate(p.warrantyEnds!)),
          InfoRow('Lifetime generation', snap == null ? 'NA' : '${groupIndian(snap.totalKwh)} kWh'),
        ]),
      ),
    ]);

    return _shell(
      context,
      header: Row(children: [
        Container(
          width: 52,
          height: 52,
          decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3B82F6), Color(0xFF2563EB)])),
          child: const Icon(Icons.person_outline, color: Colors.white, size: 28),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name == 'NA' ? 'Customer profile' : name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800), overflow: TextOverflow.ellipsis),
            Text('Customer · +91 ${s.loginMobile}', style: TextStyle(color: C.mute, fontSize: 13)),
          ]),
        ),
        _closeBtn(context),
      ]),
      tabs: tabs,
      labels: const ['Owner', 'Plant'],
      body: [owner, plant],
    );
  }
}

// =====================================================================================
// Employee
// =====================================================================================
class _EmployeeProfile extends StatefulWidget {
  final AppState state;
  const _EmployeeProfile({required this.state});
  @override
  State<_EmployeeProfile> createState() => _EmployeeProfileState();
}

/// The personal details an employee can edit: key on the phone, label, keyboard.
const List<(String, String, TextInputType)> kPersonalFields = [
  ('email', 'Personal email', TextInputType.emailAddress),
  ('altMobile', 'Alternate mobile number', TextInputType.phone),
  ('address', 'Home address', TextInputType.streetAddress),
  ('blood', 'Blood group', TextInputType.text),
  ('emName', 'Emergency contact name', TextInputType.name),
  ('emPhone', 'Emergency contact number', TextInputType.phone),
];

class _EmployeeProfileState extends State<_EmployeeProfile> with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(length: 2, vsync: this);
  bool busy = false;
  String msg = '';
  String saved = '';
  late final Map<String, TextEditingController> fields = {
    'dob': TextEditingController(text: widget.state.emp.personal['dob'] ?? ''),
    for (final f in kPersonalFields) f.$1: TextEditingController(text: widget.state.emp.personal[f.$1] ?? ''),
  };

  AppState get s => widget.state;

  @override
  void dispose() {
    tabs.dispose();
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDob() async {
    final cur = _parseDob(fields['dob']!.text) ?? DateTime(1995, 1, 1);
    final d = await showDatePicker(context: context, initialDate: cur, firstDate: DateTime(1950), lastDate: DateTime.now(), helpText: 'Date of birth');
    if (d != null && mounted) setState(() => fields['dob']!.text = fmtDate(d));
  }

  DateTime? _parseDob(String v) {
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(v.trim());
    return m == null ? null : DateTime.tryParse('${m[3]}-${m[2]}-${m[1]}');
  }

  void _savePersonal() {
    FocusScope.of(context).unfocus();
    s.emp.setPersonal({for (final e in fields.entries) e.key: e.value.text});
    setState(() => saved = 'Saved on this phone.');
  }

  Future<void> _upload(ImageSource src) async {
    setState(() {
      busy = true;
      msg = '';
    });
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1600, imageQuality: 90, preferredCameraDevice: CameraDevice.front);
      if (x == null) return;
      final raw = await x.readAsBytes();
      if (!mounted) return;
      // the person chooses the part of the picture to keep
      final cropped = await showPhotoCrop(context, raw);
      if (cropped == null) return;
      String saved;
      if (kIsWeb) {
        saved = 'data:image/png;base64,${base64Encode(cropped)}';
      } else {
        final base = await getApplicationDocumentsDirectory();
        final dir = Directory('${base.path}/profile');
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final path = '${dir.path}/photo_${DateTime.now().millisecondsSinceEpoch}.png';
        await File(path).writeAsBytes(cropped);
        final old = s.emp.photo;
        saved = path;
        if (old.isNotEmpty && !old.startsWith('data:')) {
          try {
            File(old).deleteSync();
          } catch (_) {}
        }
      }
      s.emp.setPhoto(saved);
      if (mounted) setState(() => msg = 'Photo updated.');
    } catch (_) {
      if (mounted) setState(() => msg = 'Could not read the photo. Allow Camera / Photos in the phone Settings and try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _photoMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            subtitle: const Text('Then crop it'),
            onTap: () {
              Navigator.pop(ctx);
              _upload(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            subtitle: const Text('Then crop it'),
            onTap: () {
              Navigator.pop(ctx);
              _upload(ImageSource.gallery);
            },
          ),
          if (s.emp.photo.isNotEmpty)
            ListTile(
              leading: Icon(Icons.delete_outline, color: C.red),
              title: Text('Remove photo', style: TextStyle(color: C.red)),
              onTap: () {
                Navigator.pop(ctx);
                s.emp.setPhoto('');
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = s.account;
    final img = photoImage(s.emp.photo);
    final me = a?.designation ?? '';

    final details = ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), children: [
      SectionCard(
        icon: Icons.person_outline,
        title: 'Personal information',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('You can change these yourself.', style: TextStyle(color: C.mute, fontSize: 12.5)),
          const SizedBox(height: 10),
          _FieldLabel('Date of birth'),
          TextField(
            controller: fields['dob'],
            readOnly: true,
            onTap: _pickDob,
            decoration: plainField().copyWith(hintText: 'dd/mm/yyyy', suffixIcon: Icon(Icons.calendar_today_outlined, size: 18, color: C.mute)),
          ),
          for (final f in kPersonalFields) ...[
            const SizedBox(height: 10),
            _FieldLabel(f.$2),
            TextField(
              controller: fields[f.$1],
              keyboardType: f.$3,
              minLines: 1,
              maxLines: f.$1 == 'address' ? 3 : 1,
              textCapitalization: f.$1 == 'email' ? TextCapitalization.none : TextCapitalization.words,
              onChanged: (_) {
                if (saved.isNotEmpty) setState(() => saved = '');
              },
              decoration: plainField(),
            ),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _savePersonal,
            icon: const Icon(Icons.check_rounded, size: 20),
            label: const Text('Save', style: TextStyle(fontWeight: FontWeight.w800)),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: C.orange, foregroundColor: Colors.white),
          ),
          if (saved.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(saved, textAlign: TextAlign.center, style: TextStyle(color: C.green, fontWeight: FontWeight.w700, fontSize: 12.5))),
        ]),
      ),
    ]);

    final hier = ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), children: [
      Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('Who reports to whom, from the top', style: TextStyle(color: C.mute, fontWeight: FontWeight.w700, fontSize: 12.5))),
      for (var i = 0; i < s.hierarchy.length; i++)
        _HierRow(title: s.hierarchy[i].designation, name: s.hierarchy[i].name, level: i, last: i == s.hierarchy.length - 1, you: s.hierarchy[i].designation == me),
    ]);

    return _shell(
      context,
      header: Row(children: [
        GestureDetector(
          onTap: busy ? null : _photoMenu,
          child: Stack(clipBehavior: Clip.none, children: [
            CircleAvatar(radius: 32, backgroundColor: C.card2, backgroundImage: img, child: img == null ? Icon(Icons.person, size: 34, color: C.mute) : null),
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(color: C.orange, shape: BoxShape.circle, border: Border.all(color: C.card, width: 2)),
                child: busy ? const Padding(padding: EdgeInsets.all(5), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.photo_camera, size: 14, color: Colors.white),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text((a?.name.isNotEmpty ?? false) ? a!.name : 'Employee', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800), overflow: TextOverflow.ellipsis),
            Text(me.isEmpty ? '+91 ${s.loginMobile}' : '$me · +91 ${s.loginMobile}', style: TextStyle(color: C.mute, fontSize: 13), overflow: TextOverflow.ellipsis),
            if (msg.isNotEmpty) Text(msg, style: TextStyle(color: C.sky, fontSize: 12)),
          ]),
        ),
        _closeBtn(context),
      ]),
      tabs: tabs,
      labels: const ['Profile', 'Hierarchy'],
      body: [details, hier],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 4),
        child: Text(text, style: TextStyle(color: C.mute, fontWeight: FontWeight.w700, fontSize: 12)),
      );
}

class _HierRow extends StatelessWidget {
  final String title;
  final String name;
  final int level;
  final bool last, you;
  const _HierRow({required this.title, this.name = '', required this.level, required this.last, required this.you});

  @override
  Widget build(BuildContext context) {
    final c = you ? C.orange : C.sky;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 30,
          child: Column(children: [
            Container(width: 14, height: 14, margin: const EdgeInsets.only(top: 14), decoration: BoxDecoration(shape: BoxShape.circle, color: you ? c : Colors.transparent, border: Border.all(color: c, width: 2))),
            if (!last) Expanded(child: Container(width: 2, color: C.line)),
          ]),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: you ? c.withValues(alpha: .12) : C.card2, borderRadius: BorderRadius.circular(16), border: Border.all(color: you ? c : C.line)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: you ? c : null)),
                  if (name.isNotEmpty) Text(name, style: TextStyle(color: C.mute, fontSize: 12.5)),
                ]),
              ),
              Text('L${level + 1}', style: TextStyle(color: C.mute, fontSize: 11.5, fontWeight: FontWeight.w700)),
              if (you) ...[const SizedBox(width: 8), const Tag('You', Colors.orange)],
            ]),
          ),
        ),
      ]),
    );
  }
}
