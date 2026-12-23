import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/accounts.dart';
import '../core/admin_client.dart';
import '../core/server_client.dart';
import 'theme.dart';
import 'widgets.dart';

/// Admin Portal: people (customers and employees), the office position and a short overview.
/// Opened from the sign-in page after the admin PIN was accepted; everything is kept on the
/// laptop server, nothing is stored on this phone.
class AdminPortalPage extends StatefulWidget {
  final AdminClient client;
  const AdminPortalPage({super.key, required this.client});
  @override
  State<AdminPortalPage> createState() => _AdminPortalPageState();
}

class _AdminPortalPageState extends State<AdminPortalPage> {
  AdminOverview? data;
  String error = '';
  bool loading = true;
  String search = '';
  String roleFilter = 'all'; // all | customer | employee

  AdminClient get c => widget.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final d = await c.overview();
      if (!mounted) return;
      setState(() {
        data = d;
        loading = false;
      });
    } on ServerException catch (e) {
      if (!mounted) return;
      if (e.status == 401) {
        // the admin session ended: back to the sign-in page
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        loading = false;
        error = e.message;
      });
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _signOut() async {
    await c.logout();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _edit(AdminPerson? p) async {
    final saved = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => _PersonDialog(person: p),
    );
    if (saved == null) return;
    await _run(() => c.saveUser(saved), p == null ? 'Person added' : 'Saved');
  }

  Future<void> _toggleActive(AdminPerson p) async {
    await _run(() => c.saveUser({...p.raw, 'active': !p.active}), p.active ? 'Blocked ${p.mobile}' : 'Unblocked ${p.mobile}');
  }

  Future<void> _delete(AdminPerson p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this person?'),
        content: Text('${p.name.isEmpty ? p.mobile : p.name} (+91 ${p.mobile}) will not be able to sign in any more. Their records stay on the server.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: C.red, foregroundColor: Colors.white),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => c.deleteUser(p.mobile), 'Deleted ${p.mobile}');
  }

  Future<void> _run(Future<Object?> Function() job, String done) async {
    try {
      await job();
      if (!mounted) return;
      _toast(done);
      await _load();
    } on ServerException catch (e) {
      if (!mounted) return;
      if (e.status == 401) {
        Navigator.of(context).pop();
        return;
      }
      _toast(e.message);
    }
  }

  Widget _overview(AdminOverview d) {
    final free = d.storage['freeGb'];
    final total = d.storage['totalGb'];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      StatGrid([
        StatTile('Customers', '${d.customers}'),
        StatTile('Employees', '${d.employees}'),
        StatTile('Blocked', '${d.blocked}', hi: d.blocked > 0),
        StatTile('Leaves waiting', '${d.pendingLeaves}', hi: d.pendingLeaves > 0),
        StatTile('Tour bills waiting', '${d.pendingTours}', hi: d.pendingTours > 0),
        StatTile('Server', d.serverVersion.isEmpty ? '-' : 'v${d.serverVersion}'),
      ]),
      Panel(
        radius: 18,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Laptop storage', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            free is num && total is num ? '$free GB free of $total GB' : 'Not reported by this server',
            style: TextStyle(color: C.mute, fontSize: 13),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Panel(
        radius: 18,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Office for check-in', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            '${(d.office['label'] as String?) ?? 'Office'} · ${_num(d.office['lat'])}, ${_num(d.office['lng'])} · ${_num(d.office['radiusM'])} m',
            style: TextStyle(color: C.mute, fontSize: 13),
          ),
        ]),
      ),
    ]);
  }

  static String _num(Object? v) => v is num ? (v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(5)) : '-';

  Widget _people(AdminOverview d) {
    final q = search.trim().toLowerCase();
    final list = d.people.where((p) {
      if (roleFilter == 'customer' && p.isEmployee) return false;
      if (roleFilter == 'employee' && !p.isEmployee) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) || p.mobile.contains(q) || p.designation.toLowerCase().contains(q) || p.email.toLowerCase().contains(q);
    }).toList();
    Widget chip(String key, String label) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(label: Text(label), selected: roleFilter == key, onSelected: (_) => setState(() => roleFilter = key)),
        );
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        child: TextField(
          onChanged: (v) => setState(() => search = v),
          decoration: plainField().copyWith(hintText: 'Search name, mobile or designation', prefixIcon: const Icon(Icons.search, size: 20)),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Row(children: [chip('all', 'All ${d.people.length}'), chip('customer', 'Customers ${d.customers}'), chip('employee', 'Employees ${d.employees}')]),
      ),
      Expanded(
        child: list.isEmpty
            ? Center(child: Text('Nobody here yet. Tap "Add person".', style: TextStyle(color: C.mute)))
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) => _personRow(list[i]),
              ),
      ),
    ]);
  }

  Widget _personRow(AdminPerson p) {
    final sub = [
      '+91 ${p.mobile}',
      if (p.designation.isNotEmpty) p.designation else if (p.isEmployee) 'Employee' else 'Customer',
    ].join(' · ');
    return Panel(
      radius: 16,
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      onTap: () => _edit(p),
      child: Row(children: [
        CircleAvatar(
          radius: 19,
          backgroundColor: p.isEmployee ? C.chipBlue : C.chipSun,
          child: Icon(p.isEmployee ? Icons.badge_outlined : Icons.person_outline, size: 20, color: p.isEmployee ? C.sky : C.sun),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.name.isEmpty ? '(no name)' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
            const SizedBox(height: 2),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.mute, fontSize: 12.5)),
          ]),
        ),
        if (p.isManager) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.workspace_premium_outlined, size: 18, color: C.amber)),
        if (!p.active) Padding(padding: const EdgeInsets.only(right: 2), child: Text('Blocked', style: TextStyle(color: C.red, fontWeight: FontWeight.w800, fontSize: 12))),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (v) {
            if (v == 'edit') _edit(p);
            if (v == 'block') _toggleActive(p);
            if (v == 'delete') _delete(p);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'edit', child: Text('Edit')),
            PopupMenuItem(value: 'block', child: Text(p.active ? 'Block sign-in' : 'Allow sign-in')),
            const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.admin_panel_settings_outlined, size: 22),
            SizedBox(width: 8),
            Text('Admin Portal', style: TextStyle(fontWeight: FontWeight.w800)),
          ]),
          actions: [
            IconButton(tooltip: 'Refresh', onPressed: loading ? null : _load, icon: const Icon(Icons.refresh)),
            TextButton.icon(onPressed: _signOut, icon: const Icon(Icons.logout, size: 18), label: const Text('Sign out')),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Overview'), Tab(text: 'People'), Tab(text: 'Office')]),
        ),
        floatingActionButton: d == null
            ? null
            : Builder(
                builder: (ctx) => FloatingActionButton.extended(
                  onPressed: () => _edit(null),
                  backgroundColor: C.orange,
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Add person'),
                ),
              ),
        body: d == null
            ? Center(
                child: loading
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(error, textAlign: TextAlign.center, style: TextStyle(color: C.red, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _load, child: const Text('Try again')),
                        ]),
                      ),
              )
            : TabBarView(children: [
                RefreshIndicator(onRefresh: _load, child: _overview(d)),
                _people(d),
                _OfficeTab(office: d.office, client: c, onSaved: _load),
              ]),
      ),
    );
  }
}

