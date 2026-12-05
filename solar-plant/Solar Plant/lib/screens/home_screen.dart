import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/inverter_models.dart';
import '../state/app_state.dart';
import '../widgets/employee_workspaces.dart';
import '../widgets/settings_and_profile_dialogs.dart';

class HomeScreen extends StatelessWidget {
  final AppState state;
  final VoidCallback onOpenInverterSync;
  final VoidCallback? onSwitchToInvertersTab;

  const HomeScreen({
    super.key,
    required this.state,
    required this.onOpenInverterSync,
    this.onSwitchToInvertersTab,
  });

  @override
  Widget build(BuildContext context) {
    return state.isEmployee
        ? _EmployeeHomeView(
            state: state,
            onOpenInverterSync: onOpenInverterSync,
            onSwitchToInvertersTab: onSwitchToInvertersTab,
          )
        : _CustomerHomeView(
            state: state,
            onOpenInverterSync: onOpenInverterSync,
          );
  }
}

/// CUSTOMER HOME:
/// - Shows N/A on all 4 KPI cards until customer connects their SINGLE inverter.
/// - Once connected, synchronizes all 4 cards live from that single inverter.
/// - NO USC History on Home screen.
class _CustomerHomeView extends StatelessWidget {
  final AppState state;
  final VoidCallback onOpenInverterSync;

  const _CustomerHomeView({required this.state, required this.onOpenInverterSync});

