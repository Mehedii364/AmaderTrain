import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/crowding.dart';
import '../models/passenger_photo_report.dart';
import 'anonymous_id.dart';
import 'api_service.dart';

/// Passenger photo reports (crowding / cleanliness photos).
///
/// A report is always saved on-device first
/// ([PassengerPhotoStatus.pendingUpload]), then uploaded when a
/// signed-in session is available. Guests and offline users keep
/// the report queued on the phone — the UI says so honestly and
/// offers a retry; nothing is silently dropped and nothing is
/// shown publicly before moderator approval. Approved reports are
/// fetched per train and cached in memory.
///
/// Photos are passenger-submitted estimates with a report time.
/// They are never presented as official data or live status.
class PassengerPhotoReportService extends ChangeNotifier {
  PassengerPhotoReportService({
    SharedPreferences? prefs,
    ApiService? api,
    ImagePicker? picker,
  })  : _prefs = prefs,
        _apiOverride = api,
        _picker = picker ?? ImagePicker();

  final SharedPreferences? _prefs;
  final ApiService? _apiOverride;
  final ImagePicker _picker;

  static const String _reportsKey = 'passenger_photo_reports';

  /// Picked photos are downscaled to this width and re-encoded at
  /// this quality before storage/upload (server cap is 5 MB).
  static const double pickMaxWidth = 1600;
  static const int pickQuality = 75;

  final List<PassengerPhotoReport> _myReports = [];
  final Map<String, List<PassengerPhotoReport>> _approvedByTrain = {};
  final Set<String> _fetchFailedTrains = {};
  final Set<String> _uploadingIds = {};
  String _deviceId = '';
  ApiService? _api;
  bool _loaded = false;

  String get deviceId => _deviceId;
  bool get isLoaded => _loaded;

  Future<ApiService> _resolveApi() async {
    final override = _apiOverride;
    if (override != null) return override;
    return _api ??= await ApiService.create();
  }

  /// Loads the device id and locally persisted reports.
  Future<void> load() async {
    if (_loaded) return;
    _deviceId = await AnonymousId.get(_prefs);
    final raw = _prefs?.getString(_reportsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        _myReports
          ..clear()
          ..addAll(
            list.whereType<Map<String, dynamic>>().map(
                  PassengerPhotoReport.fromJson,
                ),
          );
        _myReports.sort((a, b) => b.reportedAt.compareTo(a.reportedAt));
      } catch (_) {
        _myReports.clear();
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _reportsKey,
      jsonEncode(_myReports.map((r) => r.toJson()).toList()),
    );
  }

  /// This device's reports for one train, newest first.
  List<PassengerPhotoReport> myReportsFor(String trainSlug) => _myReports
      .where((r) => r.trainSlug == trainSlug)
      .toList()
    ..sort((a, b) => b.reportedAt.compareTo(a.reportedAt));

  /// Approved (public) reports cached for one train, newest first.
  List<PassengerPhotoReport> approvedFor(String trainSlug) =>
      List<PassengerPhotoReport>.unmodifiable(
        _approvedByTrain[trainSlug] ?? const [],
      );

  /// True when the last approved-reports fetch for this train
  /// failed (the cached list, if any, is still shown).
  bool fetchFailedFor(String trainSlug) =>
      _fetchFailedTrains.contains(trainSlug);

  bool isUploading(String reportId) => _uploadingIds.contains(reportId);

  int get pendingUploadCount => _myReports
      .where((r) => r.status == PassengerPhotoStatus.pendingUpload)
      .length;

