/// User profile (local profile in v1; synced to the account when a
/// server exists).
///
/// Display name is required; phone and email are OPTIONAL and are
/// stored on-device only in v1 — they are never shown to other users
/// and never put into chat messages or posts. The photo is a local
/// file path (picked from the gallery); in v1 it stays on the device.
class UserProfile {
  const UserProfile({
    required this.displayName,
    this.phone,
    this.email,
    this.homeStationSlug,
    this.homeStationNameEn,
    this.photoPath,
    required this.createdAt,
  });

  final String displayName;

  /// Optional, private. Never displayed publicly.
  final String? phone;

  /// Optional, private. Never displayed publicly.
  final String? email;

  final String? homeStationSlug;
  final String? homeStationNameEn;

  /// Local file path of the profile photo, or null.
  final String? photoPath;

  final DateTime createdAt;

  UserProfile copyWith({
    String? displayName,
    String? phone,
    String? email,
    String? homeStationSlug,
    String? homeStationNameEn,
    String? photoPath,
    bool clearPhoto = false,
  }) =>
      UserProfile(
        displayName: displayName ?? this.displayName,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        homeStationSlug: homeStationSlug ?? this.homeStationSlug,
        homeStationNameEn: homeStationNameEn ?? this.homeStationNameEn,
        photoPath: clearPhoto ? null : (photoPath ?? this.photoPath),
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'display_name': displayName,
        'phone': phone,
        'email': email,
        'home_station_slug': homeStationSlug,
        'home_station_name_en': homeStationNameEn,
        'photo_path': photoPath,
        'created_at': createdAt.toIso8601String(),
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        displayName: json['display_name'] as String? ?? '',
        phone: json['phone'] as String?,
        email: json['email'] as String?,
        homeStationSlug: json['home_station_slug'] as String?,
        homeStationNameEn: json['home_station_name_en'] as String?,
        photoPath: json['photo_path'] as String?,
        createdAt:
            DateTime.tryParse(json['created_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
      );
}