/// Add or edit one person.
class _PersonDialog extends StatefulWidget {
  final AdminPerson? person;
  const _PersonDialog({required this.person});
  @override
  State<_PersonDialog> createState() => _PersonDialogState();
}

class _PersonDialogState extends State<_PersonDialog> {
  late String role = widget.person?.role ?? 'customer';
  late bool manager = widget.person?.isManager ?? false;
  late bool active = widget.person?.active ?? true;
  late final mobile = TextEditingController(text: widget.person?.mobile ?? '');
  late final name = TextEditingController(text: widget.person?.name ?? '');
  late final email = TextEditingController(text: widget.person?.email ?? '');
  late final designation = TextEditingController(text: widget.person?.designation ?? '');
  late final department = TextEditingController(text: widget.person?.department ?? '');
  late final branch = TextEditingController(text: widget.person?.branch ?? '');
  late final employeeId = TextEditingController(text: widget.person?.employeeId ?? '');
  late final usc = TextEditingController(text: widget.person?.usc ?? '');
  String err = '';

  bool get editing => widget.person != null;

  @override
  void dispose() {
    for (final c in [mobile, name, email, designation, department, branch, employeeId, usc]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final m = normalizeMobile(mobile.text);
    if (m.length != 10) {
      setState(() => err = 'Enter the 10-digit mobile number.');
      return;
    }
    if (name.text.trim().isEmpty) {
      setState(() => err = 'Enter the name.');
      return;
    }
    final out = <String, dynamic>{
      ...?widget.person?.raw,
      'role': role,
      'mobile': m,
      'name': name.text.trim(),
      'email': email.text.trim(),
      'active': active,
      if (role == 'employee') ...{
        'designation': designation.text.trim(),
        'department': department.text.trim(),
        'branch': branch.text.trim(),
        'employeeId': employeeId.text.trim(),
        'isManager': manager,
      } else
        'usc': usc.text.trim(),
    };
    Navigator.pop(context, out);
  }

  Widget _field(TextEditingController c, String label, {TextInputType? type, bool enabled = true, List<TextInputFormatter>? fmt, String? prefix}) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: TextField(
          controller: c,
          enabled: enabled,
          keyboardType: type,
          inputFormatters: fmt,
          decoration: plainField().copyWith(labelText: label, prefixText: prefix),
        ),
      );

