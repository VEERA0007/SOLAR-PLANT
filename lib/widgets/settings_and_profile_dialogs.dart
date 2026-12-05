import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/inverter_models.dart';
import '../state/app_state.dart';
import 'alerts_panel.dart';

/// App-install Device Permissions Onboarding Dialog (Camera, Location, Storage, Notifications)
class PermissionsOnboardingDialog extends StatefulWidget {
  final AppState state;
  const PermissionsOnboardingDialog({super.key, required this.state});

  @override
  State<PermissionsOnboardingDialog> createState() => _PermissionsOnboardingDialogState();
}

class _PermissionsOnboardingDialogState extends State<PermissionsOnboardingDialog> {
  bool _requesting = false;
  Map<String, String> _statuses = {
    'Camera (Live Face Check-In)': 'Pending',
    'Location GPS (50m Geofence & Rooftop Map)': 'Pending',
    'Storage (PDF/Word Quotations & Attendance)': 'Pending',
    'Notifications (Live Inverter O&M Alerts)': 'Pending',
  };

  Future<void> _grantAll() async {
    setState(() => _requesting = true);
    if (!kIsWeb) {
      final results = await [
        Permission.camera,
        Permission.locationWhenInUse,
        Permission.storage,
        Permission.notification,
      ].request();
      setState(() {
        _statuses = {
          'Camera (Live Face Check-In)': results[Permission.camera]?.isGranted == true ? 'Granted' : 'Prompted',
          'Location GPS (50m Geofence & Rooftop Map)':
              results[Permission.locationWhenInUse]?.isGranted == true ? 'Granted' : 'Prompted',
          'Storage (PDF/Word Quotations & Attendance)':
              results[Permission.storage]?.isGranted == true ? 'Granted' : 'System Managed',
          'Notifications (Live Inverter O&M Alerts)':
              results[Permission.notification]?.isGranted == true ? 'Granted' : 'Prompted',
        };
      });
    } else {
      setState(() {
        _statuses = _statuses.map((k, _) => MapEntry(k, 'Browser Managed'));
      });
    }
    await widget.state.markPermissionsOnboardingDone();
    setState(() => _requesting = false);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.shield_rounded, color: Color(0xFF059669)),
          SizedBox(width: 8),
          Expanded(child: Text('Device Permissions Setup', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Gen Solar requires device permissions for Live Front-Camera Attendance, 50m Office GPS Geofence, Satellite Rooftop Mapping, and Quotation PDF/Word Exports.',
            style: TextStyle(fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          ..._statuses.entries.map((e) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline_rounded, size: 18, color: Color(0xFF059669)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(e.key, style: const TextStyle(fontSize: 12))),
                    Text(e.value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey)),
                  ],
                ),
              )),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await widget.state.markPermissionsOnboardingDone();
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Later'),
        ),
        FilledButton(
          onPressed: _requesting ? null : _grantAll,
          child: _requesting
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Allow All Permissions'),
        ),
      ],
    );
  }
}

/// Settings Dialog with 3 tabs: Display (Theme, Language, Text Size below Language, Auto-Sync, Permissions), Tariffs, Alerts
class SettingsDialog extends StatefulWidget {
  final AppState state;
  final int initialTab;
  final VoidCallback? onOpenInverterConnect;

