import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/solar_models.dart';

class WeatherService {
  static String _describeWmoCode(int code) {
    if (code == 0) return 'Clear Sky · Optimal Solar';
    if (code <= 3) return 'Partly Cloudy · Good Yield';
    if (code <= 48) return 'Hazy / Foggy';
    if (code <= 67) return 'Light to Moderate Rain';
    if (code <= 82) return 'Rain Showers';
    if (code <= 99) return 'Thunderstorm Alert';
    return 'Fair Weather';
  }

  static Future<Position?> detectCurrentGpsPosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled && !kIsWeb) return null;

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<String> reverseGeocodeCity(double lat, double lng) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng&zoom=12',
      );
      final resp = await http.get(
        uri,
        headers: {'User-Agent': 'GenSolarPlannerFlutter/2.0'},
      ).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final addr = data['address'] as Map<String, dynamic>?;
        if (addr != null) {
          final city = (addr['city'] ??
                  addr['town'] ??
                  addr['village'] ??
                  addr['suburb'] ??
                  addr['county'] ??
                  '')
              .toString()
              .trim();
          final state = (addr['state'] ?? '').toString().trim();
          if (city.isNotEmpty && state.isNotEmpty) return '$city, $state';
          if (city.isNotEmpty) return city;
          if (state.isNotEmpty) return state;
        }
      }
    } catch (_) {}
    return '${lat.toStringAsFixed(3)}, ${lng.toStringAsFixed(3)}';
  }

  static Future<WeatherCondition> fetchLiveWeather({
    required double latitude,
    required double longitude,
    String? fallbackCity,
  }) async {
    final nowLabel = DateFormat('hh:mm a').format(DateTime.now());
    String city = fallbackCity ?? 'Hyderabad, Telangana';
    try {
      final geo = await reverseGeocodeCity(latitude, longitude);
      if (geo.isNotEmpty) city = geo;
    } catch (_) {}

    try {
      final url = Uri.parse(
        'https://api.open-meteo.com/v1/forecast'
        '?latitude=$latitude&longitude=$longitude'
        '&current=temperature_2m,cloud_cover,weather_code,shortwave_radiation,uv_index'
        '&daily=sunrise,sunset,shortwave_radiation_sum'
        '&timezone=auto',
      );
      final res = await http.get(url).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final current = (json['current'] as Map<String, dynamic>?) ?? {};
        final daily = (json['daily'] as Map<String, dynamic>?) ?? {};

        final temp = (current['temperature_2m'] as num?)?.toDouble() ?? 29.0;
        final clouds = (current['cloud_cover'] as num?)?.toDouble() ?? 15.0;
        final wmo = (current['weather_code'] as num?)?.toInt() ?? 0;
        final ghi = (current['shortwave_radiation'] as num?)?.toDouble() ?? 820.0;
        final uv = (current['uv_index'] as num?)?.toDouble() ?? 7.0;

        final sunrises = (daily['sunrise'] as List?) ?? [];
        final sunsets = (daily['sunset'] as List?) ?? [];
        final radSums = (daily['shortwave_radiation_sum'] as List?) ?? [];

        String formatHm(dynamic raw, String fallback) {
          if (raw is String && raw.contains('T')) {
            return raw.split('T').last.substring(0, 5);
          }
          return fallback;
        }

        // MJ/m2/day -> kWh/m2/day (Peak Sun Hours) = MJ / 3.6
        double psh = 5.4;
        if (radSums.isNotEmpty && radSums.first is num) {
          psh = (((radSums.first as num).toDouble()) / 3.6).clamp(3.2, 6.8);
        } else {
          psh = (5.8 * (1 - (clouds / 160.0))).clamp(3.5, 6.4);
        }

        return WeatherCondition(
          city: city,
          latitude: latitude,
          longitude: longitude,
          temperatureC: temp,
          cloudCoverPercent: clouds,
          uvIndex: uv,
          weatherDescription: _describeWmoCode(wmo),
          globalHorizontalIrradianceWpm2: ghi,
          peakSunHoursEstimated: double.parse(psh.toStringAsFixed(2)),
          sunrise: formatHm(sunrises.isNotEmpty ? sunrises.first : null, '06:15'),
          sunset: formatHm(sunsets.isNotEmpty ? sunsets.first : null, '18:25'),
          isLive: true,
          lastUpdated: nowLabel,
        );
      }
    } catch (_) {}

    return WeatherCondition(
      city: city,
      latitude: latitude,
      longitude: longitude,
      isLive: false,
      lastUpdated: nowLabel,
    );
  }
}
