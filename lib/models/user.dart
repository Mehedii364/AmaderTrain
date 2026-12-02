/// A logged-in user, as returned by the auth endpoints.
///
/// [role] comes from the server session ('user' | 'moderator' |
/// 'admin'). It drives UI gating only (see AuthZService) — the server
/// re-checks the role on every admin request (401/403).
class User {
  const User({
    required this.id,
    required this.name,
    required this.email,
    this.langPref,
    this.role = 'user',
    this.pointsUnlimited = false,
  });

  final int id;
  final String name;
  final String email;
  final String? langPref;
  final String role;

  /// Server-issued flag: admins have unlimited points
  /// (api_public_user → points_unlimited). The app only renders it;
  /// the server stays the authority on balances.
  final bool pointsUnlimited;

  /// True when this user's points never run out (admins).
  bool get hasUnlimitedPoints => pointsUnlimited || role == 'admin';

  factory User.fromJson(Map<String, dynamic> json) => User(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: json['name'] as String? ?? '',
        email: json['email'] as String? ?? '',
        langPref: json['lang_pref'] as String?,
        role: json['role'] as String? ?? 'user',
        pointsUnlimited: json['points_unlimited'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'lang_pref': langPref,
        'role': role,
        'points_unlimited': pointsUnlimited,
      };
}
