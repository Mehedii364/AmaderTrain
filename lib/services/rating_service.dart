import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/train_rating.dart';
import 'anonymous_id.dart';

/// Journey ratings — community data, stored on-device in v1.
///
/// One rating per device per train; rating again replaces the old one.
/// Averages are user-reported only and are always labelled as such.
/// Ratings rejected by moderation (approved = false) are excluded from
/// averages.
class RatingService extends ChangeNotifier {
  RatingService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _ratingsKey = 'journey_ratings';

  final List<JourneyRating> _ratings = [];
  String _deviceId = '';

  String get deviceId => _deviceId;

  Future<void> load() async {
    _deviceId = await AnonymousId.get(_prefs);
    final raw = _prefs?.getString(_ratingsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _ratings
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(
                JourneyRating.fromJson,
              ),
        );
    } catch (_) {
      _ratings.clear();
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _ratingsKey,
      jsonEncode(_ratings.map((r) => r.toJson()).toList()),
    );
  }

  static int _clampStars(int value) => value.clamp(1, 5);

  Future<JourneyRating> rate({
    required String trainSlug,
    required String trainNumber,
    required int punctuality,
    required int crowding,
    required int cleanliness,
    String? comment,
  }) async {
    _ratings.removeWhere(
      (r) => r.trainSlug == trainSlug && r.reporterDeviceId == _deviceId,
    );
    final rating = JourneyRating(
      trainSlug: trainSlug,
      trainNumber: trainNumber,
      punctuality: _clampStars(punctuality),
      crowding: _clampStars(crowding),
      cleanliness: _clampStars(cleanliness),
      comment: comment?.trim().isEmpty == true ? null : comment?.trim(),
      reporterDeviceId: _deviceId,
      ratedAt: DateTime.now(),
    );
    _ratings.add(rating);
    await _persist();
    notifyListeners();
    return rating;
  }

  JourneyRating? myRating(String trainSlug) {
    for (final rating in _ratings) {
      if (rating.trainSlug == trainSlug &&
          rating.reporterDeviceId == _deviceId) {
        return rating;
      }
    }
    return null;
  }

  RatingSummary summary(String trainSlug) {
    final ratings =
        _ratings.where((r) => r.trainSlug == trainSlug).toList();
    return RatingSummary.fromRatings(trainSlug, ratings);
  }

  List<JourneyRating> myRatings() => _ratings
      .where((r) => r.reporterDeviceId == _deviceId)
      .toList()
    ..sort((a, b) => b.ratedAt.compareTo(a.ratedAt));

  List<JourneyRating> allRatings() =>
      List<JourneyRating>.unmodifiable(_ratings);

  /// Moderation: hide (reject) or restore (approve) a rating.
  /// Admin-only in the panel; the server re-checks the permission.
  Future<void> setApproved(JourneyRating rating, bool approved) async {
    final index = _ratings.indexOf(rating);
    if (index < 0) return;
    _ratings[index] = rating.copyWith(approved: approved);
    await _persist();
    notifyListeners();
  }

  Future<void> removeMyRating(String trainSlug) async {
    _ratings.removeWhere(
      (r) => r.trainSlug == trainSlug && r.reporterDeviceId == _deviceId,
    );
    await _persist();
    notifyListeners();
  }
}
