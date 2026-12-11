import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'address.dart';

/// One reading of where the phone is.
class Fix {
  final double lat, lng;

  /// Radius in metres inside which the phone says it is (smaller is better).
  final double accuracy;
  final double? heading, speed;
  final DateTime at;

  /// True when the phone says the position was faked by a mock-location app.
  final bool mocked;
  const Fix(this.lat, this.lng, this.accuracy, this.at, {this.heading, this.speed, this.mocked = false});
}

enum LocState { idle, starting, tracking, serviceOff, denied, deniedForever, error }

enum Quality { excellent, good, fair, weak }

Quality qualityOf(double metres) => metres <= 8 ? Quality.excellent : (metres <= 20 ? Quality.good : (metres <= 50 ? Quality.fair : Quality.weak));

String qualityLabel(Quality q) => switch (q) {
      Quality.excellent => 'Excellent',
      Quality.good => 'Good',
      Quality.fair => 'Fair',
      Quality.weak => 'Weak',
    };

/// Where positions come from. The real one is the phone's GPS; tests plug in a fake.
abstract class PositionSource {
  /// Checks that location is switched on and allowed, asking for permission when [ask] is true.
  Future<LocState> prepare({bool ask = false});

  /// Positions as they arrive, at the best accuracy the phone can give.
  Stream<Fix> stream();

  /// Opens the settings screen that fixes [why] (location switched off, or permission refused).
  Future<void> openSettings(LocState why);
}

class GeolocatorSource implements PositionSource {
  const GeolocatorSource();

  @override
  Future<LocState> prepare({bool ask = false}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return LocState.serviceOff;
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied && ask) p = await Geolocator.requestPermission();
      if (p == LocationPermission.deniedForever) return LocState.deniedForever;
      if (p == LocationPermission.denied) return LocState.denied;
      return LocState.tracking;
    } catch (_) {
      return LocState.error;
    }
  }

  @override
  Stream<Fix> stream() {
    // The best accuracy the phone offers, an update every second, and no distance filter so a standing
    // phone keeps refining its fix. On Android the system picks the fused provider (GPS + network).
    final LocationSettings settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(accuracy: LocationAccuracy.best, distanceFilter: 0, intervalDuration: const Duration(seconds: 1))
        : const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 0);
    return Geolocator.getPositionStream(locationSettings: settings).map((p) => Fix(
          p.latitude,
          p.longitude,
          p.accuracy,
          p.timestamp,
          heading: p.heading >= 0 ? p.heading : null,
          speed: p.speed >= 0 ? p.speed : null,
          mocked: p.isMocked,
        ));
  }

  @override
  Future<void> openSettings(LocState why) async {
    try {
      if (why == LocState.serviceOff) {
        await Geolocator.openLocationSettings();
      } else {
        await Geolocator.openAppSettings();
      }
    } catch (_) {}
  }
}

/// The phone's live position and the street address that goes with it.
///
/// [start] follows the phone continuously (the map page); [refreshOnce] takes a short burst of readings
/// and keeps the most accurate one (the welcome card), so the GPS is not left running on the home screen.
/// Every reading goes through the same checks, so a worse reading never replaces a better one that is
/// only seconds old, and the address is looked up again only when the phone has really moved or the
/// position has become much more accurate.
class LiveLocation extends ChangeNotifier {
  final PositionSource source;
  final AddressLookup lookup;
  final DateTime Function() now;

  /// Wait after a reading before the address is looked up, so a burst of readings makes one lookup.
  final Duration debounce;

  LiveLocation({PositionSource? source, AddressLookup? lookup, DateTime Function()? now, this.debounce = const Duration(milliseconds: 1200)})
      : source = source ?? const GeolocatorSource(),
        lookup = lookup ?? lookupAddress,
        now = now ?? DateTime.now;

  LocState state = LocState.idle;
  Fix? fix;
  Address? address;
  bool addressLoading = false;

  /// True once at least one lookup has finished (found or not), so the screen can tell "still looking" from "nothing found".
  bool addressTried = false;

  /// How many readings were taken and how many of them were used.
  int readings = 0, used = 0;