  const SettingsDialog({
    super.key,
    required this.state,
    this.initialTab = 0,
    this.onOpenInverterConnect,
  });

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  late TextEditingController _importCtrl;
  late TextEditingController _exportCtrl;
  late TextEditingController _backendCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this, initialIndex: widget.initialTab.clamp(0, 2));
    _importCtrl = TextEditingController(text: widget.state.estimatorInputs.tariffPerKwh.toStringAsFixed(2));
    _exportCtrl = TextEditingController(text: widget.state.estimatorInputs.feedInTariffPerKwh.toStringAsFixed(2));
    _backendCtrl = TextEditingController(text: widget.state.backendBaseUrl);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _importCtrl.dispose();
    _exportCtrl.dispose();
    _backendCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
              child: Row(
                children: [
                  const Icon(Icons.settings_rounded, color: Color(0xFF059669)),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Application Settings', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
            TabBar(
              controller: _tabCtrl,
              tabs: const [
                Tab(text: 'Display'),
                Tab(text: 'Tariffs'),
                Tab(text: 'Alerts'),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  // DISPLAY TAB
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text('Appearance Theme', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 8),
                      SegmentedButton<ThemeMode>(
                        segments: const [
                          ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_rounded), label: Text('Light')),
                          ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_rounded), label: Text('Dark')),
                        ],
                        selected: {state.themeMode},
                        onSelectionChanged: (s) => state.setThemeMode(s.first),
                      ),
                      const SizedBox(height: 18),
                      const Text('Language', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: state.languageCode,
                        decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'en', child: Text('English (India)')),
                          DropdownMenuItem(value: 'te', child: Text('తెలుగు (Telugu)')),
                          DropdownMenuItem(value: 'hi', child: Text('हिन्दी (Hindi)')),
                        ],
                        onChanged: (v) {
                          if (v != null) state.setLanguage(v);
                        },
                      ),
                      const SizedBox(height: 18),
                      // TEXT SIZE DIRECTLY BELOW LANGUAGE (Exact user requirement)
                      const Text('Text Size (Auto-Fit Scale)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 8),
                      SegmentedButton<double>(
                        segments: const [
                          ButtonSegment(value: 0.88, label: Text('Small')),
                          ButtonSegment(value: 1.0, label: Text('Normal')),
                          ButtonSegment(value: 1.12, label: Text('Large')),
                          ButtonSegment(value: 1.24, label: Text('XL')),
                        ],
                        selected: {
                          [0.88, 1.0, 1.12, 1.24].reduce((a, b) => (a - state.textScale).abs() < (b - state.textScale).abs() ? a : b)
                        },
                        onSelectionChanged: (s) => state.setTextScale(s.first),
                      ),
                      const SizedBox(height: 18),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Live 60-Second Inverter Auto-Sync', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                        subtitle: const Text('Automatically polls live cloud generation & O&M status'),
                        value: state.autoSyncInverter,
                        onChanged: (v) => state.setAutoSyncInverter(v),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _backendCtrl,
                        decoration: InputDecoration(
                          labelText: 'Live Inverter & USC API Gateway URL',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.save_rounded),
                            onPressed: () {
                              state.setBackendBaseUrl(_backendCtrl.text);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('API Gateway URL saved.')),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => PermissionsOnboardingDialog(state: state),
                        ),
                        icon: const Icon(Icons.security_rounded),
                        label: const Text('Review Camera, Location & Storage Permissions'),
                      ),
                    ],
                  ),

                  // TARIFFS TAB
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text('Electricity Utility Tariffs', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _importCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Grid Import Tariff (₹ / kWh)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _exportCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Net-Metering Export Feed-In Rate (₹ / kWh)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () {
                          final imp = double.tryParse(_importCtrl.text) ?? 8.0;
                          final exp = double.tryParse(_exportCtrl.text) ?? 3.1;
                          state.updateEstimatorInputs(state.estimatorInputs.copyWith(
                            tariffPerKwh: imp,
                            feedInTariffPerKwh: exp,
                          ));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Electricity tariffs updated.')),
                          );
                        },
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('Save Tariffs'),
                      ),
                    ],
                  ),

                  // ALERTS TAB (Live Inverter-Synced O&M Alerts inside Settings)
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: LiveOmAlertsPanel(
                      state: state,
                      onOpenInverterConnect: () {
                        Navigator.of(context).pop();
                        widget.onOpenInverterConnect?.call();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dedicated O&M Alerts Popup Modal (Opened ONLY from Employee Home O&M Click — NOT Settings)
class OmAlertsPopupDialog extends StatelessWidget {
  final AppState state;
  final VoidCallback? onOpenInverterConnect;

  const OmAlertsPopupDialog({
    super.key,
    required this.state,
    this.onOpenInverterConnect,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 650),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
              decoration: BoxDecoration(
                color: Colors.red.shade700.withOpacity(0.1),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Row(
                children: [
                  Icon(Icons.notifications_active_rounded, color: Colors.red.shade700),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('O&M Live Fleet Alerts Console', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                        Text('Synchronized in real-time with connected inverters', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: LiveOmAlertsPanel(
                  state: state,
                  onOpenInverterConnect: () {
                    Navigator.of(context).pop();
                    onOpenInverterConnect?.call();
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Strictly READ-ONLY Customer Profile Dialog (NO Edit, NO Switch Role, Syncs Inverter Model & Spec)
class CustomerProfileDialog extends StatelessWidget {
  final AppState state;
  const CustomerProfileDialog({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final p = state.customerProfile;
    final plant = state.customerInverterPlant;
    final syncedModelSpec = plant != null
        ? formatInverterModelAndSpec(plant)
        : (p.inverterModel.isNotEmpty ? p.inverterModel : 'Not Connected — Link Inverter to Sync');

    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 660),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF0F2942), Color(0xFF059669)]),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 24,
                    backgroundColor: Colors.white24,
                    child: Icon(Icons.person_rounded, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.customerName, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                        Text('Customer · +91 ${p.mobileNumber}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const _ReadOnlyBanner('Profile records are read-only and verified by Gen Solar EPC.'),
                  const SizedBox(height: 12),
                  _ProfileSection('Synchronized Inverter & Plant Specs', [
                    _KvTile('Inverter Model & Specification', syncedModelSpec, highlight: plant != null),
                    _KvTile('Linked Plant Name', plant?.plantName ?? 'Not Connected'),
                    _KvTile('Installed Capacity', '${(plant?.installedCapacityKwp ?? p.systemCapacityKwp).toStringAsFixed(2)} kWp'),
                    _KvTile('Inverter Serial (S/N)', plant?.inverterSerial ?? 'N/A'),
                    _KvTile('Wi-Fi Logger S/N', plant?.loggerSerial ?? 'N/A'),
                    _KvTile('AC Phase / Grid', p.phaseType),
                    _KvTile('Solar PV Modules', p.panelBrand),
                  ]),
                  const SizedBox(height: 12),
                  _ProfileSection('Consumer Installation Record', [
                    _KvTile('Consumer / USC No.', p.consumerNumber),
                    _KvTile('Mobile Number', p.mobileNumber),
                    _KvTile('Email', p.email),
                    _KvTile('Site Address', '${p.address} (${p.pinCode})'),
                    _KvTile('Installation Date', p.installationDate),
                    _KvTile('Performance Warranty', '${p.warrantyYears} Years'),
                    _KvTile('Gen Solar Support', p.installerContact),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Strictly READ-ONLY Employee Profile Dialog with Full Ordered Reporting Hierarchy
class EmployeeProfileDialog extends StatelessWidget {
  final AppState state;
  const EmployeeProfileDialog({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final e = state.employeeProfile;
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 680),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF0F2942), Color(0xFF1D4ED8)]),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 26,
                    backgroundColor: Colors.white24,
                    child: Icon(Icons.badge_rounded, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.fullName, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                        Text('${e.designation} · ${e.employeeId}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const _ReadOnlyBanner('Employee HR profile and reporting hierarchy are read-only.'),
                  const SizedBox(height: 12),
                  _ProfileSection('Official Employee Details', [
                    _KvTile('Employee ID', e.employeeId),
                    _KvTile('Full Name', e.fullName),
                    _KvTile('Designation', e.designation, highlight: true),
                    _KvTile('Department', e.department),
                    _KvTile('Mobile Number', '+91 ${e.mobileNumber}'),
                    _KvTile('Official Email', e.email),
                    _KvTile('Branch / HQ', e.branch),
                    _KvTile('Reporting Manager', e.reportingManager),
                    _KvTile('Date of Joining', e.joiningDate),
                  ]),
                  const SizedBox(height: 14),
                  const Text('Reporting Hierarchy (Designation Order)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                  const SizedBox(height: 8),
                  ...e.hierarchy.map((node) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: node.isCurrentUser ? const Color(0xFF059669).withOpacity(0.12) : Colors.grey.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: node.isCurrentUser ? const Color(0xFF059669) : Colors.grey.withOpacity(0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: node.isCurrentUser ? const Color(0xFF059669) : const Color(0xFF0F2942),
                              child: Text('L${node.level}', style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${node.designation}${node.isCurrentUser ? ' (You)' : ''}',
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                  ),
                                  Text('${node.personName} · ${node.department}', style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Inverter Sync Hub Dialog (Manufacturer Portal Login + Official OpenAPI — NO Google Login option)
class InverterSyncDialog extends StatefulWidget {
  final AppState state;
  const InverterSyncDialog({super.key, required this.state});

  @override
  State<InverterSyncDialog> createState() => _InverterSyncDialogState();
}

class _InverterSyncDialogState extends State<InverterSyncDialog> {
  InverterBrandId _brand = InverterBrandId.soliscloud;
  bool _useApiMode = false;
  final _accountCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _keyIdCtrl = TextEditingController();
  final _keySecretCtrl = TextEditingController();
  final _stationIdCtrl = TextEditingController();
  final _plantNameCtrl = TextEditingController();
  final _capacityCtrl = TextEditingController(text: '3.3');
  String? _error;

  @override
  void dispose() {
    _accountCtrl.dispose();
    _passwordCtrl.dispose();
    _keyIdCtrl.dispose();
    _keySecretCtrl.dispose();
    _stationIdCtrl.dispose();
    _plantNameCtrl.dispose();
    _capacityCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    final cap = double.tryParse(_capacityCtrl.text) ?? 3.3;
    String? err;
    if (!_useApiMode) {
      if (_accountCtrl.text.trim().isEmpty || _passwordCtrl.text.isEmpty) {
        setState(() => _error = 'Enter your manufacturer portal account/email and password.');
        return;
      }
      err = await widget.state.connectInverterPortal(
        brand: _brand,
        account: _accountCtrl.text.trim(),
        password: _passwordCtrl.text,
        stationId: _stationIdCtrl.text.trim(),
        plantName: _plantNameCtrl.text.trim(),
        capacityKwp: cap,
      );
    } else {
      if (_keyIdCtrl.text.trim().isEmpty || _keySecretCtrl.text.trim().isEmpty) {
        setState(() => _error = 'Enter your official API Key ID and Key Secret.');
        return;
      }
      err = await widget.state.connectInverterApi(
        brand: _brand,
        keyId: _keyIdCtrl.text.trim(),
        keySecret: _keySecretCtrl.text.trim(),
        stationId: _stationIdCtrl.text.trim(),
        plantName: _plantNameCtrl.text.trim(),
        capacityKwp: cap,
      );
    }

    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err);
    } else {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(widget.state.isCustomer
              ? 'Your solar inverter is now connected and live-synced!'
              : 'Fleet inverter connected and added to live telemetry!'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.electric_bolt_rounded, color: Color(0xFF059669)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.isCustomer ? 'Connect Your Solar Inverter' : 'Connect Fleet Inverter Plant',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                ],
              ),
              if (state.isCustomer)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Customer accounts support 1 linked solar inverter. Connecting a new inverter replaces any previous connection and syncs your Home, Profile, and Alerts.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),

              // Brand Selector
              DropdownButtonFormField<InverterBrandId>(
                value: _brand,
                decoration: const InputDecoration(labelText: 'Inverter Manufacturer Cloud', border: OutlineInputBorder()),
                items: InverterBrandId.values
                    .map((b) => DropdownMenuItem(
                          value: b,
                          child: Text('${kInverterBrandShort[b]} — ${kInverterBrandSub[b]}', overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _brand = v);
                },
              ),
              const SizedBox(height: 12),

              // Mode Toggle (Website Portal Login vs API Integration — NO Google Login)
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, icon: Icon(Icons.language_rounded), label: Text('Manufacturer Portal Login')),
                  ButtonSegment(value: true, icon: Icon(Icons.key_rounded), label: Text('Official API Key')),
                ],
                selected: {_useApiMode},
                onSelectionChanged: (s) => setState(() => _useApiMode = s.first),
              ),
              const SizedBox(height: 12),

              if (!_useApiMode) ...[
                TextField(
                  controller: _accountCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Portal Account Email / Username',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _passwordCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Portal Password',
                    border: OutlineInputBorder(),
                  ),
                ),
              ] else ...[
                TextField(
                  controller: _keyIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'API Key ID / App ID',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _keySecretCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'API Key Secret / App Secret',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _stationIdCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Station ID (Optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _capacityCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Capacity (kWp)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _plantNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Custom Plant Label (Optional)',
                  border: OutlineInputBorder(),
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: Colors.red.shade700, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: state.isSyncingInverter ? null : _submit,
                icon: state.isSyncingInverter
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.sync_rounded),
                label: Text(state.isSyncingInverter ? 'Connecting Live Cloud...' : 'Connect & Sync Live Telemetry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadOnlyBanner extends StatelessWidget {
  final String text;
  const _ReadOnlyBanner(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.blueGrey.withOpacity(0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock_outline_rounded, size: 16, color: Colors.blueGrey),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 11.5, color: Colors.blueGrey))),
        ],
      ),
    );
  }
}

class _ProfileSection extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _ProfileSection(this.title, this.children);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withOpacity(0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const Divider(height: 14),
          ...children,
        ],
      ),
    );
  }
}

class _KvTile extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;
  const _KvTile(this.label, this.value, {this.highlight = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(label, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
                color: highlight ? const Color(0xFF059669) : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
