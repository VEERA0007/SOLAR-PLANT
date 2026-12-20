import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/backend_service.dart';
import '../core/fleet.dart';
import '../core/store.dart';
import 'inv_widgets.dart';
import 'theme.dart';
import 'widgets.dart';

/// Inverter connection window.
///
/// Customer: connects the one inverter that belongs to the customer.
/// Employee: adds a plant to the fleet (or edits [plant]); one portal account can bring in all
/// of its plants at once.
///
/// Connects with the manufacturer website login. A plant that was saved earlier with API
/// credentials still shows its API fields so it can be edited, but no new API connection is offered.
Future<void> showInverterSyncDialog(BuildContext context, AppState s, {FleetPlant? plant}) =>
    showDialog<void>(context: context, builder: (_) => _InverterSyncDialog(state: s, plant: plant));

class _InverterSyncDialog extends StatefulWidget {
  final AppState state;
  final FleetPlant? plant;
  const _InverterSyncDialog({required this.state, this.plant});
  @override
  State<_InverterSyncDialog> createState() => _InverterSyncDialogState();
}

class _InverterSyncDialogState extends State<_InverterSyncDialog> {
  late String authMode; // 'website' | 'api'
  late String brand;
  late String _savedBrand; // the make this inverter was opened with
  late final TextEditingController label, username, password, apiKey, apiSecret, stationId, loggerSn, inverterSn, customUrl;
  bool obscure = true;
  bool busy = false;
  String statusMsg = '';
  bool statusError = false;
  InverterSnapshot? shown; // newest snapshot for this dialog (spec + generation)
  List<StationRef> stations = const [];
  FleetPlant? current; // employee: the plant being edited / just added

  AppState get s => widget.state;
  bool get isEmp => s.isEmployee;
  String get _pwKey => isEmp ? 'pw_${current?.id ?? ''}' : 'pw_customer';
  String get _secKey => isEmp ? 'sec_${current?.id ?? ''}' : 'sec_customer';

  @override
  void initState() {
    super.initState();
    current = widget.plant;
    final c = isEmp ? (widget.plant?.cfg ?? InverterConfig()) : s.inverterCfg;
    authMode = c.authMode == 'api' ? 'api' : 'website';
    brand = kInverterBrands.any((b) => b.$1 == c.brand) ? c.brand : kInverterBrands.first.$1;
    _savedBrand = brand;
    label = TextEditingController(text: widget.plant?.label ?? '');
    username = TextEditingController(text: c.username);
    password = TextEditingController();
    apiKey = TextEditingController(text: c.apiKey);
    apiSecret = TextEditingController();
    stationId = TextEditingController(text: c.stationId);
    loggerSn = TextEditingController(text: c.loggerSerial);
    inverterSn = TextEditingController(text: c.inverterSerial);
    customUrl = TextEditingController(text: c.customEndpoint);
    shown = isEmp ? widget.plant?.snap : s.inverterSnap;
    stations = shown?.stations ?? const [];
  }

  @override
  void dispose() {
    for (final c in [label, username, password, apiKey, apiSecret, stationId, loggerSn, inverterSn, customUrl]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Only Solis and Polycab are listed; a plant that was saved with another make keeps its own entry so
  /// editing it does not switch its brand.
  List<(String id, String label, String portalUrl)> get _offered =>
      [for (final b in kInverterBrands) if (kOfferedInverterBrands.contains(b.$1) || b.$1 == _savedBrand) b];

  (String id, String label, String portalUrl) get _brandMeta =>
      kInverterBrands.firstWhere((b) => b.$1 == brand, orElse: () => kInverterBrands.first);

  InverterConfig _readConfig({String? station}) => InverterConfig(
        authMode: authMode,
        brand: brand,
        username: username.text.trim(),
        apiKey: apiKey.text.trim(),
        stationId: station ?? stationId.text.trim(),
        loggerSerial: loggerSn.text.trim(),
        inverterSerial: inverterSn.text.trim(),
        customEndpoint: customUrl.text.trim(),
      );

  void _say(String m, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      statusMsg = m;
      statusError = error;
    });
  }

  Future<({String pw, String secret})> _secrets() async {
    var pw = password.text;
    var sec = apiSecret.text;
    // editing a saved inverter: an empty box means "keep the saved one"
    if (pw.isEmpty && (isEmp ? current != null : true)) pw = await CredStore.read(_pwKey);
    if (sec.isEmpty && (isEmp ? current != null : true)) sec = await CredStore.read(_secKey);
    return (pw: pw, secret: sec);
  }

