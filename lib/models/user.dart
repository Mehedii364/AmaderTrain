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
  });

  final int id;
  final String name;
  final String email;
  final String? langPref;
  final String role;

  factory User.fromJson(Map<String, dynamic> json) => User(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: json['name'] as String? ?? '',
        email: json['email'] as String? ?? '',
        langPref: json['lang_pref'] as String?,
        role: json['role'] as String? ?? 'user',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'lang_pref': langPref,
        'role': role,
      };
}
