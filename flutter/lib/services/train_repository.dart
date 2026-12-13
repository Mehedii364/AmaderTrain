import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../models/live_report.dart';
import '../models/station.dart';
import '../models/train.dart';
import 'api_service.dart';
import 'live_cache_service.dart';
import 'live_report_store.dart';
import 'live_validation.dart';
import 'local_data_service.dart';

/// Offline-first repository: the single data source the screens use.
///
/// It IS an [ApiService] (so existing screens and widget tests keep
/// working unchanged), but read methods try the bundled offline dataset
/// first and only fall back to the server when local data cannot answer.
/// Live data merges this device's reports with the server's, newest
/// first, expired reports filtered out.
///
/// Sharing is ANONYMOUS in the 2-in-1 build (docs/live-api.md): no login
/// is required to share a location. A share is stored locally even when
/// the server is unreachable, and the server sync is best-effort.
class TrainRepository extends ApiService {
  TrainRepository({
    required ApiService api,
    required LocalDataService local,
    required LiveReportStore liveStore,
    LiveCacheService? liveCache,
  })  : _api = api,
        _local = local,
        _liveStore = liveStore,
        _liveCache = liveCache,
        super(dio: Dio());

  /// Builds a fully wired repository with a persistent cookie jar,
  /// mirroring [ApiService.create].
  static Future<TrainRepository> create({
    required LocalDataService local,
    required LiveReportStore liveStore,
    LiveCacheService? liveCache,
    String? baseUrl,
  }) async {
    final api = await ApiService.create(baseUrl: baseUrl);
    return TrainRepository(
      api: api,
      local: local,
      liveStore: liveStore,
      liveCache: liveCache,
    );
  }

  final ApiService _api;
  final LocalDataService _local;
  final LiveReportStore _liveStore;
  final LiveCacheService? _liveCache;

  @override
  Future<PagedResult<TrainSummary>> searchTrains({
    String? q,
    String? from,
    String? to,
    int page = 1,
    int perPage = 20,
  }) async {
    try {
      final items =
          await _local.searchTrains(q: q, from: from, to: to);
      return PagedResult<TrainSummary>(
        items: items,
        page: 1,
        perPage: items.length,
        total: items.length,
      );
    } catch (_) {
      return _api.searchTrains(q: q, from: from, to: to, page: page, perPage: perPage);
    }
  }

  @override
  Future<TrainDetail> getTrainDetail(String slug) async {
    try {
      return await _local.getTrainDetail(slug);
    } catch (_) {
      return _api.getTrainDetail(slug);
    }
  }

  @override
  Future<PagedResult<Station>> searchStations({
    String? q,
    int page = 1,
    int perPage = 20,
  }) async {
    try {
      final items = await _local.searchStations(q: q);
      return PagedResult<Station>(
        items: items,
        page: 1,
        perPage: items.length,
        total: items.length,
      );
    } catch (_) {
      return _api.searchStations(q: q, page: page, perPage: perPage);
    }
  }

  @override
  Future<StationBoard> getStationBoard(String slug) async {
    try {
      return await _local.getStationBoard(slug);
    } catch (_) {
      return _api.getStationBoard(slug);
    }
  }

