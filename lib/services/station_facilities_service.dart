import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/station_facilities.dart';

/// Loads verified station facilities from the bundled asset
/// `assets/data/station_facilities.json` (v2.0.9, feature G).
///
/// The service is a lazily-loaded singleton so no provider wiring in
/// `main.dart` is required: widgets call
/// `StationFacilitiesService.instance.forSlug(slug)`.
///
/// Failure behaviour is deliberately soft: if the asset is missing
/// (e.g. before the pubspec asset entry lands) or malformed, every
/// lookup returns null and the UI shows the honest
/// "verification pending" state instead of crashing.
class StationFacilitiesService {
  StationFacilitiesService({AssetBundle? bundle})
      : _bundle = bundle ?? rootBundle;

  static final StationFacilitiesService instance =
      StationFacilitiesService();

  static const String assetPath = 'assets/data/station_facilities.json';

  final AssetBundle _bundle;

  Map<String, VerifiedStationFacilities>? _cache;
  Future<Map<String, VerifiedStationFacilities>>? _loading;

  /// Date the bundled data was researched (from the asset), or null
  /// when the asset could not be loaded.
  String? accessedDate;

  /// Loads (once) and returns the full slug -> facilities map.
  /// Concurrent calls share one load.
  Future<Map<String, VerifiedStationFacilities>> load() {
    final cached = _cache;
    if (cached != null) return Future.value(cached);
    return _loading ??= _loadFromAsset();
  }

  Future<Map<String, VerifiedStationFacilities>> _loadFromAsset() async {
    try {
      final text = await _bundle.loadString(assetPath);
      final decoded = jsonDecode(text);
      final result = <String, VerifiedStationFacilities>{};
      if (decoded is Map<String, dynamic>) {
        accessedDate = decoded['accessed'] as String?;
        final stations = decoded['stations'];
        if (stations is Map) {
          for (final entry in stations.entries) {
            final slug = entry.key;
            final value = entry.value;
            if (slug is String && value is Map<String, dynamic>) {
              result[slug] =
                  VerifiedStationFacilities.fromJson(slug, value);
            } else if (slug is String && value is Map) {
              result[slug] = VerifiedStationFacilities.fromJson(
                slug,
                value.cast<String, dynamic>(),
              );
            }
          }
        }
      }
      _cache = result;
      return result;
    } catch (_) {
      // Missing/malformed asset: cache the empty result so the UI
      // stays in the pending state without retry loops.
      _cache = const {};
      return _cache!;
    } finally {
      _loading = null;
    }
  }

  /// Facilities for [slug], or null when the station has no verified
  /// entry (UI must show verification pending, never invented data).
  Future<VerifiedStationFacilities?> forSlug(String slug) async {
    final map = await load();
    return map[slug];
  }

  /// Test seam: replaces the cache with fixture data.
  void debugSeed(Map<String, VerifiedStationFacilities> data) {
    _cache = data;
  }
}
