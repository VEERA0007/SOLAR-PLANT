import 'package:flutter/material.dart';
import '../models/inverter_models.dart';
import '../state/app_state.dart';

/// Employee Multi-Inverter Fleet Command Center
/// Selecting any connected inverter/plant dynamically updates ALL telemetry metrics below.
class EmployeeInvertersScreen extends StatelessWidget {
  final AppState state;
  final VoidCallback onOpenInverterConnect;

  const EmployeeInvertersScreen({
    super.key,
    required this.state,
    required this.onOpenInverterConnect,
  });

  @override
  Widget build(BuildContext context) {
    final plants = state.employeeInverterPlants;
    final selected = state.activePlant;
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Fleet Inverters Command Center', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
                  Text('Portal Login & Official API Integration · Multi-Plant Selection', style: TextStyle(fontSize: 11.5, color: Colors.grey)),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: onOpenInverterConnect,
              icon: const Icon(Icons.add_link_rounded, size: 18),
              label: const Text('Add Inverter'),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (plants.isEmpty)
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: cs.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.electric_bolt_rounded, size: 42, color: cs.onSurfaceVariant),
                  const SizedBox(height: 10),
                  const Text('No Fleet Inverters Connected Yet', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 6),
                  const Text(
                    'Connect SolisCloud, Solarman (Deye/V-Sole/KSolare/Polycab), Growatt, Sungrow, or GoodWe plants via Manufacturer Website Login or Official OpenAPI Credentials.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: Colors.grey),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: onOpenInverterConnect,
                    icon: const Icon(Icons.link_rounded),
                    label: const Text('Connect First Inverter Plant'),
                  ),
                ],
              ),
            ),
          )
        else ...[
          // Interactive Plant Selector Strip (Selecting any plant updates all values below)
          const Text('Select Connected Inverter / Plant', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 8),
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: plants.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final p = plants[idx];
                final isSel = selected?.id == p.id;
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => state.selectEmployeePlant(p.id),
                  child: Container(
                    width: 210,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isSel ? const Color(0xFF059669).withOpacity(0.14) : cs.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSel ? const Color(0xFF059669) : cs.outlineVariant,
                        width: isSel ? 1.8 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          p.plantName,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${p.brandLabel} · ${p.installedCapacityKwp.toStringAsFixed(1)} kWp · ${p.livePowerKw.toStringAsFixed(2)} kW',
                          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),

          if (selected != null) _SelectedPlantTelemetryCard(state: state, plant: selected),
        ],
      ],
    );
  }
}

class _SelectedPlantTelemetryCard extends StatelessWidget {
  final AppState state;
  final InverterPlantProfile plant;

  const _SelectedPlantTelemetryCard({required this.state, required this.plant});

  @override
  Widget build(BuildContext context) {
    final ext = plant.extendedTelemetry;
    final cs = Theme.of(context).colorScheme;
    final spec = formatInverterModelAndSpec(plant);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: cs.outlineVariant.withOpacity(0.65)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(plant.plantName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(spec, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF059669))),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh Live Data',
                  onPressed: state.isSyncingInverter ? null : () => state.refreshActiveInverterNow(),
                  icon: state.isSyncingInverter
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh_rounded),
                ),
                IconButton(
                  tooltip: 'Disconnect Plant',
                  onPressed: () => state.disconnectInverter(plant.id),
                  icon: Icon(Icons.delete_outline_rounded, color: Colors.red.shade700),
                ),
              ],
            ),
            const Divider(height: 20),

            // Live Generation & Power Grid
            GridView.count(
              crossAxisCount: MediaQuery.of(context).size.width > 640 ? 4 : 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.75,
              children: [
                _MetricBox('Live AC Power', '${plant.livePowerKw.toStringAsFixed(2)} kW', const Color(0xFF059669)),
                _MetricBox('Today Generation', '${plant.todayGenKwh.toStringAsFixed(1)} kWh', Colors.blue.shade700),
                _MetricBox('Installed Capacity', '${plant.installedCapacityKwp.toStringAsFixed(2)} kWp', Colors.amber.shade800),
                _MetricBox('Lifetime Yield', plant.lifetimeKwh != null ? '${plant.lifetimeKwh!.round()} kWh' : 'N/A', Colors.indigo.shade700),
                _MetricBox('Today Usage', plant.todayUsageKwh != null ? '${plant.todayUsageKwh!.toStringAsFixed(1)} kWh' : 'N/A', Colors.teal.shade700),
                _MetricBox('Grid Export', plant.todayExportKwh != null ? '${plant.todayExportKwh!.toStringAsFixed(1)} kWh' : 'N/A', const Color(0xFF059669)),
                _MetricBox('Grid Voltage', ext?.gridVoltageV != null ? '${ext!.gridVoltageV!.toStringAsFixed(1)} V' : 'N/A', Colors.deepPurple),
                _MetricBox('Inverter Temp', ext?.inverterTempC != null ? '${ext!.inverterTempC!.toStringAsFixed(1)} °C' : 'N/A', Colors.orange.shade800),
              ],
            ),
            const SizedBox(height: 14),

            // Hardware & Logger Specifications
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withOpacity(0.4),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  _SpecRow('Manufacturer Cloud', plant.brandLabel),
                  _SpecRow('Station ID', plant.stationId ?? 'N/A'),
                  _SpecRow('Inverter Serial (S/N)', plant.inverterSerial ?? 'N/A'),
                  _SpecRow('Wi-Fi Logger S/N', plant.loggerSerial ?? 'N/A'),
                  _SpecRow('Grid Frequency', ext?.gridFrequencyHz != null ? '${ext!.gridFrequencyHz!.toStringAsFixed(2)} Hz' : '50.0 Hz'),
                  _SpecRow('Status / Note', ext?.inverterStatusText ?? plant.statusNote ?? 'Online'),
                  _SpecRow('Last Synced', plant.lastSyncedAtIst),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricBox extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MetricBox(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}

class _SpecRow extends StatelessWidget {
  final String k;
  final String v;
  const _SpecRow(this.k, this.v);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
          Flexible(child: Text(v, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700), textAlign: TextAlign.end)),
        ],
      ),
    );
  }
}