  @override
  Future<TrainLiveStatus> getTrainLive(String slug) async {
    final now = DateTime.now();
    final localReport = _liveStore.reportFor(slug, now: now);
    TrainLiveStatus? remote;
    var remoteOk = false;
    try {
      remote = await _api.getTrainLive(slug);
      remoteOk = true;
    } catch (_) {
      // Server unreachable: local reports + cache still answer.
    }
    final train = _local.trainBySlug(slug) ?? remote?.train;
    if (train == null) {
      throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Train not found.',
      );
    }
    LivePosition? best;
    var fromCache = false;
    DateTime? cachedAt;
    if (localReport != null) best = localReport.position;
    final remoteLive = remote?.live;
    if (remoteLive != null && remoteLive.isActiveAt(now)) {
      // Fresh server data: refresh the offline cache and feed
      // the sharer merge (tier + sharer count include the PHP
      // path, route-validated in the store).
      await _liveCache?.store(slug, remoteLive);
      _liveStore.addServerReport(
        LiveReport(train: train, position: remoteLive),
        now: now,
      );
      if (best == null ||
          (remoteLive.reportedAt != null &&
              best.reportedAt != null &&
              remoteLive.reportedAt!.isAfter(best.reportedAt!))) {
        best = remoteLive;
      }
    } else if (!remoteOk && best == null) {
      // Offline and no local report: fall back to the cached server
      // response while it is still usable, labelled with its time.
      final cached = _liveCache?.freshEntry(slug, now: now);
      if (cached != null &&
          isCacheUsable(
            position: cached.position,
            cachedAt: cached.cachedAt,
            now: now,
          )) {
        best = cached.position;
        fromCache = true;
        cachedAt = cached.cachedAt;
      }
    }
    return TrainLiveStatus(
      train: train,
      live: best,
      fromCache: fromCache,
      cachedAt: cachedAt,
    );
  }

  @override
  Future<List<LiveReport>> getAllLive() async {
    final now = DateTime.now();
    final merged = <String, LiveReport>{};
    for (final report in _liveStore.activeReports(now: now)) {
      merged[report.train.slug] = report;
    }
    try {
      final remote = await _api.getAllLive();
      for (final report in remote) {
        // Refresh the offline cache with fresh server positions
        // and feed the sharer merge for tier/sharer counts.
        await _liveCache?.store(report.train.slug, report.position);
        _liveStore.addServerReport(report, now: now);
        final existing = merged[report.train.slug];
        final remoteAt = report.position.reportedAt;
        final existingAt = existing?.position.reportedAt;
        if (existing == null ||
            (remoteAt != null &&
                (existingAt == null || remoteAt.isAfter(existingAt)))) {
          merged[report.train.slug] = report;
        }
      }
    } catch (_) {
      // Server unreachable: local reports + still-active cache
      // entries answer (cache entries keep their own expiry, so
      // nothing stale is shown as live).
      final cached = _liveCache?.activeEntries(now: now) ?? const {};
      for (final entry in cached.entries) {
        if (merged.containsKey(entry.key)) continue;
        final train = _local.trainBySlug(entry.key);
        if (train == null) continue;
        if (!isCacheUsable(
          position: entry.value.position,
          cachedAt: entry.value.cachedAt,
          now: now,
        )) {
          continue;
        }
        merged[entry.key] =
            LiveReport(train: train, position: entry.value.position);
      }
    }
    return merged.values.toList();
  }

  @override
  Future<SharedReport> shareLocation({
    required String slug,
    required double lat,
    required double lng,
    double? speedKmh,
    double? accuracyM,
    bool recordShareEvent = true,
    String? sharerHash,
    DateTime? reportedAt,
  }) async {
    final now = DateTime.now();
    final at = reportedAt ?? now;
    final train = _local.trainBySlug(slug);
    final error = LiveValidation.validateReport(
      lat: lat,
      lng: lng,
      speedKmh: speedKmh,
      reportedAt: at,
      now: now,
      trainExists: train != null,
      trainRunsToday: train == null ? false : _runsToday(train, now),
    );
    if (error != null) {
      throw ApiException(code: error, message: _messageFor(error));
    }
    final report = _liveStore.addReport(
      trainSlug: slug,
      lat: lat,
      lng: lng,
      speedKmh: speedKmh,
      reportedAt: at,
      mine: true,
      recordShareEvent: recordShareEvent,
      sharerHash: sharerHash,
    );
    // Best-effort server sync — a failed sync never blocks local sharing.
    try {
      await _api.shareLocation(
        slug: slug,
        lat: lat,
        lng: lng,
        speedKmh: speedKmh,
        accuracyM: accuracyM,
        reportedAt: at,
      );
    } catch (_) {
      // Offline: the local report is what the map shows.
    }
    return SharedReport(
      id: 0,
      trainSlug: slug,
      reportedAt: report.position.reportedAt,
      expiresAt: report.position.expiresAt,
      status: 'active',
    );
  }

  /// "Position right?" vote: best-effort PHP sync (the RTDB
  /// path is primary; the local store already recorded the
  /// vote). Returns true when the server accepted it.
  @override
  Future<bool> votePosition({
    required String slug,
    required bool confirm,
  }) =>
      _api.votePosition(slug: slug, confirm: confirm);

  bool _runsToday(TrainSummary train, DateTime now) {
    final offDay = train.offDay;
    if (offDay == null || offDay.isEmpty) return true;
    const weekdays = <String>[
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final today = weekdays[now.weekday - 1];
    return offDay.toLowerCase() != today.toLowerCase();
  }

  static String _messageFor(String code) => switch (code) {
        'UNKNOWN_TRAIN' => 'Unknown train.',
        'TRAIN_NOT_RUNNING_TODAY' => 'This train does not run today.',
        'OUT_OF_RANGE' => 'Location is outside Bangladesh.',
        'IMPLAUSIBLE_SPEED' => 'Reported speed is not plausible.',
        'STALE_REPORT' => 'Report is too old.',
        _ => 'Could not share your location.',
      };

  /// API base URL in use (placeholder until a real backend is configured).
  static String get apiBaseUrl => AppConfig.apiBaseUrl;
}
