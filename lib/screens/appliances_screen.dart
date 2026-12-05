import 'package:flutter/material.dart';
import '../models/solar_models.dart';
import '../state/app_state.dart';

class AppliancesScreen extends StatefulWidget {
  final AppState state;
  const AppliancesScreen({super.key, required this.state});

  @override
  State<AppliancesScreen> createState() => _AppliancesScreenState();
}

class _AppliancesScreenState extends State<AppliancesScreen> {
  final _nameCtrl = TextEditingController();
  final _wattsCtrl = TextEditingController(text: '250');
  final _hoursCtrl = TextEditingController(text: '4');

  @override
  void dispose() {
    _nameCtrl.dispose();
    _wattsCtrl.dispose();
    _hoursCtrl.dispose();
    super.dispose();
  }

  void _updateItem(int index, ApplianceItem updated) {
    final next = List<ApplianceItem>.from(widget.state.appliances);
    next[index] = updated;
    widget.state.updateAppliances(next);
  }

  void _addCustom() {
    if (_nameCtrl.text.trim().isEmpty) return;
    final next = List<ApplianceItem>.from(widget.state.appliances)
      ..add(ApplianceItem(
        id: 'app_${DateTime.now().millisecondsSinceEpoch}',
        name: _nameCtrl.text.trim(),
        watts: double.tryParse(_wattsCtrl.text) ?? 200,
        qty: 1,
        hoursPerDay: double.tryParse(_hoursCtrl.text) ?? 3,
        category: 'Custom',
      ));
    widget.state.updateAppliances(next);
    _nameCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final items = state.appliances;
    final totalDailyKwh = items.fold<double>(0, (s, e) => s + e.dailyKwh);
    final totalMonthlyKwh = totalDailyKwh * 30.0;
    final peakConnectedKw = items.fold<double>(0, (s, e) => s + e.connectedKw);
    final recommendedSolarKw = ((totalMonthlyKwh / 120.0) * 2).round() / 2.0;
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          elevation: 0,
          color: const Color(0xFF0F2942),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Home & Site Appliance Load Calculator', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _LoadStat('Daily Load', '${totalDailyKwh.toStringAsFixed(1)} kWh'),
                    _LoadStat('Monthly Load', '${totalMonthlyKwh.round()} kWh'),
                    _LoadStat('Connected Load', '${peakConnectedKw.toStringAsFixed(2)} kW'),
                    _LoadStat('Est. Solar', '${recommendedSolarKw.clamp(1.0, 500.0)} kWp'),
                  ],
                ),
                if (state.isEmployee) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
                    onPressed: () {
                      state.updateEstimatorInputs(state.estimatorInputs.copyWith(
                        monthlyUnits: totalMonthlyKwh.roundToDouble(),
                        monthlyBill: (totalMonthlyKwh * state.estimatorInputs.tariffPerKwh).roundToDouble(),
                      ));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Synced ${totalMonthlyKwh.round()} kWh/mo load to Estimator.')),
                      );
                    },
                    icon: const Icon(Icons.sync_rounded, size: 18),
                    label: const Text('Apply Calculated Load to Estimator'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Add Custom Appliance Card
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: 'Add Appliance', border: OutlineInputBorder(), isDense: true),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _wattsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Watts', border: OutlineInputBorder(), isDense: true),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _hoursCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Hrs/d', border: OutlineInputBorder(), isDense: true),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(onPressed: _addCustom, icon: const Icon(Icons.add_rounded)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Appliance List
        ...List.generate(items.length, (i) {
          final a = items[i];
          return Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: cs.outlineVariant.withOpacity(0.5)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                            Text('${a.watts.round()} W × ${a.qty} · ${a.hoursPerDay.toStringAsFixed(1)} hrs/day = ${a.dailyKwh.toStringAsFixed(2)} kWh/day', style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                            onPressed: a.qty > 0 ? () => _updateItem(i, a.copyWith(qty: a.qty - 1)) : null,
                          ),
                          Text('${a.qty}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline_rounded, size: 20, color: Color(0xFF059669)),
                            onPressed: () => _updateItem(i, a.copyWith(qty: a.qty + 1)),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Slider(
                    value: a.hoursPerDay.clamp(0.0, 24.0),
                    min: 0,
                    max: 24,
                    divisions: 48,
                    label: '${a.hoursPerDay.toStringAsFixed(1)} hrs',
                    onChanged: (v) => _updateItem(i, a.copyWith(hoursPerDay: v)),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _LoadStat extends StatelessWidget {
  final String label;
  final String value;
  const _LoadStat(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
      ],
    );
  }
}
