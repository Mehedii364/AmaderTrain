import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../map/track_geometry.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/train.dart';
import 'local_data_service.dart';
import 'passenger_gps_logic.dart';

/// In-memory store of live reports on this device (own shares +
/// reports fetched from the server), plus locally recorded delay
/// observations.
///
/// Phase গ hardening: positions are kept per sharer (device
/// hash), every incoming fix — own, server or RTDB peer — is
/// route-validated before it can move the dot, and the dot the
/// map shows is the median of the sharers that passed
/// validation. [tierFor] exposes the reliability tier and
/// [sharerCountFor] the sharer count so every surface labels
/// the position honestly (verified GPS / single report /
/// timetable estimate).
///
/// Reports expire 10 minutes after they are reported — expired
/// reports are filtered out everywhere, so no stale dot stays
/// on the map. Everything here is user-reported and labelled
/// as such; nothing is ever presented as official railway data.
class LiveReportStore extends ChangeNotifier {
  LiveReportStore({
    required LocalDataService local,
    SharedPreferences? prefs,
    RoutePath? Function(String trainSlug)? routeResolver,
  })  : _local = local,
        _prefs = prefs,
        _routeResolver = routeResolver;

  final LocalDataService _local;
  final SharedPreferences? _prefs;
  final RoutePath? Function(String trainSlug)? _routeResolver;

  final List<DelayObservation> _delays = [];

  /// Reports shared by THIS device (GPS sharing), keyed by train slug.
  final Map<String, LiveReport> _myReports = {};

  /// Sharer key of this device's own share (its device hash, or
  /// [_mineKey] before the hash is known).
  String _mySharerKey = _mineKey;
  static const String _mineKey = '__mine__';
  static const String _serverKey = '__server__';

  /// Per-train sharer states, keyed by device hash (or
  /// [_mineKey] / [_serverKey] for hash-less paths).
  final Map<String, Map<String, _SharerState>> _sharers = {};

  /// "Position right?" votes per train, keyed by voter hash.
  final Map<String, Map<String, PositionVote>> _votes = {};

  String? _myVoterHash;

  final Map<String, RoutePath?> _routeCache = {};

  /// This device's share history (newest first, max 50).
  ///
  /// Privacy rule (Phase গ): an event records only WHICH train was
  /// shared and WHEN the session started — never coordinates. No
  /// location history is kept anywhere in the app.
  final List<_MyShareEvent> _myShareEvents = [];

  /// This device's currently active share, if any (for the live map
  /// "you are here" marker and the profile's trips-shared count).
  LiveReport? get myActiveReport {
    final now = DateTime.now();
    for (final report in _myReports.values) {
      if (report.isActiveAt(now)) return report;
    }
    return null;
  }

  List<_MyShareEvent> get myShareEvents =>
      List<_MyShareEvent>.unmodifiable(_myShareEvents);

  static const String _delaysKey = 'delay_observations';

