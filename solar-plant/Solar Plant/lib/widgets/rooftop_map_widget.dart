import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../services/weather_service.dart';

class RooftopObstruction {
  final String id;
  final LatLng center;
  final double heightFt;
  final double radiusMeters;

  const RooftopObstruction({
    required this.id,
    required this.center,
    this.heightFt = 8.0,
    this.radiusMeters = 2.4,
  });
}

class RooftopMapWidget extends StatefulWidget {
  final double initialLat;
  final double initialLng;
  final int panelWattageWp;
  final ValueChanged<double>? onUsableAreaChanged;
  final ValueChanged<int>? onClearPanelCountChanged;

  const RooftopMapWidget({
    super.key,
    required this.initialLat,
    required this.initialLng,
    this.panelWattageWp = 550,
    this.onUsableAreaChanged,
    this.onClearPanelCountChanged,
  });

  @override
  State<RooftopMapWidget> createState() => _RooftopMapWidgetState();
}

class _RooftopMapWidgetState extends State<RooftopMapWidget> {
  final MapController _mapController = MapController();
  late LatLng _center;
  LatLng? _liveGpsPoint;
  bool _locating = false;
  bool _obstructionMode = false;

  // Dynamic 6x8 South-facing mounting structure (6ft South side, 8ft North side)
  double _roofWidthMeters = 10.5;
  double _roofDepthMeters = 8.5;
  double _southSideFt = 6.0;
  double _northSideFt = 8.0;
  double _sunHour = 13.5; // 1:30 PM solar time for shadow simulation

  final List<RooftopObstruction> _obstructions = [];

  @override
  void initState() {
    super.initState();
    _center = LatLng(widget.initialLat, widget.initialLng);
  }

  /// Convert meter offsets to LatLng relative to rooftop center
  LatLng _offsetMeters(LatLng origin, double northM, double eastM) {
    final dLat = northM / 111320.0;
    final dLng = eastM / (111320.0 * cos(origin.latitude * pi / 180.0));
    return LatLng(origin.latitude + dLat, origin.longitude + dLng);
  }

  Future<void> _locateMeAndAutoSelectRoof() async {
    setState(() => _locating = true);
    final pos = await WeatherService.detectCurrentGpsPosition();
    if (!mounted) return;
    if (pos != null) {
      final pt = LatLng(pos.latitude, pos.longitude);
      setState(() {
        _liveGpsPoint = pt;
        _center = pt;
        _obstructions.clear();
      });
      _mapController.move(pt, 19.2);
    }
    setState(() => _locating = false);
  }

