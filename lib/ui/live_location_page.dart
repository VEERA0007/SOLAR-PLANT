import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/address.dart';
import '../core/live_location.dart';
import '../core/store.dart';
import 'theme.dart';

Color qualityColor(Quality q) => switch (q) {
      Quality.excellent => const Color(0xFF16A34A),
      Quality.good => const Color(0xFF65A30D),
      Quality.fair => const Color(0xFFF59E0B),
      Quality.weak => const Color(0xFFE5484D),
    };

/// "±8 m" for a reading, "±1.2 km" when the phone is only giving a rough area.
String accuracyText(double m) => m >= 1000 ? '±${(m / 1000).toStringAsFixed(1)} km' : '±${m < 10 ? m.toStringAsFixed(1) : m.round().toString()} m';

/// Soft drop shadow for the floating buttons and the panel.
const _lift = [BoxShadow(color: Color(0x38000000), blurRadius: 12, offset: Offset(0, 3))];

String ageText(int? s) => s == null ? '' : (s < 2 ? 'Updated just now' : (s < 90 ? 'Updated $s s ago' : 'Updated ${s ~/ 60} min ago'));

/// Shows where the phone is, live: the position on a map with its accuracy circle, the street address,
/// the coordinates and how precise the reading is. The map follows the phone until you move it by hand;
/// the target button brings it back.
class LiveLocationPage extends StatefulWidget {
  final AppState state;

  /// Shared with the welcome card, so the address there is the one shown here. The page starts and stops it.
  final LiveLocation location;

  /// Where map tiles come from; null uses the internet. Tests pass a blank one.
  final TileProvider? tileProvider;
  const LiveLocationPage({super.key, required this.state, required this.location, this.tileProvider});

  /// Lets tests swap the map tiles for blank ones everywhere the page is opened from.
  @visibleForTesting
  static TileProvider? tilesOverride;

  @override
  State<LiveLocationPage> createState() => _LiveLocationPageState();
}

class _LiveLocationPageState extends State<LiveLocationPage> with WidgetsBindingObserver {
  final map = MapController();
  bool mapReady = false;
  bool follow = true;
  bool satellite = false;
  bool centred = false;

  LiveLocation get loc => widget.location;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    loc.addListener(_onLoc);
    // after this frame, so screens listening to the same object (the welcome card) are not told mid-build
    Future.microtask(() {
      if (mounted) loc.start();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // back from the phone's settings screen: try again
    if (s == AppLifecycleState.resumed && !loc.tracking && loc.state != LocState.starting) loc.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    loc.removeListener(_onLoc);
    loc.stop();
    super.dispose();
  }

  void _onLoc() {
    if (!mounted) return;
    setState(() {});
    final f = loc.fix;
    if (f == null || !mapReady) return;
    if (!centred) {
      centred = true;
      _move(f, zoom: f.accuracy > 150 ? 16.5 : 18.5);
    } else if (follow) {
      _move(f);
    }
  }

  void _move(Fix f, {double? zoom}) {
    try {
      map.move(LatLng(f.lat, f.lng), zoom ?? map.camera.zoom);
    } catch (_) {}
  }

  Widget _roundBtn(IconData icon, VoidCallback onTap, {Color? color, String? tip}) => Tooltip(
        message: tip ?? '',
        child: DecoratedBox(
          decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: _lift),
          child: Material(
            color: C.card,
            shape: const CircleBorder(),
            child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 44, height: 44, child: Icon(icon, color: color ?? C.text, size: 22))),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final f = loc.fix;
    final site = widget.state.site;
    final centre = f != null ? LatLng(f.lat, f.lng) : LatLng(site.lat, site.lon);
    final q = f == null ? null : qualityOf(f.accuracy);
    final blue = const Color(0xFF2563EB);
    return Scaffold(
      body: Stack(children: [
        FlutterMap(
          mapController: map,
          options: MapOptions(
            initialCenter: centre,
            initialZoom: f != null ? 18.5 : 15,
            maxZoom: 21,
            onMapReady: () {
              mapReady = true;
              final c = loc.fix;
              if (c != null) {
                centred = true;
                _move(c, zoom: c.accuracy > 150 ? 16.5 : 18.5);
              }
            },
            onPositionChanged: (cam, hasGesture) {
              if (hasGesture && follow && mounted) setState(() => follow = false);
            },
          ),
          children: [
            TileLayer(
              key: ValueKey(satellite),
              urlTemplate: satellite ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}' : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.gensolar.solar_plant',
              tileProvider: widget.tileProvider ?? LiveLocationPage.tilesOverride,
              maxNativeZoom: 19,
              maxZoom: 21,
            ),
            if (f != null)
              CircleLayer(circles: [
                CircleMarker(
                  point: LatLng(f.lat, f.lng),
                  radius: f.accuracy.clamp(2.0, 5000.0).toDouble(),
                  useRadiusInMeter: true,
                  color: qualityColor(q!).withValues(alpha: .16),
                  borderColor: qualityColor(q).withValues(alpha: .7),
                  borderStrokeWidth: 1.5,
                ),
              ]),
            if (f != null)
              MarkerLayer(markers: [
                Marker(
                  point: LatLng(f.lat, f.lng),
                  width: 28,
                  height: 28,
                  child: Container(
                    key: const ValueKey('me-dot'),
                    decoration: BoxDecoration(color: blue, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)]),
                  ),
                ),
              ]),
          ],
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              _roundBtn(Icons.arrow_back, () => Navigator.of(context).maybePop(), tip: 'Back'),
              const Spacer(),
              _roundBtn(satellite ? Icons.map_outlined : Icons.satellite_alt_outlined, () => setState(() => satellite = !satellite), tip: satellite ? 'Street map' : 'Satellite'),
            ]),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  _roundBtn(
                    follow ? Icons.my_location : Icons.location_searching,
                    () {
                      setState(() => follow = true);
                      if (loc.fix != null) _move(loc.fix!);
                    },
                    color: follow ? blue : C.text,
                    tip: 'Follow my location',
                  ),
                  const SizedBox(height: 10),
                  _InfoPanel(loc: loc, onRetry: _retry),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  void _retry() {
    switch (loc.state) {
      case LocState.serviceOff:
      case LocState.deniedForever:
        loc.openSettings();
      default:
        loc.start();
    }
  }
}