  /// Loads persisted delay observations (reports themselves are never
  /// persisted — a report older than 10 minutes is worthless).
  Future<void> load() async {
    final raw = _prefs?.getString(_delaysKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _delays
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(
                DelayObservation.fromJson,
              ),
        );
    } catch (_) {
      // Corrupt cache: start fresh rather than crash.
      _delays.clear();
    }
  }

  Future<void> _persistDelays() async {
    await _prefs?.setString(
      _delaysKey,
      jsonEncode(_delays.map((d) => d.toJson()).toList()),
    );
  }

  // ---- Routes ----

  /// The route path used to validate [trainSlug]'s fixes
  /// (cached; routes are static per dataset). Null when the
  /// train has no usable route geometry — its fixes then stay
  /// unvalidated and its tier stays capped, honestly.
  RoutePath? routeFor(String trainSlug) {
    if (_routeCache.containsKey(trainSlug)) return _routeCache[trainSlug];
    final resolver = _routeResolver;
    final route =
        resolver != null ? resolver(trainSlug) : _defaultRouteFor(trainSlug);
    _routeCache[trainSlug] = route;
    return route;
  }

  RoutePath? _defaultRouteFor(String trainSlug) {
    final train = _local.trainBySlug(trainSlug);
    if (train == null) return null;
    final stops = _local.stopsForTrain(train.id);
    if (stops.length < 2) return null;
    final now = DateTime.now();
    final track = assembleTrack(stops, _local.trackGeometry);
    if (!track.isUsable) {
      return buildRoutePath(stops, journeyDate: now);
    }
    return buildRoutePath(
      stops,
      trackPoints: [
        for (final p in track.points) GeoPoint(p.latitude, p.longitude),
      ],
      stopPointIndex: track.stopPointIndex,
      journeyDate: now,
    );
  }

  TrainSummary _trainFor(String trainSlug) =>
      _local.trainBySlug(trainSlug) ??
      TrainSummary(
        id: 0,
        slug: trainSlug,
        trainNumber: trainSlug,
        nameEn: trainSlug,
        nameBn: '',
        scheduleAvailable: false,
      );

  // ---- Sharer intake (all paths validated the same way) ----

  /// Feeds one fix from sharer [sharerKey] into the store.
  /// Returns true when the train's merged position changed.
  bool _ingestFix({
    required String trainSlug,
    required String sharerKey,
    required GpsFix fix,
    required DateTime expiresAt,
    required DateTime now,
  }) {
    if (!expiresAt.isAfter(now)) return false;
    final before = _mergedFor(trainSlug, now);
    final sharers = _sharers.putIfAbsent(trainSlug, () => {});
    final state = sharers.putIfAbsent(sharerKey, _SharerState.new);
    if (state.lastEntryAt != null &&
        !fix.at.isAfter(state.lastEntryAt!)) {
      return false; // echo or stale replay: never regresses the dot
    }
    final validation = validateGpsFix(
      fix: fix,
      route: routeFor(trainSlug),
      previous: state.fix,
      previousProjection: state.projection,
    );
    state.lastEntryAt = fix.at;
    state.expiresAt = expiresAt;
    if (validation.accepted) {
      state.fix = fix;
      state.projection = validation.projection;
      state.routeChecked = validation.routeChecked;
      state.demoted = false;
    } else {
      // A rejected fix never moves the dot; the sharer is
      // demoted until a later fix validates again.
      state.demoted = true;
    }
    final after = _mergedFor(trainSlug, now);
    return !_sameMerged(before, after);
  }

  bool _sameMerged(_Merged? a, _Merged? b) {
    if (a == null || b == null) return a == b;
    return a.position.lat == b.position.lat &&
        a.position.lng == b.position.lng &&
        a.position.newestAt == b.position.newestAt &&
        a.validationPassed == b.validationPassed &&
        a.position.sharerCount == b.position.sharerCount &&
        a.position.agreeingCount == b.position.agreeingCount;
  }

  /// Adds a validated report from this device (or a peer report fetched
  /// from the server). Returns the train's merged [LiveReport].
  /// Pass [mine] = true for reports this device shared (GPS sharing):
  /// they are tracked separately so the live map can show "you" and
  /// the profile can count trips shared. [sharerHash] is this
  /// device's RTDB device hash when known, so the local dot and
  /// the RTDB echo merge as one sharer instead of two.
  LiveReport addReport({
    required String trainSlug,
    required double lat,
    required double lng,
    double? speedKmh,
    DateTime? reportedAt,
    bool mine = false,
    bool recordShareEvent = true,
    String? sharerHash,
  }) {
    final at = reportedAt ?? DateTime.now();
    final now = at;
    final train = _trainFor(trainSlug);
    final ownReport = LiveReport(
      train: train,
      position: LivePosition(
        lat: lat,
        lng: lng,
        speedKmh: speedKmh,
        reportedAt: at,
        expiresAt: at.add(const Duration(minutes: 10)),
        isUserReported: true,
      ),
    );
    if (mine) {
      _myReports[trainSlug] = ownReport;
      _mySharerKey = sharerHash ?? _mineKey;
      if (sharerHash != null) _myVoterHash = sharerHash;
      // One history event per sharing SESSION, not per GPS update:
      // the session service passes recordShareEvent only for its
      // first publish. The event holds no coordinates (see above).
      if (recordShareEvent) {
        _myShareEvents.insert(
          0,
          _MyShareEvent(trainSlug: trainSlug, at: at),
        );
        if (_myShareEvents.length > 50) {
          _myShareEvents.removeRange(50, _myShareEvents.length);
        }
      }
    }
    _ingestFix(
      trainSlug: trainSlug,
      sharerKey: sharerHash ?? (mine ? _mineKey : _serverKey),
      fix: GpsFix(lat: lat, lng: lng, speedKmh: speedKmh, at: at),
      expiresAt: at.add(const Duration(minutes: 10)),
      now: now,
    );
    notifyListeners();
    return reportFor(trainSlug, now: now) ?? ownReport;
  }

  /// Feeds one server (PHP) report into the sharer merge. The
  /// server gives one position per train with no sharer
  /// identity, so it counts as one anonymous sharer — still
  /// route-validated here before it can move the dot.
  void addServerReport(LiveReport report, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final position = report.position;
    final reportedAt = position.reportedAt ?? at;
    final changed = _ingestFix(
      trainSlug: report.train.slug,
      sharerKey: _serverKey,
      fix: GpsFix(
        lat: position.lat,
        lng: position.lng,
        speedKmh: position.speedKmh,
        at: reportedAt,
      ),
      expiresAt:
          position.expiresAt ?? reportedAt.add(const Duration(minutes: 10)),
      now: at,
    );
    if (changed) notifyListeners();
  }

  /// Merges passenger GPS entries received from Firebase RTDB.
  ///
  /// Every entry is route-validated against its sharer's
  /// previous fix: a teleporting or off-route entry never moves
  /// the dot and demotes that sharer until a consistent fix
  /// arrives. Entries older than (or equal to) the sharer's
  /// last entry are dropped, so an RTDB echo of this device's
  /// own share never regresses the map. Returns how many trains
  /// changed.
  int mergeGpsEntries(List<ParsedGpsEntry> entries, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final changedSlugs = <String>{};
    for (final entry in entries) {
      final changed = _ingestFix(
        trainSlug: entry.trainSlug,
        sharerKey: entry.deviceHash,
        fix: GpsFix(
          lat: entry.lat,
          lng: entry.lng,
          speedKmh: entry.speedKmh,
          at: entry.reportedAt,
        ),
        expiresAt: entry.expiresAt,
        now: at,
      );
      if (changed) changedSlugs.add(entry.trainSlug);
    }
    if (changedSlugs.isNotEmpty) notifyListeners();
    return changedSlugs.length;
  }

  // ---- Merged position, tier, sharer count ----

  _Merged? _mergedFor(String trainSlug, DateTime now) {
    final sharers = _sharers[trainSlug];
    if (sharers == null) return null;
    final active = <_SharerState>[
      for (final state in sharers.values)
        if (state.fix != null &&
            state.expiresAt != null &&
            state.expiresAt!.isAfter(now))
          state,
    ];
    if (active.isEmpty) return null;
    final validated = <_SharerState>[
      for (final state in active)
        if (state.routeChecked && !state.demoted) state,
    ];
    final basis = validated.isNotEmpty ? validated : active;
    final merged = mergeSharerPositions([
      for (final state in basis) state.fix!,
    ]);
    if (merged == null) return null;
    // Speed and expiry come from the freshest basis sharer.
    var freshest = basis.first;
    var latestExpiry = basis.first.expiresAt!;
    for (final state in basis) {
      if (state.fix!.at.isAfter(freshest.fix!.at)) freshest = state;
      if (state.expiresAt!.isAfter(latestExpiry)) {
        latestExpiry = state.expiresAt!;
      }
    }
    return _Merged(
      position: MergedGpsPosition(
        lat: merged.lat,
        lng: merged.lng,
        sharerCount: active.length,
        agreeingCount: merged.agreeingCount,
        newestAt: merged.newestAt,
        oldestAt: merged.oldestAt,
      ),
      validationPassed: validated.isNotEmpty,
      speedKmh: freshest.fix!.speedKmh,
      expiresAt: latestExpiry,
    );
  }

  LiveReport? _mergedReport(String trainSlug, DateTime now) {
    final merged = _mergedFor(trainSlug, now);
    if (merged == null) return null;
    return LiveReport(
      train: _trainFor(trainSlug),
      position: LivePosition(
        lat: merged.position.lat,
        lng: merged.position.lng,
        speedKmh: merged.speedKmh,
        reportedAt: merged.position.newestAt,
        expiresAt: merged.expiresAt,
        isUserReported: true,
      ),
    );
  }

  /// Active (unexpired) merged reports, newest first.
  List<LiveReport> activeReports({DateTime? now}) {
    final at = now ?? DateTime.now();
    final reports = <LiveReport>[];
    for (final slug in _sharers.keys) {
      final report = _mergedReport(slug, at);
      if (report != null) reports.add(report);
    }
    reports.sort((a, b) => (b.position.reportedAt ?? b.position.expiresAt ?? at)
        .compareTo(a.position.reportedAt ?? a.position.expiresAt ?? at));
    return reports;
  }

  LiveReport? reportFor(String trainSlug, {DateTime? now}) =>
      _mergedReport(trainSlug, now ?? DateTime.now());

  /// The merged sharer position behind [reportFor], or null
  /// when no GPS sharer is active for the train.
  MergedGpsPosition? mergedPositionFor(String trainSlug, {DateTime? now}) =>
      _mergedFor(trainSlug, now ?? DateTime.now())?.position;

  /// How many distinct passengers are actively sharing this
  /// train's position right now.
  int sharerCountFor(String trainSlug, {DateTime? now}) =>
      mergedPositionFor(trainSlug, now: now)?.sharerCount ?? 0;

  /// True when the merged position rests on route-validated
  /// fixes (a precondition of the verified tier).
  bool routeValidatedFor(String trainSlug, {DateTime? now}) =>
      _mergedFor(trainSlug, now ?? DateTime.now())?.validationPassed ?? false;

  /// Reliability tier of the train's displayed position:
  /// verified GPS, single passenger report, or timetable
  /// estimate (no GPS). See [reliabilityTier] for the rules.
  ReliabilityTier tierFor(String trainSlug, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final merged = _mergedFor(trainSlug, at);
    if (merged == null) return ReliabilityTier.estimate;
    final tally = voteTallyFor(trainSlug, now: at);
    return reliabilityTier(
      hasGps: true,
      validationPassed: merged.validationPassed,
      agreeingSharers: merged.position.agreeingCount,
      confirmVotes: tally.confirm,
      rejectVotes: tally.reject,
    );
  }

  // ---- "Position right?" votes ----

  /// Records this device's voter identity (its RTDB device
  /// hash) so [myVoteFor] can find its own vote.
  void setMyVoterHash(String voterHash) {
    _myVoterHash = voterHash;
  }

  String? get myVoterHash => _myVoterHash;

  /// Records one vote (own or merged from RTDB). One current
  /// vote per voter: a newer vote replaces the older.
  void recordVote(PositionVote vote) {
    final votes = _votes.putIfAbsent(vote.trainSlug, () => {});
    final existing = votes[vote.voterHash];
    if (existing != null && !vote.at.isAfter(existing.at)) return;
    votes[vote.voterHash] = vote;
    notifyListeners();
  }

  /// Merges votes received from RTDB. Returns how many votes
  /// changed.
  int mergeVotes(String trainSlug, List<PositionVote> votes) {
    final map = _votes.putIfAbsent(trainSlug, () => {});
    var changed = 0;
    for (final vote in votes) {
      final existing = map[vote.voterHash];
      if (existing == null || vote.at.isAfter(existing.at)) {
        map[vote.voterHash] = vote;
        changed++;
      }
    }
    if (changed > 0) notifyListeners();
    return changed;
  }

  /// Current confirm/reject counts for [trainSlug].
  ({int confirm, int reject}) voteTallyFor(String trainSlug, {DateTime? now}) =>
      tallyPositionVotes(
        _votes[trainSlug]?.values ?? const <PositionVote>[],
        now ?? DateTime.now(),
      );

  /// This device's current vote on [trainSlug]: true =
  /// "ঠিক আছে", false = "ভুল", null = not voted (or expired).
  bool? myVoteFor(String trainSlug, {DateTime? now}) {
    final hash = _myVoterHash;
    if (hash == null) return null;
    final vote = _votes[trainSlug]?[hash];
    if (vote == null) return null;
    if (!vote.expiresAt.isAfter(now ?? DateTime.now())) return null;
    return vote.confirm;
  }

  // ---- Session housekeeping ----

  /// Removes this device's active share for [trainSlug] (the user
  /// stopped sharing, or the train reached its destination). The
  /// map dot disappears immediately unless peer sharers remain,
  /// in which case their merged position takes over.
  void clearMyReport(String trainSlug) {
    final hadMine = _myReports.remove(trainSlug) != null;
    final removedSharer = _sharers[trainSlug]?.remove(_mySharerKey) != null;
    final removedFallback = _mySharerKey != _mineKey
        ? _sharers[trainSlug]?.remove(_mineKey) != null
        : false;
    if (hadMine || removedSharer || removedFallback) notifyListeners();
  }

  void pruneExpired({DateTime? now}) {
    final at = now ?? DateTime.now();
    var changed = false;
    for (final sharers in _sharers.values) {
      final before = sharers.length;
      sharers.removeWhere(
        (_, state) => state.expiresAt == null || !state.expiresAt!.isAfter(at),
      );
      if (sharers.length != before) changed = true;
    }
    _sharers.removeWhere((_, sharers) => sharers.isEmpty);
    final myBefore = _myReports.length;
    _myReports.removeWhere((_, r) => !r.isActiveAt(at));
    if (_myReports.length != myBefore) changed = true;
    for (final votes in _votes.values) {
      final before = votes.length;
      votes.removeWhere((_, vote) => !vote.expiresAt.isAfter(at));
      if (votes.length != before) changed = true;
    }
    _votes.removeWhere((_, votes) => votes.isEmpty);
    if (changed) notifyListeners();
  }

  /// Records a delay observation (max 50 kept, newest first).
  Future<void> recordDelay(DelayObservation observation) async {
    _delays.removeWhere(
      (d) =>
          d.trainSlug == observation.trainSlug &&
          d.stationSlug == observation.stationSlug &&
          d.observedAt.day == observation.observedAt.day,
    );
    _delays.insert(0, observation);
    if (_delays.length > 50) _delays.removeRange(50, _delays.length);
    await _persistDelays();
    notifyListeners();
  }

  List<DelayObservation> recentDelays({int limit = 10}) =>
      List<DelayObservation>.unmodifiable(_delays.take(limit));

  List<DelayObservation> delaysForTrain(String trainSlug) =>
      _delays.where((d) => d.trainSlug == trainSlug).toList();
}

/// One sharer's latest state in the merge.
class _SharerState {
  GpsFix? fix;
  RouteProjection? projection;
  bool routeChecked = false;
  bool demoted = false;
  DateTime? lastEntryAt;
  DateTime? expiresAt;
}

/// A train's merged sharer position plus its validation basis.
class _Merged {
  const _Merged({
    required this.position,
    required this.validationPassed,
    required this.speedKmh,
    required this.expiresAt,
  });

  final MergedGpsPosition position;
  final bool validationPassed;
  final double? speedKmh;
  final DateTime expiresAt;
}

/// One GPS sharing session started by this device.
///
/// Holds the train and the session start time only — coordinates
/// are deliberately NOT stored (no location history, Phase গ).
class _MyShareEvent {
  const _MyShareEvent({
    required this.trainSlug,
    required this.at,
  });

  final String trainSlug;
  final DateTime at;
}