  void _handleMapTap(TapPosition tapPos, LatLng tapped) {
    if (_obstructionMode) {
      setState(() {
        _obstructions.add(RooftopObstruction(
          id: 'obs_${DateTime.now().millisecondsSinceEpoch}',
          center: tapped,
        ));
      });
    } else {
      // Auto-select building rooftop polygon centered on tapped building
      setState(() {
        _center = tapped;
        _obstructions.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final halfW = _roofWidthMeters / 2;
    final halfD = _roofDepthMeters / 2;

    // Auto-selected rectangular rooftop boundary polygon
    final roofPolygonPoints = [
      _offsetMeters(_center, halfD, -halfW),
      _offsetMeters(_center, halfD, halfW),
      _offsetMeters(_center, -halfD, halfW),
      _offsetMeters(_center, -halfD, -halfW),
    ];

    // Panel layout: strictly South-facing (180° azimuth), tilted from 8ft North down to 6ft South
    // Standard 550Wp panel footprint ~ 1.13m x 2.27m
    const panelW = 1.15;
    const panelH = 2.15;
    final cols = max(1, ((_roofWidthMeters - 1.0) / (panelW + 0.15)).floor());
    final rows = max(1, ((_roofDepthMeters - 1.2) / (panelH + 0.45)).floor());

    // Sun shadow cast direction vector based on solar hour
    final hourAngle = (_sunHour - 12.0) * 15.0 * pi / 180.0;
    final shadowNorthFactor = 0.65; // Northern hemisphere sun is south, shadow casts north
    final shadowEastFactor = -sin(hourAngle) * 1.4;

    final panelPolygons = <Polygon>[];
    int clearPanels = 0;
    int shadedPanels = 0;

    final startEast = -((cols * (panelW + 0.15)) / 2) + panelW / 2;
    final startNorth = -((rows * (panelH + 0.45)) / 2) + panelH / 2;

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final pCenterNorth = startNorth + r * (panelH + 0.45);
        final pCenterEast = startEast + c * (panelW + 0.15);
        final pCenter = _offsetMeters(_center, pCenterNorth, pCenterEast);

        bool isShaded = false;
        for (final obs in _obstructions) {
          final shadowCenter = _offsetMeters(
            obs.center,
            (obs.heightFt * 0.3048) * shadowNorthFactor,
            (obs.heightFt * 0.3048) * shadowEastFactor,
          );
          final dMeters = const Distance().as(LengthUnit.Meter, pCenter, shadowCenter);
          final directDist = const Distance().as(LengthUnit.Meter, pCenter, obs.center);
          if (dMeters <= obs.radiusMeters + 0.9 || directDist <= obs.radiusMeters * 0.75) {
            isShaded = true;
            break;
          }
        }

        if (isShaded) {
          shadedPanels++;
        } else {
          clearPanels++;
        }

        panelPolygons.add(
          Polygon(
            points: [
              _offsetMeters(pCenter, panelH / 2, -panelW / 2),
              _offsetMeters(pCenter, panelH / 2, panelW / 2),
              _offsetMeters(pCenter, -panelH / 2, panelW / 2),
              _offsetMeters(pCenter, -panelH / 2, -panelW / 2),
            ],
            // Green if zero shadow, Amber/Red if shaded by obstruction
            color: isShaded ? Colors.red.withOpacity(0.58) : const Color(0xFF10B981).withOpacity(0.68),
            borderColor: isShaded ? Colors.red.shade900 : const Color(0xFF065F46),
            borderStrokeWidth: 1.5,
          ),
        );
      }
    }

    // Shadow footprint polygons for visual clarity
    final shadowPolygons = <Polygon>[];
    for (final obs in _obstructions) {
      final sc = _offsetMeters(
        obs.center,
        (obs.heightFt * 0.3048) * shadowNorthFactor,
        (obs.heightFt * 0.3048) * shadowEastFactor,
      );
      final rad = obs.radiusMeters;
      shadowPolygons.add(
        Polygon(
          points: [
            _offsetMeters(sc, rad, -rad),
            _offsetMeters(sc, rad, rad),
            _offsetMeters(sc, -rad, rad),
            _offsetMeters(sc, -rad, -rad),
          ],
          color: Colors.black.withOpacity(0.32),
          borderColor: Colors.amber.shade700,
          borderStrokeWidth: 1.2,
        ),
      );
    }

    final roofSqft = (_roofWidthMeters * _roofDepthMeters * 10.7639).round();
    final clearKwp = (clearPanels * widget.panelWattageWp) / 1000.0;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.satellite_alt_rounded, color: Color(0xFF059669)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('HD Satellite Rooftop & Shadow Designer', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      Text('South-Facing 6×8 Structure · Green = Shadow-Free', style: TextStyle(fontSize: 11, color: Colors.grey)),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _locating ? null : _locateMeAndAutoSelectRoof,
                  icon: _locating
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.my_location_rounded, size: 16),
                  label: const Text('Live GPS'),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Mode Toggle Bar
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Auto-Select Building Roof'),
                  selected: !_obstructionMode,
                  onSelected: (_) => setState(() => _obstructionMode = false),
                ),
                ChoiceChip(
                  label: const Text('Mark Shadow Object / Tank'),
                  selected: _obstructionMode,
                  onSelected: (_) => setState(() => _obstructionMode = true),
                ),
                if (_obstructions.isNotEmpty)
                  ActionChip(
                    avatar: const Icon(Icons.clear_rounded, size: 16),
                    label: Text('Clear Obstructions (${_obstructions.length})'),
                    onPressed: () => setState(() => _obstructions.clear()),
                  ),
              ],
            ),
            const SizedBox(height: 10),

            // High-Resolution Satellite Map Viewport
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 290,
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter: _center,
                        initialZoom: 19.0,
                        maxZoom: 21.0,
                        onTap: _handleMapTap,
                      ),
                      children: [
                        TileLayer(
                          urlTemplate: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
                          userAgentPackageName: 'com.gensolar.solar_planner',
                          maxNativeZoom: 19,
                        ),
                        PolygonLayer(
                          polygons: [
                            Polygon(
                              points: roofPolygonPoints,
                              color: Colors.blue.withOpacity(0.14),
                              borderColor: Colors.lightBlueAccent,
                              borderStrokeWidth: 2.2,
                            ),
                            ...shadowPolygons,
                            ...panelPolygons,
                          ],
                        ),
                        MarkerLayer(
                          markers: [
                            if (_liveGpsPoint != null)
                              Marker(
                                point: _liveGpsPoint!,
                                width: 32,
                                height: 32,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.blue.shade600,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 3),
                                  ),
                                ),
                              ),
                            ..._obstructions.map(
                              (o) => Marker(
                                point: o.center,
                                width: 28,
                                height: 28,
                                child: const Icon(Icons.warning_rounded, color: Colors.amber, size: 24),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    // South Facing Compass Pill
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.72),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '180° SOUTH TILT · ${_southSideFt.toStringAsFixed(0)}ft S / ${_northSideFt.toStringAsFixed(0)}ft N',
                          style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Dynamic 6x8 Structure & Rooftop Sliders
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Roof Width: ${_roofWidthMeters.toStringAsFixed(1)} m', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                      Slider(
                        value: _roofWidthMeters,
                        min: 5.0,
                        max: 24.0,
                        onChanged: (v) {
                          setState(() => _roofWidthMeters = v);
                          widget.onUsableAreaChanged?.call(v * _roofDepthMeters * 10.7639);
                        },
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Roof Depth: ${_roofDepthMeters.toStringAsFixed(1)} m', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                      Slider(
                        value: _roofDepthMeters,
                        min: 4.5,
                        max: 20.0,
                        onChanged: (v) {
                          setState(() => _roofDepthMeters = v);
                          widget.onUsableAreaChanged?.call(_roofWidthMeters * v * 10.7639);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('South Leg: ${_southSideFt.toStringAsFixed(1)} ft  |  North Leg: ${_northSideFt.toStringAsFixed(1)} ft', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                      Slider(
                        value: _southSideFt,
                        min: 3.0,
                        max: 10.0,
                        onChanged: (v) => setState(() {
                          _southSideFt = v;
                          _northSideFt = v + 2.0; // maintains South tilt elevation differential
                        }),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sun Hour Shadow: ${_sunHour.toStringAsFixed(1)}:00', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                      Slider(
                        value: _sunHour,
                        min: 8.0,
                        max: 17.0,
                        onChanged: (v) => setState(() => _sunHour = v),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Summary KPI Bar
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withOpacity(0.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _MiniStat('Clear (Green)', '$clearPanels Panels', const Color(0xFF059669)),
                  _MiniStat('Shaded (Red)', '$shadedPanels Panels', Colors.red.shade700),
                  _MiniStat('Usable Roof', '$roofSqft sq.ft', cs.primary),
                  _MiniStat('Est. Capacity', '${clearKwp.toStringAsFixed(2)} kWp', Colors.amber.shade800),
                ],
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: () {
                widget.onUsableAreaChanged?.call(roofSqft.toDouble());
                widget.onClearPanelCountChanged?.call(clearPanels);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Applied $clearPanels shadow-free South panels ($roofSqft sq.ft) to Estimator.')),
                );
              },
              child: const Text('Apply Shadow-Free Panel Count to Estimator'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String val;
  final Color color;

  const _MiniStat(this.label, this.val, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
        const SizedBox(height: 2),
        Text(val, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
      ],
    );
  }
}