  StreamSubscription<Fix>? _sub;
  Timer? _timer;
  Fix? _lookedAt;
  int _lookupSeq = 0;
  bool _disposed = false;

  bool get tracking => _sub != null;
  bool get hasFix => fix != null;

  /// Seconds since the last reading was used, or null with no reading yet.
  int? get ageSeconds => fix == null ? null : now().difference(fix!.at).inSeconds.clamp(0, 86400);

  void _set(LocState s) {
    state = s;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Follows the phone until [stop].
  Future<void> start({bool ask = true}) async {
    if (_sub != null) return;
    _set(LocState.starting);
    final ready = await source.prepare(ask: ask);
    if (_disposed) return;
    if (ready != LocState.tracking) return _set(ready);
    _set(LocState.tracking);
    _sub = source.stream().listen(accept, onError: (Object _) => _set(LocState.error));
  }

  /// Takes readings for up to [window], stops early once one is within [goodEnough] metres, keeps the
  /// best one and finds its address.
  Future<void> refreshOnce({bool ask = false, Duration window = const Duration(seconds: 12), double goodEnough = 12}) async {
    if (_sub != null) return;
    _set(LocState.starting);
    final ready = await source.prepare(ask: ask);
    if (_disposed) return;
    if (ready != LocState.tracking) return _set(ready);
    _set(LocState.tracking);
    final done = Completer<void>();
    final sub = source.stream().listen((f) {
      accept(f);
      if (fix != null && fix!.accuracy <= goodEnough && !done.isCompleted) done.complete();
    }, onError: (Object _) {
      if (!done.isCompleted) done.complete();
    });
    await done.future.timeout(window, onTimeout: () {});
    await sub.cancel();
    if (_disposed) return;
    if (fix == null) return _set(LocState.error);
    await _findAddress();
  }

  /// Applies the checks to one reading and, when it is used, schedules the address lookup.
  @visibleForTesting
  void accept(Fix f) {
    if (_disposed) return;
    readings++;
    final cur = fix;
    if (cur != null) {
      final gap = f.at.difference(cur.at);
      final moved = metersBetween(cur.lat, cur.lng, f.lat, f.lng);
      // A clearly worse reading that lands inside the circle of a better one taken moments ago is noise.
      if (f.accuracy > cur.accuracy * 1.5 && gap < const Duration(seconds: 6) && moved <= cur.accuracy) return;
      // Out-of-order readings are dropped.
      if (gap.isNegative && gap.inSeconds < -2) return;
    }
    used++;
    fix = f;
    if (state != LocState.tracking) state = LocState.tracking;
    _notify();
    _maybeLookup();
  }

  bool get _needsLookup {
    final f = fix!;
    final at = _lookedAt;
    if (address == null || at == null) return true;
    final moved = metersBetween(at.lat, at.lng, f.lat, f.lng);
    if (moved >= 20) return true;
    // a much sharper fix than the one the address was found for, and the spot has shifted a little
    return at.accuracy > f.accuracy * 2.5 && moved >= 5;
  }

  void _maybeLookup() {
    if (!_needsLookup) return;
    // Wait for a usable fix before naming the place, unless nothing better has come for a while.
    if (fix!.accuracy > 150 && address != null) return;
    _timer?.cancel();
    _timer = Timer(debounce, () => _findAddress());
  }

  Future<void> _findAddress() async {
    final f = fix;
    if (f == null || _disposed) return;
    _timer?.cancel();
    final seq = ++_lookupSeq;
    addressLoading = true;
    _notify();
    Address? a;
    try {
      a = await lookup(f.lat, f.lng);
    } catch (_) {}
    if (_disposed || seq != _lookupSeq) return;
    addressLoading = false;
    addressTried = true;
    if (a != null) {
      address = a;
      _lookedAt = f;
    }
    _notify();
  }

  /// Looks the address up again right now (the refresh button).
  Future<void> refreshAddress() async {
    _lookedAt = null;
    await _findAddress();
  }

  Future<void> openSettings() => source.openSettings(state);

  void stop() {
    _sub?.cancel();
    _sub = null;
    _timer?.cancel();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}