class _InfoPanel extends StatelessWidget {
  final LiveLocation loc;
  final VoidCallback onRetry;
  const _InfoPanel({required this.loc, required this.onRetry});

  String _share(Fix f, Address a) => '${a.line}\n${f.lat.toStringAsFixed(6)}, ${f.lng.toStringAsFixed(6)} (${accuracyText(f.accuracy)})\nhttps://www.google.com/maps/search/?api=1&query=${f.lat},${f.lng}';

  @override
  Widget build(BuildContext context) {
    final f = loc.fix;
    final a = f == null ? null : (loc.address ?? (loc.addressTried && !loc.addressLoading ? coordinateAddress(f.lat, f.lng) : null));
    final q = f == null ? null : qualityOf(f.accuracy);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), boxShadow: _lift),
      child: Material(
      color: C.card,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (f == null) _Status(loc: loc, onRetry: onRetry),
          if (f != null) ...[
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: const Color(0xFF2563EB).withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.place, color: Color(0xFF2563EB), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: a == null
                    ? Text('Finding the street address…', key: const ValueKey('addr-loading'), style: TextStyle(color: C.mute, fontWeight: FontWeight.w600))
                    : SelectableText(a.line, key: const ValueKey('addr'), style: TextStyle(color: C.text, fontWeight: FontWeight.w800, fontSize: 15, height: 1.3)),
              ),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: qualityColor(q!), shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Text('${accuracyText(f.accuracy)} · ${qualityLabel(q)}', key: const ValueKey('accuracy'), style: TextStyle(color: C.text, fontWeight: FontWeight.w800, fontSize: 13)),
              ]),
              Text('${f.lat.toStringAsFixed(6)}, ${f.lng.toStringAsFixed(6)}', key: const ValueKey('coords'), style: TextStyle(color: C.mute, fontSize: 12.5)),
              _AgeText(loc: loc),
            ]),
            if (q == Quality.weak) ...[
              const SizedBox(height: 8),
              Text(
                f.accuracy > 500
                    ? 'Only a rough area so far (${accuracyText(f.accuracy)}). Go outdoors, and in the phone Settings allow Precise location for this app.'
                    : 'The signal is weak (${accuracyText(f.accuracy)}). Go outdoors or away from tall buildings and the address will sharpen.',
                key: const ValueKey('weak-tip'),
                style: const TextStyle(color: Color(0xFFE5484D), fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ],
            if (f.mocked) ...[
              const SizedBox(height: 8),
              const Text('This phone is using a mock location app.', style: TextStyle(color: Color(0xFFE5484D), fontSize: 12.5, fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: _Act(
                  Icons.copy,
                  'Copy',
                  a == null
                      ? null
                      : () {
                          Clipboard.setData(ClipboardData(text: _share(f, a)));
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Address copied')));
                        },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: _Act(Icons.share_outlined, 'Share', a == null ? null : () => Share.share(_share(f, a)))),
              const SizedBox(width: 8),
              Expanded(
                child: _Act(Icons.map_outlined, 'Open in Maps', () async {
                  final u = Uri.parse('https://www.google.com/maps/search/?api=1&query=${f.lat},${f.lng}');
                  try {
                    await launchUrl(u, mode: LaunchMode.externalApplication);
                  } catch (_) {}
                }),
              ),
            ]),
          ],
        ]),
      ),
      ),
    );
  }
}

class _Act extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _Act(this.icon, this.label, this.onTap);
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 17),
        label: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10), visualDensity: VisualDensity.compact),
      );
}

/// Shown until the first reading arrives, and when location is off or refused.
class _Status extends StatelessWidget {
  final LiveLocation loc;
  final VoidCallback onRetry;
  const _Status({required this.loc, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final (String msg, String? action) = switch (loc.state) {
      LocState.serviceOff => ('Location is switched off. Turn it on to see where you are.', 'Turn on'),
      LocState.denied => ('This app needs permission to use your location.', 'Allow'),
      LocState.deniedForever => ('Location permission is blocked. Allow it in the phone Settings.', 'Open settings'),
      LocState.error => ('Could not read your location. Check that GPS is on.', 'Try again'),
      _ => ('Getting a precise GPS fix…', null),
    };
    return Row(children: [
      if (action == null) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)) else Icon(Icons.location_off_outlined, color: C.mute),
      const SizedBox(width: 12),
      Expanded(child: Text(msg, key: const ValueKey('status'), style: TextStyle(color: C.text, fontWeight: FontWeight.w600))),
      if (action != null) TextButton(onPressed: onRetry, child: Text(action)),
    ]);
  }
}

/// "Updated 3 s ago", ticking every second without rebuilding the rest of the page.
class _AgeText extends StatefulWidget {
  final LiveLocation loc;
  const _AgeText({required this.loc});
  @override
  State<_AgeText> createState() => _AgeTextState();
}

class _AgeTextState extends State<_AgeText> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(ageText(widget.loc.ageSeconds), key: const ValueKey('age'), style: TextStyle(color: C.mute, fontSize: 12.5));
}
