import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geocoding/geocoding.dart' as gc;
import 'package:http/http.dart' as http;
import 'geo.dart';

/// A street address for a spot on the map.
class Address {
  /// The whole address on one line, most specific part first:
  /// "12-3-45, Road No 2, Banjara Hills, Hyderabad, Telangana 500034".
  final String line;

  /// The street and area only, for tight spaces: "Road No 2, Banjara Hills".
  final String area;

  /// Where it came from: "device" (the phone's own geocoder) or "osm" (OpenStreetMap).
  final String source;
  const Address(this.line, this.area, this.source);

  /// How many comma separated parts the address has; fewer than three means it is only a town or district.
  int get parts => line.isEmpty ? 0 : line.split(', ').length;
}

typedef AddressLookup = Future<Address?> Function(double lat, double lng);

final _plusCode = RegExp(r'^[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{0,3}(\s.*)?$');

bool _junk(String s) {
  final t = s.trim().toLowerCase();
  return t.isEmpty || t == 'unnamed road' || t == 'null' || _plusCode.hasMatch(s.trim().toUpperCase());
}

/// Joins address parts with commas, leaving out blanks, plus codes ("Unnamed Road", "Q8J2+XM") and any
/// part that an earlier part already says ("Road No 2" inside "12-3, Road No 2").
String joinAddress(Iterable<String?> parts) {
  final out = <String>[];
  for (final raw in parts) {
    final p = (raw ?? '').trim();
    if (_junk(p)) continue;
    final low = p.toLowerCase();
    if (out.any((o) => o.toLowerCase().contains(low))) continue;
    out.removeWhere((o) => low.contains(o.toLowerCase()) && o.length >= 4);
    out.add(p);
  }
  return out.join(', ');
}

Address _make(String line, List<String?> areaParts, String source) => Address(line, joinAddress(areaParts), source);

/// The address from the phone's own geocoder (Android Geocoder, Apple Maps). No key, and street level in
/// most Indian cities. Not available on the web build.
Future<Address?> addressFromDevice(double lat, double lng) async {
  if (kIsWeb) return null;
  try {
    final found = await gc.Geocoding().placemarkFromCoordinates(lat, lng).timeout(const Duration(seconds: 8));
    if (found.isEmpty) return null;
    // the entry with the most street detail is the closest one
    final list = [...found]..sort((a, b) => _detail(b).compareTo(_detail(a)));
    final p = list.first;
    final street = joinAddress([p.subThoroughfare, p.thoroughfare]);
    final state = [p.administrativeArea, p.postalCode].where((e) => (e ?? '').trim().isNotEmpty).join(' ');
    final line = joinAddress([p.street, street, p.name, p.subLocality, p.locality, p.subAdministrativeArea, state]);
    if (line.isEmpty) return null;
    return _make(line, [p.street, street, p.subLocality, p.locality], 'device');
  } catch (_) {
    return null;
  }
}

int _detail(gc.Placemark p) => [p.street, p.thoroughfare, p.subThoroughfare, p.subLocality, p.locality].where((e) => (e ?? '').trim().isNotEmpty).length;

DateTime _lastOsm = DateTime.fromMillisecondsSinceEpoch(0);

/// OpenStreetMap's own address search (Nominatim). It allows one request a second, so calls wait their turn.
Future<Address?> addressFromOsm(double lat, double lng, {http.Client? client}) async {
  try {
    final wait = 1100 - DateTime.now().difference(_lastOsm).inMilliseconds;
    if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
    _lastOsm = DateTime.now();
    final u = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': lat.toStringAsFixed(6),
      'lon': lng.toStringAsFixed(6),
      'zoom': '18',
      'addressdetails': '1',
      'accept-language': 'en',
    });
    final headers = kIsWeb ? <String, String>{} : {'User-Agent': 'SolarPlant/1.0 (com.gensolar.solar_plant)', 'Accept-Language': 'en'};
    final r = await (client?.get(u, headers: headers) ?? http.get(u, headers: headers)).timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return null;
    return parseOsmAddress(jsonDecode(r.body) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

/// Builds an [Address] from a Nominatim "jsonv2" reverse result.
Address? parseOsmAddress(Map<String, dynamic> j) {
  final a = (j['address'] as Map?)?.cast<String, dynamic>();
  if (a == null) return null;
  String s(String k) => ((a[k] as String?) ?? '').trim();
  final road = s('road').isNotEmpty ? s('road') : (s('pedestrian').isNotEmpty ? s('pedestrian') : s('footway'));
  final house = [s('house_number'), s('building'), s('house_name')].where((e) => e.isNotEmpty).join(' ');
  final place = [s('neighbourhood'), s('suburb'), s('quarter'), s('city_district')].where((e) => e.isNotEmpty).toList();
  final town = s('city').isNotEmpty ? s('city') : (s('town').isNotEmpty ? s('town') : (s('village').isNotEmpty ? s('village') : s('county')));
  final state = [s('state'), s('postcode')].where((e) => e.isNotEmpty).join(' ');
  final named = ((j['name'] as String?) ?? '').trim();
  final line = joinAddress([named, house, road, ...place, town, state]);
  if (line.isEmpty) return null;
  return _make(line, [named, road, ...place.take(1)], 'osm');
}

/// The best address for a spot: the phone's geocoder first, then OpenStreetMap when the phone has none
/// (or only gives a town), and whichever of the two is more detailed wins.
Future<Address?> lookupAddress(double lat, double lng) async {
  final dev = await addressFromDevice(lat, lng);
  if (dev != null && dev.parts >= 4) return dev;
  final osm = await addressFromOsm(lat, lng);
  if (dev == null) return osm;
  if (osm == null) return dev;
  return osm.parts > dev.parts ? osm : dev;
}

/// Last resort when nothing can name the spot: the plus code and the coordinates.
Address coordinateAddress(double lat, double lng) {
  final pc = plusCode(lat, lng);
  return Address('$pc (${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)})', pc, 'coordinates');
}

/// Distance between two points in metres (haversine).
double metersBetween(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(a.toDouble())));
}
