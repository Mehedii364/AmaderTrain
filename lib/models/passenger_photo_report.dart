/// Passenger photo reports — a photo of crowding or cleanliness.
///
/// A signed-in passenger photographs their coach (crowding) or the
/// coach interior (cleanliness, scored 1–5). The photo is uploaded to
/// the server, where it stays PENDING until a moderator approves it:
/// only approved photos are ever shown publicly, always labelled
/// "passenger-submitted" with the report time. Nothing here is
/// official railway data, and a photo is never presented as a live
/// status — it shows the coach as it was when the photo was taken.
///
/// Local lifecycle: a report starts as [PassengerPhotoStatus.pendingUpload]
/// on this device (offline or guest), becomes
/// [PassengerPhotoStatus.pending] once the server has it (awaiting
/// moderation), then [PassengerPhotoStatus.approved] or
/// [PassengerPhotoStatus.rejected] after moderation.

import 'crowding.dart';

/// What the photo shows.
enum PassengerPhotoKind { crowding, cleanliness }

extension PassengerPhotoKindKey on PassengerPhotoKind {
  String get key => switch (this) {
        PassengerPhotoKind.crowding => 'crowding',
        PassengerPhotoKind.cleanliness => 'cleanliness',
      };

  /// l10n key for this kind's label.
  String get labelKey => switch (this) {
        PassengerPhotoKind.crowding => 'photo_kind_crowding',
        PassengerPhotoKind.cleanliness => 'photo_kind_cleanliness',
      };

  static PassengerPhotoKind fromKey(String? key) => switch (key) {
        'cleanliness' => PassengerPhotoKind.cleanliness,
        _ => PassengerPhotoKind.crowding,
      };
}

/// Moderation / upload state of one photo report.
enum PassengerPhotoStatus {
  /// Saved on this device only; not yet uploaded (guest or offline).
  pendingUpload,

  /// On the server, waiting for a moderator.
  pending,

  /// Approved by a moderator — publicly visible.
  approved,

  /// Rejected by a moderator — never publicly visible.
  rejected,
}

extension PassengerPhotoStatusKey on PassengerPhotoStatus {
  String get key => switch (this) {
        PassengerPhotoStatus.pendingUpload => 'pending_upload',
        PassengerPhotoStatus.pending => 'pending',
        PassengerPhotoStatus.approved => 'approved',
        PassengerPhotoStatus.rejected => 'rejected',
      };

  /// l10n key for this status's label.
  String get labelKey => switch (this) {
        PassengerPhotoStatus.pendingUpload => 'photo_status_queued',
        PassengerPhotoStatus.pending => 'photo_status_pending_moderation',
        PassengerPhotoStatus.approved => 'photo_status_approved',
        PassengerPhotoStatus.rejected => 'photo_status_rejected',
      };

  /// Unknown values fall back to [PassengerPhotoStatus.pendingUpload]:
  /// a report whose state cannot be read is never treated as public.
  static PassengerPhotoStatus fromKey(String? key) => switch (key) {
        'pending' => PassengerPhotoStatus.pending,
        'approved' => PassengerPhotoStatus.approved,
        'rejected' => PassengerPhotoStatus.rejected,
        _ => PassengerPhotoStatus.pendingUpload,
      };
}

/// One passenger photo report (local record and/or server record).
class PassengerPhotoReport {
  const PassengerPhotoReport({
    required this.id,
    this.serverId,
    required this.trainSlug,
    required this.trainNumber,
    required this.kind,
    this.coach,
    this.level,
    this.cleanlinessScore,
    this.localPhotoPath,
    this.photoUrl,
    required this.reportedAt,
    required this.status,
    required this.deviceId,
    this.uploadErrorCode,
  });

  /// Stable id on this device (local reports: `local-<ts>-<rand>`;
  /// server-only reports: `srv-<serverId>`).
  final String id;

  /// Server row id once uploaded, else null.
  final int? serverId;

  final String trainSlug;
  final String trainNumber;
  final PassengerPhotoKind kind;

  /// Coach letter (ক/খ/গ/ঘ/ঙ/চ/ছ/জ) or 'all' for the whole train.
  /// Null means "not specified" (treated as the whole train).
  final String? coach;

  /// Crowding level — required when [kind] is crowding, else null.
  final CrowdLevel? level;

  /// Cleanliness score 1 (very dirty) … 5 (very clean) — required
  /// when [kind] is cleanliness, else null.
  final int? cleanlinessScore;

  /// Photo file on this device (app documents), when available.
  final String? localPhotoPath;

  /// Absolute URL of the server photo, once uploaded. Approved
  /// photos are public; pending ones are served to the owner/admin
  /// only, so the UI prefers [localPhotoPath] for pending reports.
  final String? photoUrl;

  /// When the passenger took/reported the photo.
  final DateTime reportedAt;

  final PassengerPhotoStatus status;

  /// Anonymous device id of the reporting device (never shown to
  /// other users).
  final String deviceId;

  /// ApiException code of the last failed upload attempt
  /// (e.g. UNAUTHENTICATED, NETWORK_ERROR), for honest UI copy.
  final String? uploadErrorCode;

  /// True only for moderator-approved reports — the only ones the
  /// public strip may show.
  bool get isPubliclyVisible => status == PassengerPhotoStatus.approved;

