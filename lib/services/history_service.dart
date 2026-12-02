import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/history.dart';

/// Search history + trip history (on-device only, clearable).
class HistoryService extends ChangeNotifier {
  HistoryService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _searchKey = 'search_history';
  static const String _tripKey = 'trip_history';

  final List<SearchHistoryEntry> _searches = [];
  final List<TripHistoryEntry> _trips = [];

  List<SearchHistoryEntry> get searches =>
      List<SearchHistoryEntry>.unmodifiable(_searches);

  List<TripHistoryEntry> get trips =>
      List<TripHistoryEntry>.unmodifiable(_trips);

  Future<void> load() async {
    final searchRaw = _prefs?.getString(_searchKey);
    if (searchRaw != null && searchRaw.isNotEmpty) {
      try {
        final list = jsonDecode(searchRaw) as List<dynamic>;
        _searches
          ..clear()
          ..addAll(
            list.whereType<Map<String, dynamic>>().map(
                  SearchHistoryEntry.fromJson,
                ),
          );
      } catch (_) {
        _searches.clear();
      }
    }
    final tripRaw = _prefs?.getString(_tripKey);
    if (tripRaw != null && tripRaw.isNotEmpty) {
      try {
        final list = jsonDecode(tripRaw) as List<dynamic>;
        _trips
          ..clear()
          ..addAll(
            list.whereType<Map<String, dynamic>>().map(
                  TripHistoryEntry.fromJson,
                ),
          );
      } catch (_) {
        _trips.clear();
      }
    }
  }

  Future<void> _persistSearches() async {
    await _prefs?.setString(
      _searchKey,
      jsonEncode(_searches.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistTrips() async {
    await _prefs?.setString(
      _tripKey,
      jsonEncode(_trips.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> recordSearch({
    required String query,
    String? from,
    String? to,
  }) async {
    final label = query.trim();
    if (label.isEmpty && (from == null || from.isEmpty) &&
        (to == null || to.isEmpty)) {
      return;
    }
    _searches.removeWhere(
      (e) => e.query == label && e.from == from && e.to == to,
    );
    _searches.insert(
      0,
      SearchHistoryEntry(query: label, from: from, to: to, at: DateTime.now()),
    );
    if (_searches.length > 20) _searches.removeRange(20, _searches.length);
    await _persistSearches();
    notifyListeners();
  }

  Future<void> recordTrip({
    required String trainSlug,
    required String trainNumber,
    required String trainNameEn,
    String? trainNameBn,
    bool sharedLive = false,
  }) async {
    final now = DateTime.now();
    final sameDay = _trips.any(
      (t) =>
          t.trainSlug == trainSlug &&
          t.at.year == now.year &&
          t.at.month == now.month &&
          t.at.day == now.day,
    );
    if (sameDay) return;
    _trips.insert(
      0,
      TripHistoryEntry(
        trainSlug: trainSlug,
        trainNumber: trainNumber,
        trainNameEn: trainNameEn,
        trainNameBn: trainNameBn,
        at: now,
        sharedLive: sharedLive,
      ),
    );
    if (_trips.length > 50) _trips.removeRange(50, _trips.length);
    await _persistTrips();
    notifyListeners();
  }

  Future<void> clearSearches() async {
    _searches.clear();
    await _persistSearches();
    notifyListeners();
  }

  Future<void> clearTrips() async {
    _trips.clear();
    await _persistTrips();
    notifyListeners();
  }

  Future<void> clear() async {
    _searches.clear();
    _trips.clear();
    await _persistSearches();
    await _persistTrips();
    notifyListeners();
  }
}