  Widget _roleChip(String key, String label) => Expanded(
        child: Padding(
          padding: EdgeInsets.only(right: key == 'customer' ? 8 : 0),
          child: ChoiceChip(
            label: SizedBox(width: double.infinity, child: Text(label, textAlign: TextAlign.center)),
            selected: role == key,
            onSelected: editing ? null : (_) => setState(() => role = key),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(editing ? 'Edit person' : 'Add person', style: const TextStyle(fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [_roleChip('customer', 'Customer'), _roleChip('employee', 'Employee')]),
            _field(mobile, 'Mobile number', type: TextInputType.phone, enabled: !editing, prefix: '+91 ', fmt: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)]),
            _field(name, 'Name'),
            _field(email, 'Email (optional)', type: TextInputType.emailAddress),
            if (role == 'employee') ...[
              _field(designation, 'Designation'),
              _field(department, 'Department'),
              _field(branch, 'Branch'),
              _field(employeeId, 'Employee ID'),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Manager (can approve team requests)'), value: manager, onChanged: (v) => setState(() => manager = v)),
              ),
            ] else
              _field(usc, 'Service connection number (USC, optional)'),
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Allowed to sign in'), value: active, onChanged: (v) => setState(() => active = v)),
            ),
            if (err.isNotEmpty) Text(err, style: TextStyle(color: C.red, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// The one office position everybody checks in against.
class _OfficeTab extends StatefulWidget {
  final Map<String, dynamic> office;
  final AdminClient client;
  final Future<void> Function() onSaved;
  const _OfficeTab({required this.office, required this.client, required this.onSaved});
  @override
  State<_OfficeTab> createState() => _OfficeTabState();
}

class _OfficeTabState extends State<_OfficeTab> {
  late final label = TextEditingController(text: (widget.office['label'] as String?) ?? 'Office');
  late final lat = TextEditingController(text: _s(widget.office['lat']));
  late final lng = TextEditingController(text: _s(widget.office['lng']));
  late final radius = TextEditingController(text: _s(widget.office['radiusM'], '50'));
  String err = '';
  bool busy = false;

  static String _s(Object? v, [String d = '']) => v is num ? (v == v.roundToDouble() ? '${v.toInt()}' : '$v') : d;

  @override
  void dispose() {
    for (final c in [label, lat, lng, radius]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final eLat = validateNumText(lat.text, min: -90, max: 90, required: true);
    final eLng = validateNumText(lng.text, min: -180, max: 180, required: true);
    final eRad = validateNumText(radius.text, min: 10, max: 1000, required: true);
    final bad = eLat ?? eLng ?? eRad;
    if (bad != null) {
      setState(() => err = '${eLat != null ? 'Latitude' : eLng != null ? 'Longitude' : 'Radius'}: $bad');
      return;
    }
    setState(() {
      busy = true;
      err = '';
    });
    try {
      await widget.client.saveOffice(
        label: label.text.trim().isEmpty ? 'Office' : label.text.trim(),
        lat: double.parse(lat.text.trim()),
        lng: double.parse(lng.text.trim()),
        radiusM: double.parse(radius.text.trim()),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Office saved')));
      await widget.onSaved();
    } on ServerException catch (e) {
      if (mounted) setState(() => err = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _reset() async {
    setState(() => busy = true);
    try {
      await widget.client.clearOffice();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Back to the server default office')));
      await widget.onSaved();
    } on ServerException catch (e) {
      if (mounted) setState(() => err = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _f(TextEditingController c, String l, {bool number = true, String? suffix}) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: TextField(
          controller: c,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
          decoration: plainField().copyWith(labelText: l, suffixText: suffix),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      Panel(
        radius: 18,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Office for check-in', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 4),
          Text('Everybody checks in against this position. Phones receive it from the server.', style: TextStyle(color: C.mute, fontSize: 12.5)),
          _f(label, 'Name', number: false),
          _f(lat, 'Latitude'),
          _f(lng, 'Longitude'),
          _f(radius, 'Check-in radius', suffix: 'm'),
          if (err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err, style: TextStyle(color: C.red, fontSize: 12.5, fontWeight: FontWeight.w700))),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: busy ? null : _save,
            style: FilledButton.styleFrom(backgroundColor: C.orange, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(48)),
            child: const Text('Save office', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          TextButton(onPressed: busy ? null : _reset, child: const Text('Use the server default')),
        ]),
      ),
    ]);
  }
}
