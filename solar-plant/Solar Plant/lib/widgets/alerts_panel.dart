import 'package:flutter/material.dart';
import '../models/inverter_models.dart';
import '../state/app_state.dart';

/// Shared Live O&M Alerts Panel used identically in:
/// 1) Settings -> Alerts tab (Customer: single inverter only; Employee: fleet-wide)
/// 2) Employee Home -> O&M Alerts Popup Modal
class LiveOmAlertsPanel extends StatefulWidget {
  final AppState state;
  final VoidCallback? onOpenInverterConnect;

  const LiveOmAlertsPanel({
    super.key,
    required this.state,
    this.onOpenInverterConnect,
  });

  @override
  State<LiveOmAlertsPanel> createState() => _LiveOmAlertsPanelState();
}

class _LiveOmAlertsPanelState extends State<LiveOmAlertsPanel> {
  String _selectedPlantFilter = 'all';
  String _severityFilter = 'all'; // all, critical, warning

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final cs = Theme.of(context).colorScheme;
    final plants = state.visibleInverterPlants;
    final allAlerts = state.buildLiveOmAlerts();

    // Customer is strictly locked to their single inverter (never shows multi-plant dropdown)
    final filteredAlerts = allAlerts.where((a) {
      if (state.isEmployee && _selectedPlantFilter != 'all' && a.plantId != _selectedPlantFilter) {
        return false;
      }
      if (_severityFilter == 'critical' && a.severity != OmAlertSeverity.critical) return false;
      if (_severityFilter == 'warning' && a.severity != OmAlertSeverity.warning) return false;
      return true;
    }).toList();

    final critCount = allAlerts.where((a) => a.severity == OmAlertSeverity.critical).length;
    final warnCount = allAlerts.where((a) => a.severity == OmAlertSeverity.warning).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top Live Sync Status Bar
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withOpacity(0.45),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: cs.outlineVariant.withOpacity(0.5)),
          ),
          child: Row(
            children: [
              Icon(
                plants.isEmpty ? Icons.sensors_off_rounded : Icons.sensors_rounded,
                color: plants.isEmpty
                    ? cs.onSurfaceVariant
                    : (critCount > 0 ? Colors.red.shade600 : const Color(0xFF059669)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.isCustomer
                          ? (plants.isEmpty
                              ? 'Single Inverter Not Linked'
                              : '${plants.first.plantName} · ${formatInverterModelShort(plants.first)}')
                          : 'Live Fleet Telemetry (${plants.length} Inverter${plants.length == 1 ? '' : 's'})',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      plants.isEmpty
                          ? (state.isCustomer
                              ? 'Connect your solar inverter to receive live alerts for your system.'
                              : 'Connect inverters in the Inverters tab to monitor O&M alerts.')
                          : '$critCount Critical · $warnCount Warning · Synced ${plants.first.lastSyncedAtIst}',
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (plants.isNotEmpty)
                IconButton(
                  tooltip: 'Refresh Live Telemetry',
                  onPressed: state.isSyncingInverter ? null : () => state.refreshActiveInverterNow(),
                  icon: state.isSyncingInverter
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (plants.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(
              children: [
                Icon(Icons.notifications_paused_rounded, size: 36, color: cs.onSurfaceVariant),
                const SizedBox(height: 8),
                Text(
                  state.isCustomer
                      ? 'No Inverter Connected Yet'
                      : 'No Fleet Inverters Connected',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                const SizedBox(height: 4),
                Text(
                  state.isCustomer
                      ? 'Your alerts are strictly bound to your single solar inverter. Link it now to monitor faults, voltage, temperature, and low generation.'
                      : 'Connect one or more plants via Portal Login or API to activate real-time fleet O&M alerts.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                if (widget.onOpenInverterConnect != null) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: widget.onOpenInverterConnect,
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: Text(state.isCustomer ? 'Connect My Inverter' : 'Connect Fleet Inverter'),
                  ),
                ],
              ],
            ),
          )
        else ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (state.isEmployee && plants.length > 1)
                DropdownButton<String>(
                  value: plants.any((p) => p.id == _selectedPlantFilter) ? _selectedPlantFilter : 'all',
                  isDense: true,
                  items: [
                    const DropdownMenuItem(value: 'all', child: Text('All Connected Plants')),
                    ...plants.map((p) => DropdownMenuItem(value: p.id, child: Text(p.plantName))),
                  ],
                  onChanged: (v) => setState(() => _selectedPlantFilter = v ?? 'all'),
                ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'all', label: Text('All')),
                  ButtonSegment(value: 'critical', label: Text('Critical')),
                  ButtonSegment(value: 'warning', label: Text('Warning')),
                ],
                selected: {_severityFilter},
                onSelectionChanged: (s) => setState(() => _severityFilter = s.first),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (filteredAlerts.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF059669).withOpacity(0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF059669).withOpacity(0.35)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified_rounded, color: Color(0xFF047857), size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'All Systems Operating Normally',
                          style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF065F46)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          state.isCustomer
                              ? 'Zero active faults, temperature warnings, or grid anomalies detected on your linked inverter.'
                              : 'No active O&M faults or performance anomalies matching the current filter.',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
            ...filteredAlerts.map((alert) {
              final isCrit = alert.severity == OmAlertSeverity.critical;
              final isAck = state.acknowledgedAlertIds.contains(alert.id);
              final accent = isCrit ? Colors.red.shade700 : Colors.amber.shade800;

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: accent.withOpacity(isAck ? 0.04 : 0.09),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: accent.withOpacity(isAck ? 0.25 : 0.45)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(isCrit ? Icons.error_rounded : Icons.warning_amber_rounded, color: accent, size: 18),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            alert.title,
                            style: TextStyle(fontWeight: FontWeight.w700, color: accent, fontSize: 13.5),
                          ),
                        ),
                        if (alert.metricValue != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: accent.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              alert.metricValue!,
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: accent),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${alert.plantName} (${alert.brandLabel} · ${alert.capacityKwp.toStringAsFixed(1)} kWp) · ${alert.detectedAtLabel}',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 6),
                    Text(alert.detail, style: const TextStyle(fontSize: 12.5)),
                    const SizedBox(height: 6),
                    Text(
                      'Recommended Action: ${alert.recommendedAction}',
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant, fontStyle: FontStyle.italic),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: isAck
                          ? const Text('Acknowledged', style: TextStyle(fontSize: 11.5, color: Color(0xFF047857), fontWeight: FontWeight.w600))
                          : OutlinedButton.icon(
                              onPressed: () => state.acknowledgeAlert(alert.id),
                              icon: const Icon(Icons.check_rounded, size: 16),
                              label: const Text('Acknowledge'),
                            ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ],
    );
  }
}
