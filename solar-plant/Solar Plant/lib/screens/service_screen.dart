import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../models/inverter_models.dart';
import '../models/solar_models.dart';
import '../state/app_state.dart';

/// Service & Maintenance Tab — Dynamically adapts to the currently selected Inverter Plant!
class ServiceScreen extends StatefulWidget {
  final AppState state;
  const ServiceScreen({super.key, required this.state});

  @override
  State<ServiceScreen> createState() => _ServiceScreenState();
}

class _ServiceScreenState extends State<ServiceScreen> {
  final _notesCtrl = TextEditingController();
  final _costCtrl = TextEditingController(text: '0');
  String _serviceType = 'cleaning';

  // Live Roof Tilt Sensor (Mobile hardware accelerometer, gracefully simulated on Web/Desktop)
  StreamSubscription<AccelerometerEvent>? _accelSub;
  double _liveTiltDeg = 16.5;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      try {
        _accelSub = accelerometerEventStream().listen((e) {
          final norm = sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
          if (norm > 0.1 && mounted) {
            final tilt = (acos((e.z / norm).clamp(-1.0, 1.0)) * 180.0 / pi).clamp(0.0, 90.0);
            setState(() => _liveTiltDeg = double.parse(tilt.toStringAsFixed(1)));
          }
        });
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _accelSub?.cancel();
    _notesCtrl.dispose();
    _costCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final plants = state.visibleInverterPlants;
    final activePlant = state.activePlant;
    final cs = Theme.of(context).colorScheme;

    // Filter maintenance records strictly for the selected inverter plant (or general if none linked)
    final filteredLogs = state.maintenanceRecords.where((m) {
      if (activePlant == null) return true;
      return m.plantId == null || m.plantId == activePlant.id;
    }).toList();

    final optimalTilt = (state.weather.latitude.abs() * 0.87).clamp(10.0, 28.0);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Employee Multi-Inverter Selector (Service Tab updates dynamically based on Inverter Selection!)
        if (state.isEmployee && plants.isNotEmpty)
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: const Color(0xFF059669).withOpacity(0.45)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: DropdownButtonFormField<String>(
                value: activePlant?.id,
                decoration: const InputDecoration(
                  labelText: 'Active Service Plant (Changes Diagnostics & Logs Below)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: plants
                    .map((p) => DropdownMenuItem(
                          value: p.id,
                          child: Text('${p.plantName} (${p.brandLabel} · ${p.installedCapacityKwp} kWp)'),
                        ))
                    .toList(),
                onChanged: (id) {
                  if (id != null) state.selectEmployeePlant(id);
                },
              ),
            ),
          ),
        const SizedBox(height: 10),

        // Selected Inverter Diagnostics & Warranty Card
        Card(
          elevation: 0,
          color: const Color(0xFF0F2942),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.build_circle_rounded, color: Color(0xFF6EE7B7), size: 24),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        activePlant != null ? '${activePlant.plantName} — O&M Service' : 'Solar Plant Service & Diagnostics',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  activePlant != null
                      ? formatInverterModelAndSpec(activePlant)
                      : 'Link an inverter to synchronize live service health & serial diagnostics.',
                  style: const TextStyle(color: Color(0xFF6EE7B7), fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                if (activePlant != null) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      _WhiteBadge('S/N: ${activePlant.inverterSerial ?? 'N/A'}'),
                      _WhiteBadge('Temp: ${activePlant.extendedTelemetry?.inverterTempC?.toStringAsFixed(1) ?? 'Normal'} °C'),
                      _WhiteBadge('Grid: ${activePlant.extendedTelemetry?.gridVoltageV?.toStringAsFixed(0) ?? '230'} V'),
                      _WhiteBadge('Status: ${activePlant.extendedTelemetry?.inverterStatusText ?? 'Online'}'),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Live South Tilt & Angle Pitch Gauge
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.explore_rounded, color: Color(0xFF059669), size: 32),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Live Roof Pitch & South Orientation Sensor', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                      Text(
                        'Measured Tilt: ${_liveTiltDeg.toStringAsFixed(1)}°  |  Optimal South Tilt for ${state.weather.city}: ${optimalTilt.toStringAsFixed(1)}° (180° Azimuth)',
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Log New Maintenance / Cleaning Entry
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Record Panel Cleaning / O&M Service', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _serviceType,
                        decoration: const InputDecoration(labelText: 'Service Type', border: OutlineInputBorder(), isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'cleaning', child: Text('Panel Water Wash')),
                          DropdownMenuItem(value: 'inspection', child: Text('Electrical / Inverter Audit')),
                          DropdownMenuItem(value: 'repair', child: Text('Fault / Breaker Repair')),
                        ],
                        onChanged: (v) => setState(() => _serviceType = v ?? 'cleaning'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _costCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Cost (₹)', border: OutlineInputBorder(), isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _notesCtrl,
                  decoration: const InputDecoration(labelText: 'Technician Notes / Observations', border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () async {
                    if (_notesCtrl.text.trim().isEmpty) return;
                    await state.addMaintenanceRecord(MaintenanceRecord(
                      id: 'mnt_${DateTime.now().millisecondsSinceEpoch}',
                      date: DateFormat('dd MMM yyyy').format(DateTime.now()),
                      type: _serviceType,
                      notes: _notesCtrl.text.trim(),
                      costInr: double.tryParse(_costCtrl.text) ?? 0,
                      plantId: activePlant?.id,
                    ));
                    _notesCtrl.clear();
                    _costCtrl.text = '0';
                  },
                  icon: const Icon(Icons.add_task_rounded),
                  label: const Text('Save Service Log'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        const Text('Service & Maintenance History', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
        const SizedBox(height: 8),
        if (filteredLogs.isEmpty)
          const Text('No service records logged for this inverter yet.', style: TextStyle(fontSize: 12, color: Colors.grey))
        else
          ...filteredLogs.map((rec) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    rec.type == 'cleaning'
                        ? Icons.water_drop_rounded
                        : (rec.type == 'repair' ? Icons.handyman_rounded : Icons.fact_check_rounded),
                    color: const Color(0xFF059669),
                  ),
                  title: Text('${rec.type.toUpperCase()} · ${rec.date}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  subtitle: Text(rec.notes, style: const TextStyle(fontSize: 12)),
                  trailing: Text(rec.costInr > 0 ? '₹${rec.costInr.round()}' : 'Free CMC', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              )),
      ],
    );
  }
}

class _WhiteBadge extends StatelessWidget {
  final String text;
  const _WhiteBadge(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}