  /// Picks a photo (camera or gallery), copies it into app
  /// documents and returns the stored path. Returns null when the
  /// user cancels; throws on picker/storage failure so the UI can
  /// show the photo-failed message.
  Future<String?> pickPhoto(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: pickMaxWidth,
      imageQuality: pickQuality,
    );
    if (picked == null) return null;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/passenger_photos');
    await dir.create(recursive: true);
    final ext = _extensionOf(picked.path);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final rand = math.Random().nextInt(1 << 30).toRadixString(16);
    final target = '${dir.path}/pr-$stamp-$rand$ext';
    await File(picked.path).copy(target);
    return target;
  }

  static String _extensionOf(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return '.png';
    if (lower.endsWith('.webp')) return '.webp';
    return '.jpg';
  }

  /// Saves a new report on-device, then tries to upload it.
  ///
  /// Returns the report in its post-attempt state: `pending` when
  /// the server accepted it (awaiting moderation), or
  /// `pendingUpload` with [PassengerPhotoReport.uploadErrorCode]
  /// set when it stayed queued (guest / offline / server error).
  /// Throws ArgumentError when the report is incomplete (no photo,
  /// crowding without a level, cleanliness without a 1–5 score) —
  /// the dialog validates first, so this is a safety net.
  Future<PassengerPhotoReport> submit({
    required String trainSlug,
    required String trainNumber,
    required PassengerPhotoKind kind,
    String? coach,
    CrowdLevel? level,
    int? cleanlinessScore,
    required String photoPath,
  }) async {
    await load();
    final now = DateTime.now();
    final report = PassengerPhotoReport(
      id: 'local-${now.millisecondsSinceEpoch}-'
          '${math.Random().nextInt(1 << 30).toRadixString(16)}',
      trainSlug: trainSlug,
      trainNumber: trainNumber,
      kind: kind,
      coach: coach ?? 'all',
      level: kind == PassengerPhotoKind.crowding ? level : null,
      cleanlinessScore:
          kind == PassengerPhotoKind.cleanliness ? cleanlinessScore : null,
      localPhotoPath: photoPath,
      reportedAt: now,
      status: PassengerPhotoStatus.pendingUpload,
      deviceId: _deviceId,
    );
    if (!report.isValidForUpload) {
      throw ArgumentError('Incomplete photo report: '
          '${report.validationErrorKey}');
    }
    _myReports.insert(0, report);
    await _persist();
    notifyListeners();
    await attemptUpload(report.id);
    return _byId(report.id) ?? report;
  }

  PassengerPhotoReport? _byId(String id) {
    for (final report in _myReports) {
      if (report.id == id) return report;
    }
    return null;
  }

  void _replace(PassengerPhotoReport updated) {
    final index = _myReports.indexWhere((r) => r.id == updated.id);
    if (index < 0) return;
    _myReports[index] = updated;
  }

  /// Tries to upload one queued report. Returns true when the
  /// server accepted it. On failure the report stays queued with
  /// the error code recorded — UNAUTHENTICATED means "sign in to
  /// upload", NETWORK_ERROR means "offline, will retry".
  Future<bool> attemptUpload(String reportId) async {
    final report = _byId(reportId);
    if (report == null ||
        report.status != PassengerPhotoStatus.pendingUpload) {
      return false;
    }
    if (_uploadingIds.contains(reportId)) return false;
    final photoPath = report.localPhotoPath;
    if (photoPath == null || !await File(photoPath).exists()) {
      _replace(report.copyWith(uploadErrorCode: 'PHOTO_FILE_MISSING'));
      await _persist();
      notifyListeners();
      return false;
    }
    _uploadingIds.add(reportId);
    notifyListeners();
    try {
      final api = await _resolveApi();
      final uploaded = await api.uploadPassengerPhotoReport(report);
      _replace(
        report.copyWith(
          serverId: uploaded.serverId,
          photoUrl: uploaded.photoUrl,
          status: PassengerPhotoStatus.pending,
          clearUploadError: true,
        ),
      );
      await _persist();
      return true;
    } on ApiException catch (e) {
      _replace(report.copyWith(uploadErrorCode: e.code));
      await _persist();
      return false;
    } catch (_) {
      _replace(report.copyWith(uploadErrorCode: 'NETWORK_ERROR'));
      await _persist();
      return false;
    } finally {
      _uploadingIds.remove(reportId);
      notifyListeners();
    }
  }

  /// Retries every queued upload (e.g. after signing in or coming
  /// back online). Returns how many uploads succeeded.
  Future<int> retryPendingUploads() async {
    await load();
    var succeeded = 0;
    final queued = _myReports
        .where((r) => r.status == PassengerPhotoStatus.pendingUpload)
        .map((r) => r.id)
        .toList();
    for (final id in queued) {
      if (await attemptUpload(id)) succeeded++;
    }
    return succeeded;
  }

  /// Fetches approved reports for one train into the cache.
  /// Failures keep the previous cache and set [fetchFailedFor].
  Future<void> fetchApproved(String trainSlug) async {
    try {
      final api = await _resolveApi();
      final reports = await api.getPassengerPhotoReports(trainSlug);
      _approvedByTrain[trainSlug] = reports;
      _fetchFailedTrains.remove(trainSlug);
    } catch (_) {
      _fetchFailedTrains.add(trainSlug);
    }
    notifyListeners();
  }

  /// Reconciles local reports with the server's moderation state
  /// (pending → approved/rejected). Best-effort: guests and
  /// offline devices simply keep their local state.
  Future<void> syncMyReports() async {
    await load();
    try {
      final api = await _resolveApi();
      final serverReports = await api.getMyPassengerPhotoReports();
      var changed = false;
      for (final server in serverReports) {
        final serverId = server.serverId;
        if (serverId == null) continue;
        final index = _myReports.indexWhere((r) => r.serverId == serverId);
        if (index >= 0) {
          final local = _myReports[index];
          if (local.status != server.status ||
              local.photoUrl != server.photoUrl) {
            _myReports[index] = local.copyWith(
              photoUrl: server.photoUrl,
              status: server.status,
              clearUploadError: true,
            );
            changed = true;
          }
        } else {
          // Submitted from another device/session of this account:
          // keep it visible as "my report" without a local file.
          _myReports.add(
            PassengerPhotoReport(
              id: 'srv-$serverId',
              serverId: serverId,
              trainSlug: server.trainSlug,
              trainNumber: server.trainNumber,
              kind: server.kind,
              coach: server.coach,
              level: server.level,
              cleanlinessScore: server.cleanlinessScore,
              photoUrl: server.photoUrl,
              reportedAt: server.reportedAt,
              status: server.status,
              deviceId: _deviceId,
            ),
          );
          changed = true;
        }
      }
      if (changed) {
        _myReports.sort((a, b) => b.reportedAt.compareTo(a.reportedAt));
        await _persist();
        notifyListeners();
      }
    } catch (_) {
      // Guest/offline: local state stands.
    }
  }

  /// Deletes a queued (never-uploaded) local report and its photo
  /// file. Uploaded reports are not deleted here — removing a
  /// server copy is a moderation action, and the UI must not
  /// pretend otherwise.
  Future<void> deleteQueuedReport(String reportId) async {
    final report = _byId(reportId);
    if (report == null ||
        report.status != PassengerPhotoStatus.pendingUpload) {
      return;
    }
    _myReports.removeWhere((r) => r.id == reportId);
    await _persist();
    notifyListeners();
    final photo = report.localPhotoPath;
    if (photo != null) {
      try {
        await File(photo).delete();
      } catch (_) {
        // File already gone — fine.
      }
    }
  }
}
