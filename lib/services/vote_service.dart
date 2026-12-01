import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/platform_vote.dart';
import '../models/station_event.dart';

/// Coach-stop + platform voting.
///
/// Votes are anonymous (one random device id) and stored on-device in v1.
/// The server contract for syncing votes is specified in
/// docs/live-api.md; until a server exists, tallies are computed from
/// the votes on this device only — and a majority is shown only when at
/// least [VoteTally.minVotesForMajority] votes exist, so a single vote
/// never looks like a fact.
class VoteService extends ChangeNotifier {
  VoteService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _votesKey = 'station_votes';
  static const String _eventsKey = 'station_events';
  static const String _deviceKey = 'anonymous_device_id';

  final List<StationVote> _votes = [];

  /// "I am at the station" arrival/departure reports.
  final List<StationEvent> _events = [];
  String? _deviceId;

  String get deviceId {
    _deviceId ??= _prefs?.getString(_deviceKey) ?? _newDeviceId();
    return _deviceId!;
  }

  static String _newDeviceId() {
    final random = math.Random();
    final parts = List<int>.generate(16, (_) => random.nextInt(256));
    return parts.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> load() async {
    _deviceId = _prefs?.getString(_deviceKey);
    if (_deviceId == null) {
      _deviceId = _newDeviceId();
      await _prefs?.setString(_deviceKey, _deviceId!);
    }
    final raw = _prefs?.getString(_votesKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        _votes
          ..clear()
          ..addAll(
            list.whereType<Map<String, dynamic>>().map(
                  StationVote.fromJson,
                ),
          );
      } catch (_) {
        _votes.clear();
      }
    }
    final eventsRaw = _prefs?.getString(_eventsKey);
    if (eventsRaw == null || eventsRaw.isEmpty) return;
    try {
      final list = jsonDecode(eventsRaw) as List<dynamic>;
      _events
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(
                StationEvent.fromJson,
              ),
        );
    } catch (_) {
      _events.clear();
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _votesKey,
      jsonEncode(_votes.map((v) => v.toJson()).toList()),
    );
    await _prefs?.setString(
      _eventsKey,
      jsonEncode(_events.map((e) => e.toJson()).toList()),
    );
  }

  /// Casts (or replaces) this device's vote for one train + station.
  /// One device = one vote per train + station; voting again replaces
  /// the previous vote.
  Future<void> vote({
    required String trainSlug,
    required String stationSlug,
    CoachPosition? coachPosition,
    String? platform,
  }) async {
    final cleanPlatform = platform?.trim();
    if (coachPosition == null &&
        (cleanPlatform == null || cleanPlatform.isEmpty)) {
      return;
    }
    _votes.removeWhere(
      (v) =>
          v.trainSlug == trainSlug &&
          v.stationSlug == stationSlug &&
          v.voterId == deviceId,
    );
    _votes.add(
      StationVote(
        trainSlug: trainSlug,
        stationSlug: stationSlug,
        coachPosition: coachPosition,
        platform: cleanPlatform?.isEmpty == true ? null : cleanPlatform,
        voterId: deviceId,
        votedAt: DateTime.now(),
      ),
    );
    await _persist();
    notifyListeners();
  }

  StationVote? myVote(String trainSlug, String stationSlug) {
    for (final vote in _votes) {
      if (vote.trainSlug == trainSlug &&
          vote.stationSlug == stationSlug &&
          vote.voterId == deviceId) {
        return vote;
      }
    }
    return null;
  }

  /// All votes cast by this device (for "My reports").
  List<StationVote> get myVotes =>
      _votes.where((v) => v.voterId == deviceId).toList();

  VoteTally tally(String trainSlug, String stationSlug) {
    final votes = _votes
        .where(
          (v) => v.trainSlug == trainSlug && v.stationSlug == stationSlug,
        )
        .toList();
    return VoteTally.fromVotes(trainSlug, stationSlug, votes);
  }

  /// Reports that a train arrived at / departed from a station, from
  /// a passenger who is at that station. One device = one report per
  /// train + station + kind; reporting again replaces the previous
  /// report. Nothing is confirmed from fewer than
  /// [StationEventTally.minReportsToConfirm] reports.
  Future<void> reportStationEvent({
    required String trainSlug,
    required String stationSlug,
    required StationEventKind kind,
  }) async {
    _events.removeWhere(
      (e) =>
          e.trainSlug == trainSlug &&
          e.stationSlug == stationSlug &&
          e.kind == kind &&
          e.voterId == deviceId,
    );
    _events.add(
      StationEvent(
        trainSlug: trainSlug,
        stationSlug: stationSlug,
        kind: kind,
        voterId: deviceId,
        votedAt: DateTime.now(),
      ),
    );
    await _persist();
    notifyListeners();
  }

  /// This device's station report for one train + station, if any.
  StationEvent? myStationEvent(String trainSlug, String stationSlug) {
    for (final event in _events) {
      if (event.trainSlug == trainSlug &&
          event.stationSlug == stationSlug &&
          event.voterId == deviceId) {
        return event;
      }
    }
    return null;
  }

  StationEventTally stationEventTally(
    String trainSlug,
    String stationSlug,
  ) {
    var arrived = 0;
    var departed = 0;
    for (final event in _events) {
      if (event.trainSlug != trainSlug ||
          event.stationSlug != stationSlug) {
        continue;
      }
      if (event.kind == StationEventKind.arrived) {
        arrived++;
      } else {
        departed++;
      }
    }
    return StationEventTally(
      trainSlug: trainSlug,
      stationSlug: stationSlug,
      arrivedCount: arrived,
      departedCount: departed,
    );
  }
}
