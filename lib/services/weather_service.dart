import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Destination weather — Open-Meteo (free, no API key).
///
/// Fetched for stations with verified coordinates only; elsewhere
/// the UI hides the card. Responses are cached on-device with a
/// timestamp: offline, the last cached reading is shown labelled
/// with its fetch time. Source is always labelled "Open-Meteo".

class WeatherReading {
  const WeatherReading({
    required this.temperatureC,
    required this.weatherCode,
    required this.rainChancePercent,
    required this.fetchedAt,
    required this.fromCache,
  });

  final double temperatureC;

  /// WMO weather code from Open-Meteo.
  final int weatherCode;

  /// Today's max precipitation probability (%), when provided.
  final int? rainChancePercent;
  final DateTime fetchedAt;
  final bool fromCache;

  /// l10n key for the condition.
  String get conditionKey => weatherConditionKey(weatherCode);
}

/// Maps a WMO weather code to an l10n condition key. Pure.
String weatherConditionKey(int code) {
  if (code == 0) return 'weather_clear';
  if (code == 1 || code == 2) return 'weather_partly_cloudy';
  if (code == 3) return 'weather_cloudy';
  if (code == 45 || code == 48) return 'weather_fog';
  if (code >= 51 && code <= 57) return 'weather_drizzle';
  if (code >= 61 && code <= 67) return 'weather_rain';
  if (code >= 71 && code <= 77) return 'weather_snow';
  if (code >= 80 && code <= 82) return 'weather_rain_showers';
  if (code >= 95) return 'weather_thunderstorm';
  return 'weather_cloudy';
}

class WeatherService {
  WeatherService({Dio? dio, SharedPreferences? prefs})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
            )),
        _prefs = prefs;

  final Dio _dio;
  final SharedPreferences? _prefs;

  static const String _cacheKey = 'weather_cache_v1';

  String _cacheId(double lat, double lng) =>
      '${lat.toStringAsFixed(3)},${lng.toStringAsFixed(3)}';

  /// Today's weather at a location, or null when unavailable
  /// (offline with no cache, or fetch failed).
  Future<WeatherReading?> weatherFor({
    required double latitude,
    required double longitude,
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        'https://api.open-meteo.com/v1/forecast',
        queryParameters: {
          'latitude': latitude,
          'longitude': longitude,
          'current': 'temperature_2m,weather_code',
          'daily': 'precipitation_probability_max',
          'timezone': 'Asia/Dhaka',
          'forecast_days': 1,
        },
      );
      final data = response.data;
      if (data is! Map<String, dynamic>) return _cached(latitude, longitude);
      final current = data['current'] as Map<String, dynamic>?;
      final temperature = (current?['temperature_2m'] as num?)?.toDouble();
      final code = (current?['weather_code'] as num?)?.toInt();
      if (temperature == null || code == null) {
        return _cached(latitude, longitude);
      }
      int? rainChance;
      final daily = data['daily'] as Map<String, dynamic>?;
      final probs = daily?['precipitation_probability_max'] as List<dynamic>?;
      if (probs != null && probs.isNotEmpty) {
        rainChance = (probs.first as num?)?.toInt();
      }
      final reading = WeatherReading(
        temperatureC: temperature,
        weatherCode: code,
        rainChancePercent: rainChance,
        fetchedAt: DateTime.now(),
        fromCache: false,
      );
      await _store(latitude, longitude, reading);
      return reading;
    } catch (_) {
      return _cached(latitude, longitude);
    }
  }

  Future<void> _store(double lat, double lng, WeatherReading reading) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      final map = raw == null
          ? <String, dynamic>{}
          : (jsonDecode(raw) as Map<String, dynamic>? ?? {});
      map[_cacheId(lat, lng)] = {
        'temperature_c': reading.temperatureC,
        'weather_code': reading.weatherCode,
        'rain_chance': reading.rainChancePercent,
        'fetched_at': reading.fetchedAt.toIso8601String(),
      };
      await prefs.setString(_cacheKey, jsonEncode(map));
    } catch (_) {
      // Cache is best-effort.
    }
  }

  Future<WeatherReading?> _cached(double lat, double lng) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>?;
      final entry = map?[_cacheId(lat, lng)] as Map<String, dynamic>?;
      if (entry == null) return null;
      final fetchedAt = DateTime.tryParse(entry['fetched_at'] as String? ?? '');
      if (fetchedAt == null) return null;
      // Cache older than a day is not shown as "today's weather".
      if (DateTime.now().difference(fetchedAt) > const Duration(hours: 24)) {
        return null;
      }
      return WeatherReading(
        temperatureC: (entry['temperature_c'] as num?)?.toDouble() ?? 0,
        weatherCode: (entry['weather_code'] as num?)?.toInt() ?? 3,
        rainChancePercent: (entry['rain_chance'] as num?)?.toInt(),
        fetchedAt: fetchedAt,
        fromCache: true,
      );
    } catch (_) {
      return null;
    }
  }
}