  Future<void> _syncNow() async {
    final cfg = _readConfig();
    final sec = await _secrets();
    if (authMode == 'website' && (cfg.username.isEmpty || sec.pw.isEmpty)) {
      _say('Enter your manufacturer website email/username and password.', error: true);
      return;
    }
    if (authMode == 'api' && cfg.customEndpoint.isEmpty && (cfg.apiKey.isEmpty || sec.secret.isEmpty)) {
      _say('Enter the API Key and Secret, or a custom HTTPS JSON API URL.', error: true);
      return;
    }
    setState(() {
      busy = true;
      statusMsg = 'Connecting to ${_brandMeta.$2}...';
      statusError = false;
    });

    final res = await BackendService.syncInverter(rawBaseUrl: s.prefs.backendUrl, config: cfg, password: sec.pw, apiSecret: sec.secret);
    if (!mounted) return;
    if (!(res.ok && res.snapshot != null)) {
      setState(() => busy = false);
      _say(res.error ?? 'Could not sync inverter data.', error: true);
      return;
    }
    final snap = res.snapshot!;
    if (isEmp) {
      final lbl = label.text.trim();
      if (current != null) {
        // editing a saved plant: update it in place
        current!.cfg = cfg;
        current!.snap = snap;
        current!.error = '';
        current!.checkedMs = DateTime.now().millisecondsSinceEpoch;
        if (lbl.isNotEmpty) current!.label = lbl;
        current!.dirty = true; // managers: the change goes to every manager's phone
        s.saveFleet();
        s.sharePlantsSoon();
      } else {
        final p = s.addPlant(cfg, snap, label: lbl);
        if (lbl.isNotEmpty && p.label != lbl) p.label = lbl;
        current = p;
        s.saveFleet();
      }
      s.selectPlant(current!.id);
      await CredStore.save('pw_${current!.id}', sec.pw);
      await CredStore.save('sec_${current!.id}', sec.secret);
    } else {
      s.inverterCfg = cfg;
      s.customerSyncError = '';
      s.customerCheckedMs = DateTime.now().millisecondsSinceEpoch;
      s.applyCustomerSnapshot(snap);
      await CredStore.save('pw_customer', sec.pw);
      await CredStore.save('sec_customer', sec.secret);
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      shown = snap;
      stations = snap.stations;
    });
    final n = snap.stations.length;
    final name = snap.plantName.isEmpty ? _brandMeta.$2 : snap.plantName;
    final live = '${snap.currentKw.toStringAsFixed(2)} kW live';
    _say(n > 1
        ? (isEmp
            ? 'Connected: $name · $live. Found $n connected plants — tap "Import All $n Plants" below!'
            : 'Connected: $name · $live. Found $n connected plants — tap yours below.')
        : 'Connected: $name · $live. Values refresh automatically.');
  }

  /// The plant on screen: the chosen station id, or (first login) the plant the portal opened.
  bool _isCurrent(StationRef st) {
    final id = stationId.text.trim();
    if (id.isNotEmpty) return st.id == id;
    final sn = shown;
    return sn != null && sn.plantName.isNotEmpty && st.name == sn.plantName;
  }

  /// A fleet plant of this same portal account that is the given station.
  FleetPlant? _fleetMatch(StationRef st) {
    for (final f in s.fleet) {
      if (f.cfg.brand != brand || f.cfg.username != username.text.trim()) continue;
      if (f.cfg.apiKey != apiKey.text.trim()) continue;
      if (f.cfg.stationId == st.id || (f.snap?.plantName.isNotEmpty == true && f.snap!.plantName == st.name)) return f;
    }
    return null;
  }

  /// "5.0 kWp · 2.10 kW live · 17.3 kWh today" for as much as is known about the plant.
  String _plantDetail(StationRef st) {
    double? kwp = st.kwp, live = st.liveKw, today = st.todayKwh;
    final snap = _isCurrent(st) ? shown : _fleetMatch(st)?.snap;
    if (snap != null) {
      if (snap.ratedKw > 0) kwp = snap.ratedKw;
      live = snap.currentKw;
      today = snap.todayKwh;
    }
    final parts = [
      if (kwp != null && kwp > 0) '${_n(kwp, 1)} kWp',
      if (live != null) '${_n(live, 2)} kW live',
      if (today != null) '${_n(today, 1)} kWh today',
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    return isEmp ? (_fleetMatch(st) != null ? 'Already added' : 'Tap to add this plant') : 'Tap to show this plant';
  }

  static String _n(double v, int d) => v.toStringAsFixed(d);

  /// Employee: brings in every plant found on this portal account.
  Future<void> _importAll() => _importPlants(stations);

  /// Employee: tapping one plant of the list adds that plant (a plant already added is only selected).
  Future<void> _pickPlant(StationRef st) async {
    if (!isEmp) {
      // customer: the chosen plant becomes the connected inverter
      stationId.text = st.id;
      await _syncNow();
      return;
    }
    final have = _fleetMatch(st);
    if (have != null) {
      s.selectPlant(have.id);
      _say('"${st.name.isEmpty ? st.id : st.name}" is already added. Open the Inverter tab to see it.');
      return;
    }
    await _importPlants([st]);
  }

  Future<void> _importPlants(List<StationRef> plants) async {
    final sec = await _secrets();
    final todo = [for (final st in plants) if (_fleetMatch(st) == null) st];
    if (todo.isEmpty) {
      _say('All plants on this account are already added.');
      return;
    }
    setState(() => busy = true);
    var added = 0;
    for (var i = 0; i < todo.length; i++) {
      _say('Adding plant ${i + 1} of ${todo.length}: ${todo[i].name}...');
      final cfg = _readConfig(station: todo[i].id);
      final res = await BackendService.syncInverter(rawBaseUrl: s.prefs.backendUrl, config: cfg, password: sec.pw, apiSecret: sec.secret);
      if (!mounted) return;
      if (res.ok && res.snapshot != null) {
        final p = s.addPlant(cfg, res.snapshot!, label: todo[i].name);
        await CredStore.save('pw_${p.id}', sec.pw);
        await CredStore.save('sec_${p.id}', sec.secret);
        added++;
      }
    }
    if (!mounted) return;
    setState(() => busy = false);
    _say(
      todo.length == 1
          ? (added == 1 ? 'Added "${todo.first.name.isEmpty ? todo.first.id : todo.first.name}". Open the Inverter tab to see it.' : 'Could not add that plant. Try again.')
          : 'Added $added of ${todo.length} plants. Open the Inverter tab to see them all.',
      error: added == 0,
    );
  }

  Widget _plantTile(StationRef st) {
    final sel = _isCurrent(st);
    final added = isEmp && !sel && _fleetMatch(st) != null;
    final snap = sel ? shown : _fleetMatch(st)?.snap;
    final dot = snap == null ? C.mute : statusColor(snap.plantStatus);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: sel ? C.orange.withValues(alpha: .12) : C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: sel ? C.orange : C.line, width: sel ? 1.6 : 1)),
        child: InkWell(
          key: ValueKey('plant-${st.id}'),
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          onTap: busy ? null : () => _pickPlant(st),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(children: [
              Container(width: 11, height: 11, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(st.name.isEmpty ? st.id : st.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 2),
                  Text(_plantDetail(st), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.mute, fontSize: 12.5)),
                ]),
              ),
              if (sel)
                Icon(Icons.check_circle, color: C.orange, size: 26)
              else if (added)
                Icon(Icons.check_circle_outline, color: C.green, size: 24)
              else
                Icon(Icons.chevron_right, color: C.mute),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _eye() => IconButton(
        onPressed: () => setState(() => obscure = !obscure),
        icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 19),
      );

  Future<void> _confirmRemove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEmp ? 'Remove this plant?' : 'Disconnect inverter?'),
        content: Text(isEmp
            ? (current?.sharedId.isNotEmpty == true ? 'This plant is shared with all managers. Removing it removes it for everyone.' : 'It will no longer appear in the Inverter tab or in alerts.')
            : 'Your inverter values on Home will show NA again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(isEmp ? 'Remove' : 'Disconnect', style: TextStyle(color: C.red))),
        ],
      ),
    );
    if (ok != true) return;
    if (isEmp && current != null) {
      await s.removePlant(current!.id);
    } else if (!isEmp) {
      s.clearInverter();
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final snap = shown;
    final connected = isEmp ? current != null : s.inverterSnap != null;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: h * .92),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 12),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: C.chipSun, shape: BoxShape.circle),
                child: Icon(Icons.electric_bolt, color: C.orange),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(isEmp ? (widget.plant == null ? 'Add inverter plant' : 'Inverter connection') : 'Inverter Live Sync',
                      style: const TextStyle(fontSize: 18.5, fontWeight: FontWeight.w800)),
                  Text('Manufacturer website login', style: TextStyle(color: C.mute, fontSize: 12.5)),
                ]),
              ),
              Material(
                color: C.chip,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.pop(context),
                  child: const SizedBox(width: 40, height: 40, child: Icon(Icons.close, size: 20)),
                ),
              ),
            ]),
          ),
          Divider(color: C.line, height: 1),
          Flexible(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              children: [
                SectionCard(
                  icon: Icons.solar_power_outlined,
                  title: 'Inverter Manufacturer',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey('inv_brand_$brand'),
                      initialValue: brand,
                      isExpanded: true,
                      decoration: plainField(),
                      items: [for (final b in _offered) DropdownMenuItem(value: b.$1, child: Text(b.$2))],
                      onChanged: (v) => setState(() => brand = v ?? brand),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => launchUrl(Uri.parse(_brandMeta.$3), mode: LaunchMode.externalApplication),
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: Text('Open ${_brandMeta.$2} Website'),
                      ),
                    ),
                  ]),
                ),
                if (authMode == 'website')
                  SectionCard(
                    icon: Icons.lock_outline,
                    title: 'Manufacturer Website Credentials',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const FieldLabel('Email / Username'),
                      TextField(controller: username, keyboardType: TextInputType.emailAddress, decoration: plainField()),
                      FieldLabel(connected ? 'Password (leave empty to keep the saved one)' : 'Password'),
                      TextField(controller: password, obscureText: obscure, decoration: plainField(suffix: _eye())),
                      const SizedBox(height: 8),
                      Text('The password is kept in the phone\'s encrypted storage so the values can refresh by themselves.', style: TextStyle(color: C.mute, fontSize: 11.5)),
                    ]),
                  )
                else
                  SectionCard(
                    icon: Icons.vpn_key_outlined,
                    title: 'API Integration Credentials',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const FieldLabel('API Key / Key ID / Bearer Token'),
                      TextField(controller: apiKey, decoration: plainField()),
                      FieldLabel(connected ? 'API Key Secret (leave empty to keep the saved one)' : 'API Key Secret'),
                      TextField(controller: apiSecret, obscureText: obscure, decoration: plainField(suffix: _eye())),
                      const FieldLabel('Station / Plant ID (Optional)'),
                      TextField(controller: stationId, decoration: plainField()),
                      const FieldLabel('Custom HTTPS JSON API Endpoint (Optional)'),
                      TextField(controller: customUrl, keyboardType: TextInputType.url, decoration: plainField()),
                    ]),
                  ),
                if (statusMsg.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (statusError ? C.red : C.green).withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: (statusError ? C.red : C.green).withValues(alpha: .45)),
                    ),
                    child: Text(statusMsg, style: TextStyle(color: statusError ? C.red : C.green, fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                // one portal account, several plants
                if (stations.length > 1)
                  SectionCard(
                    icon: Icons.apartment_outlined,
                    iconColor: C.orange,
                    title: 'All Connected Plants (${stations.length})',
                    tag: Tag('${stations.length} FOUND', C.green),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (isEmp) ...[
                        FilledButton.icon(
                          key: const ValueKey('import-all'),
                          onPressed: busy ? null : _importAll,
                          icon: const Icon(Icons.playlist_add_check, size: 22),
                          label: Text('Import All ${stations.length} Connected Plants', style: const TextStyle(fontWeight: FontWeight.w800)),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(50),
                            backgroundColor: const Color(0xFF0E9F6E),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      for (final st in stations) _plantTile(st),
                    ]),
                  ),
                if (snap != null) ...[
                  InverterSpecCard(snap: snap),
                  PlantGenerationCard(snap: snap),
                ],
                if (connected)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _confirmRemove,
                      icon: Icon(Icons.link_off, size: 18, color: C.red),
                      label: Text(isEmp ? 'Remove this plant' : 'Disconnect inverter', style: TextStyle(color: C.red)),
                    ),
                  ),
              ],
            ),
          ),
          Divider(color: C.line, height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Row(children: [
              Expanded(
                flex: 4,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  style: TextButton.styleFrom(
                    backgroundColor: C.chip,
                    foregroundColor: C.text,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 6,
                child: FilledButton.icon(
                  onPressed: busy ? null : _syncNow,
                  icon: busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                      : const Icon(Icons.sync, size: 20),
                  label: Text(busy ? 'Syncing...' : (connected ? 'Save & Sync Now' : 'Login & Sync Now'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: C.orange,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