  @override
  Widget build(BuildContext context) {
    final plant = state.customerInverterPlant;
    final hasLive = plant != null && plant.hasSyncedData;
    final weather = state.weather;
    final tariff = state.estimatorInputs.tariffPerKwh;
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

    final potentialGainVal = hasLive ? '${plant.todayGenKwh.toStringAsFixed(1)} kWh' : 'N/A';
    final potentialSub = hasLive ? 'Live: ${plant.livePowerKw.toStringAsFixed(2)} kW' : 'Connect Inverter';

    final actualUsageVal = hasLive
        ? (plant.todayUsageKwh != null ? '${plant.todayUsageKwh!.toStringAsFixed(1)} kWh' : 'N/A')
        : 'N/A';
    final usageSub = hasLive
        ? (plant.hasSmartMeter ? 'Smart Meter Synced' : 'No Smart Meter')
        : 'Awaiting Sync';

    final gridDeficitVal = hasLive
        ? (plant.todayExportKwh != null
            ? '${plant.todayExportKwh!.toStringAsFixed(1)} kWh Exp'
            : (plant.todayImportKwh != null ? '${plant.todayImportKwh!.toStringAsFixed(1)} kWh Imp' : '0.0 kWh'))
        : 'N/A';
    final gridSub = hasLive ? 'Net Metering Flow' : 'Awaiting Sync';

    final financialVal = hasLive ? inr.format(plant.todayGenKwh * tariff) : 'N/A';
    final financialSub = hasLive ? '@ ₹${tariff.toStringAsFixed(1)} / kWh' : 'Awaiting Sync';

    return RefreshIndicator(
      onRefresh: () async {
        await state.refreshWeather();
        await state.refreshActiveInverterNow();
      },
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _WeatherBannerCard(state: state),
          const SizedBox(height: 12),

          // 4 Customer KPI Cards (Exact N/A until Single Inverter Synced)
          GridView.count(
            crossAxisCount: MediaQuery.of(context).size.width > 640 ? 4 : 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.38,
            children: [
              _KpiCard(
                title: 'Potential Gain',
                value: potentialGainVal,
                subtitle: potentialSub,
                icon: Icons.wb_sunny_rounded,
                accent: const Color(0xFF059669),
              ),
              _KpiCard(
                title: 'Actual Usage',
                value: actualUsageVal,
                subtitle: usageSub,
                icon: Icons.electrical_services_rounded,
                accent: Colors.blue.shade700,
              ),
              _KpiCard(
                title: 'Grid Flow',
                value: gridDeficitVal,
                subtitle: gridSub,
                icon: Icons.swap_horiz_rounded,
                accent: Colors.amber.shade800,
              ),
              _KpiCard(
                title: 'Financial Value',
                value: financialVal,
                subtitle: financialSub,
                icon: Icons.currency_rupee_rounded,
                accent: Colors.teal.shade700,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Single Customer Inverter Status Card
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withOpacity(0.6)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        hasLive ? Icons.verified_rounded : Icons.link_off_rounded,
                        color: hasLive ? const Color(0xFF059669) : Colors.amber.shade800,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          hasLive ? plant.plantName : 'Connect Your Solar Inverter',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: onOpenInverterSync,
                        icon: Icon(hasLive ? Icons.swap_horiz_rounded : Icons.link_rounded, size: 18),
                        label: Text(hasLive ? 'Change' : 'Connect'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (!hasLive)
                    const Text(
                      'Link your single solar inverter via Manufacturer Portal Login or API Key to synchronize live power generation, daily earnings, profile inverter specs, and O&M alerts.',
                      style: TextStyle(fontSize: 12.5, color: Colors.grey),
                    )
                  else ...[
                    Text(
                      formatInverterModelAndSpec(plant),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF059669)),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        _Tag('Capacity: ${plant.installedCapacityKwp.toStringAsFixed(2)} kWp'),
                        _Tag('Live AC: ${plant.livePowerKw.toStringAsFixed(2)} kW'),
                        _Tag('Today: ${plant.todayGenKwh.toStringAsFixed(1)} kWh'),
                        if (plant.lifetimeKwh != null) _Tag('Lifetime: ${plant.lifetimeKwh!.round()} kWh'),
                        _Tag('Synced: ${plant.lastSyncedAtIst}'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: state.isSyncingInverter ? null : () => state.refreshActiveInverterNow(),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Sync Now'),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          onPressed: () => state.disconnectInverter(plant.id),
                          icon: Icon(Icons.link_off_rounded, size: 16, color: Colors.red.shade700),
                          label: Text('Disconnect', style: TextStyle(color: Colors.red.shade700)),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Live Sun Irradiance: ${weather.globalHorizontalIrradianceWpm2.round()} W/m² · Peak Sun Hours: ${weather.peakSunHoursEstimated} hrs',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11.5, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}

/// EMPLOYEE HOME:
/// - Distinct executive interface (NO Fleet Output card, NO USC History)
/// - Exact 4 Operational Cards: Attendance | Leads | Quick Estimator | Give a Quotation
/// - Dedicated O&M Alerts Console trigger opening Popup Modal (NOT Settings)
class _EmployeeHomeView extends StatelessWidget {
  final AppState state;
  final VoidCallback onOpenInverterSync;
  final VoidCallback? onSwitchToInvertersTab;

  const _EmployeeHomeView({
    required this.state,
    required this.onOpenInverterSync,
    this.onSwitchToInvertersTab,
  });

  @override
  Widget build(BuildContext context) {
    final alerts = state.buildLiveOmAlerts();
    final critCount = alerts.where((a) => a.severity == OmAlertSeverity.critical).length;
    final openShift = state.activeOpenAttendance;

    return RefreshIndicator(
      onRefresh: () async {
        await state.refreshWeather();
        await state.refreshActiveInverterNow();
      },
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _WeatherBannerCard(state: state),
          const SizedBox(height: 12),

          // Dedicated O&M Alerts Console Trigger -> Opens Popup Modal
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => OmAlertsPopupDialog(
                state: state,
                onOpenInverterConnect: onOpenInverterSync,
              ),
            ),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: critCount > 0
                      ? [Colors.red.shade800, Colors.red.shade600]
                      : [const Color(0xFF0F2942), const Color(0xFF1E3A5F)],
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.notifications_active_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'O&M Fleet Alerts Popup',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.5),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${alerts.length} Active Alert${alerts.length == 1 ? '' : 's'} ($critCount Critical) · ${state.employeeInverterPlants.length} Connected Plants',
                          style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.open_in_new_rounded, color: Colors.white70),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // EXACT 4 EMPLOYEE OPERATIONAL CARDS
          GridView.count(
            crossAxisCount: MediaQuery.of(context).size.width > 700 ? 4 : 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.08,
            children: [
              _EmployeeActionTile(
                title: 'Attendance',
                subtitle: openShift != null
                    ? 'Active since ${openShift.checkInTime}'
                    : 'Check-In, Leaves & Tour Bills',
                badge: '${state.attendanceRecords.length} Logs',
                icon: Icons.fingerprint_rounded,
                accent: const Color(0xFF059669),
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => AttendanceWorkspaceDialog(state: state),
                ),
              ),
              _EmployeeActionTile(
                title: 'Leads',
                subtitle: 'Site Surveys & Sales CRM',
                badge: '${state.leads.length} Leads',
                icon: Icons.groups_rounded,
                accent: Colors.blue.shade700,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => LeadsWorkspaceDialog(state: state),
                ),
              ),
              _EmployeeActionTile(
                title: 'Quick Estimator',
                subtitle: 'Instant Sizing + 10-Page PDF/Word',
                badge: 'DCR / Non-DCR',
                icon: Icons.calculate_rounded,
                accent: Colors.amber.shade800,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => QuotationWorkspaceDialog(state: state, isQuickEstimatorMode: true),
                ),
              ),
              _EmployeeActionTile(
                title: 'Give a Quotation',
                subtitle: 'Official Gen Solar Letterhead',
                badge: '${state.quotations.length} Quotes',
                icon: Icons.request_quote_rounded,
                accent: Colors.indigo.shade700,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => QuotationWorkspaceDialog(state: state, isQuickEstimatorMode: false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Quick Jump to Inverters Command Center
          OutlinedButton.icon(
            onPressed: onSwitchToInvertersTab ?? onOpenInverterSync,
            icon: const Icon(Icons.electric_bolt_rounded),
            label: Text('Manage All Connected Inverters (${state.employeeInverterPlants.length})'),
          ),
        ],
      ),
    );
  }
}

class _WeatherBannerCard extends StatelessWidget {
  final AppState state;
  const _WeatherBannerCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final w = state.weather;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F2942), Color(0xFF059669)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          const Icon(Icons.wb_sunny_rounded, color: Colors.amberAccent, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.isEmployee
                      ? 'Welcome, ${state.employeeProfile.fullName}'
                      : 'Welcome, ${state.customerProfile.customerName}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  '${w.city} · ${w.temperatureC.round()}°C · ${w.weatherDescription}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                Text(
                  'Peak Sun: ${w.peakSunHoursEstimated} hrs · Sunrise ${w.sunrise} / Sunset ${w.sunset}',
                  style: const TextStyle(color: Colors.white60, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Detect Live GPS Weather',
            onPressed: state.isRefreshingWeather ? null : () => state.refreshWeather(useGps: true),
            icon: state.isRefreshingWeather
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.my_location_rounded, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accent;

  const _KpiCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant.withOpacity(0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, color: accent, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(title, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
                ),
              ],
            ),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: accent)),
            Text(subtitle, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

class _EmployeeActionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String badge;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  const _EmployeeActionTile({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accent.withOpacity(0.38), width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: accent.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: accent, size: 22),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: accent.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(badge, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: accent)),
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(subtitle, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant), maxLines: 2),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  const _Tag(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.55),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}
