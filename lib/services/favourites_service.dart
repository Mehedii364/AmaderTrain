import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Favourite trains + stations, stored on-device.
class FavouritesService extends ChangeNotifier {
  FavouritesService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _trainsKey = 'favourite_trains';
  static const String _stationsKey = 'favourite_stations';

  final Set<String> _trains = {};
  final Set<String> _stations = {};

  Set<String> get trainSlugs => Set<String>.unmodifiable(_trains);

  Set<String> get stationSlugs => Set<String>.unmodifiable(_stations);

  Future<void> load() async {
    final trainsRaw = _prefs?.getStringList(_trainsKey);
    if (trainsRaw != null) _trains.addAll(trainsRaw);
    final stationsRaw = _prefs?.getStringList(_stationsKey);
    if (stationsRaw != null) _stations.addAll(stationsRaw);
  }

  Future<void> _persist() async {
    await _prefs?.setStringList(_trainsKey, _trains.toList());
    await _prefs?.setStringList(_stationsKey, _stations.toList());
  }

  bool isTrainFavourite(String slug) => _trains.contains(slug);

  bool isStationFavourite(String slug) => _stations.contains(slug);

  Future<void> toggleTrain(String slug) async {
    if (_trains.contains(slug)) {
      _trains.remove(slug);
    } else {
      _trains.add(slug);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> toggleStation(String slug) async {
    if (_stations.contains(slug)) {
      _stations.remove(slug);
    } else {
      _stations.add(slug);
    }
    await _persist();
    notifyListeners();
  }

  /// JSON helpers kept for a future export feature.
  static String encodeSet(Set<String> values) =>
      jsonEncode(values.toList());
}