  bool get hasPhoto =>
      (localPhotoPath != null && localPhotoPath!.isNotEmpty) ||
      (photoUrl != null && photoUrl!.isNotEmpty);

  /// True when the report carries everything an upload needs.
  bool get isValidForUpload {
    if (localPhotoPath == null || localPhotoPath!.isEmpty) return false;
    return switch (kind) {
      PassengerPhotoKind.crowding => level != null,
      PassengerPhotoKind.cleanliness =>
        cleanlinessScore != null &&
            cleanlinessScore! >= 1 &&
            cleanlinessScore! <= 5,
    };
  }

  /// l10n key explaining what is missing, or null when valid.
  String? get validationErrorKey {
    if (localPhotoPath == null || localPhotoPath!.isEmpty) {
      return 'photo_need_photo';
    }
    return switch (kind) {
      PassengerPhotoKind.crowding =>
        level == null ? 'photo_need_level' : null,
      PassengerPhotoKind.cleanliness => (cleanlinessScore == null ||
              cleanlinessScore! < 1 ||
              cleanlinessScore! > 5)
          ? 'photo_need_score'
          : null,
    };
  }

  PassengerPhotoReport copyWith({
    int? serverId,
    String? photoUrl,
    PassengerPhotoStatus? status,
    String? uploadErrorCode,
    bool clearUploadError = false,
  }) {
    return PassengerPhotoReport(
      id: id,
      serverId: serverId ?? this.serverId,
      trainSlug: trainSlug,
      trainNumber: trainNumber,
      kind: kind,
      coach: coach,
      level: level,
      cleanlinessScore: cleanlinessScore,
      localPhotoPath: localPhotoPath,
      photoUrl: photoUrl ?? this.photoUrl,
      reportedAt: reportedAt,
      status: status ?? this.status,
      deviceId: deviceId,
      uploadErrorCode:
          clearUploadError ? null : (uploadErrorCode ?? this.uploadErrorCode),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'server_id': serverId,
        'train_slug': trainSlug,
        'train_number': trainNumber,
        'kind': kind.key,
        'coach': coach,
        'level': level?.key,
        'cleanliness_score': cleanlinessScore,
        'local_photo_path': localPhotoPath,
        'photo_url': photoUrl,
        'reported_at': reportedAt.toIso8601String(),
        'status': status.key,
        'device_id': deviceId,
        'upload_error_code': uploadErrorCode,
      };

  factory PassengerPhotoReport.fromJson(Map<String, dynamic> json) =>
      PassengerPhotoReport(
        id: json['id'] as String? ?? '',
        serverId: (json['server_id'] as num?)?.toInt(),
        trainSlug: json['train_slug'] as String? ?? '',
        trainNumber: json['train_number'] as String? ?? '',
        kind: PassengerPhotoKindKey.fromKey(json['kind'] as String?),
        coach: json['coach'] as String?,
        level: CrowdLevelKey.fromKey(json['level'] as String?),
        cleanlinessScore: (json['cleanliness_score'] as num?)?.toInt(),
        localPhotoPath: json['local_photo_path'] as String?,
        photoUrl: json['photo_url'] as String?,
        reportedAt:
            DateTime.tryParse(json['reported_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
        status: PassengerPhotoStatusKey.fromKey(json['status'] as String?),
        deviceId: json['device_id'] as String? ?? '',
        uploadErrorCode: json['upload_error_code'] as String?,
      );

  /// Builds a report from a server row
  /// (GET /api/v1/passenger-reports/{train} or the upload response).
  /// The server returns a relative `photo_url`
  /// (`api/v1/passenger-reports/photo/<id>`); [baseUrl] makes it
  /// absolute for Image.network. Server rows never carry the
  /// reporter's identity — [deviceId] stays empty for other
  /// passengers' reports.
  factory PassengerPhotoReport.fromServerJson(
    Map<String, dynamic> json, {
    String? baseUrl,
    String deviceId = '',
    String? localId,
    String? localPhotoPath,
  }) {
    final serverId = (json['id'] as num?)?.toInt();
    final rawUrl = json['photo_url'] as String?;
    String? photoUrl;
    if (rawUrl != null && rawUrl.isNotEmpty) {
      if (rawUrl.startsWith('http://') || rawUrl.startsWith('https://')) {
        photoUrl = rawUrl;
      } else if (baseUrl != null && baseUrl.isNotEmpty) {
        final base = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl;
        final path = rawUrl.startsWith('/') ? rawUrl : '/$rawUrl';
        photoUrl = '$base$path';
      } else {
        photoUrl = rawUrl;
      }
    }
    return PassengerPhotoReport(
      id: localId ?? (serverId != null ? 'srv-$serverId' : ''),
      serverId: serverId,
      trainSlug: json['train_slug'] as String? ?? '',
      trainNumber: json['train_number'] as String? ?? '',
      kind: PassengerPhotoKindKey.fromKey(json['kind'] as String?),
      coach: json['coach'] as String?,
      level: CrowdLevelKey.fromKey(json['level'] as String?),
      cleanlinessScore: (json['cleanliness_score'] as num?)?.toInt(),
      localPhotoPath: localPhotoPath,
      photoUrl: photoUrl,
      reportedAt:
          DateTime.tryParse(json['reported_at'] as String? ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0),
      status: PassengerPhotoStatusKey.fromKey(json['status'] as String?),
      deviceId: deviceId,
    );
  }
}
