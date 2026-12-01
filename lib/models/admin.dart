/// Roles & permissions — AuthN separate from AuthZ (standing rule).
///
/// Authentication ("who are you?") is the login/session in AuthService.
/// Authorization ("what can you do?") is THIS file: a role → permission
/// matrix. The role comes from the SERVER session (User.role); the
/// client only uses it to hide/disable UI. Every admin action is
/// enforced server-side on each request: the server returns
/// 401 UNAUTHENTICATED (not logged in) or 403 FORBIDDEN (logged in but
/// the role lacks the permission). The client MUST surface those two
/// states distinctly and MUST NOT treat a client-side role check as
/// authorization — see AdminService and docs/live-api.md §9.
enum AppRole { user, moderator, admin }

extension AppRoleKey on AppRole {
  String get key => switch (this) {
        AppRole.user => 'user',
        AppRole.moderator => 'moderator',
        AppRole.admin => 'admin',
      };

  static AppRole fromKey(String? key) => switch (key) {
        'moderator' => AppRole.moderator,
        'admin' => AppRole.admin,
        _ => AppRole.user,
      };
}

/// One permission = one admin capability. Each admin endpoint requires
/// exactly one permission (see docs/live-api.md §9).
enum AdminPermission {
  viewDashboard,
  manageUsers,
  blockUsers,
  moderateChat,
  moderateLostFound,
  moderateRatings,
  verifyReports,
  manageData,
  sendAnnouncements,
  configurePoints,
}

/// Role → permission matrix. Pure logic, unit-tested.
///
/// - user: nothing (normal passenger).
/// - moderator: moderate chat / Lost & Found / ratings, verify reports.
/// - admin: everything, including user management, data edits,
///   announcements and points rules.
class RolePermissions {
  RolePermissions._();

  static const Map<AppRole, Set<AdminPermission>> matrix = {
    AppRole.user: {},
    AppRole.moderator: {
      AdminPermission.viewDashboard,
      AdminPermission.moderateChat,
      AdminPermission.moderateLostFound,
      AdminPermission.moderateRatings,
      AdminPermission.verifyReports,
    },
    AppRole.admin: {
      AdminPermission.viewDashboard,
      AdminPermission.manageUsers,
      AdminPermission.blockUsers,
      AdminPermission.moderateChat,
      AdminPermission.moderateLostFound,
      AdminPermission.moderateRatings,
      AdminPermission.verifyReports,
      AdminPermission.manageData,
      AdminPermission.sendAnnouncements,
      AdminPermission.configurePoints,
    },
  };

  static bool can(AppRole role, AdminPermission permission) =>
      matrix[role]?.contains(permission) ?? false;
}

/// One user row as the admin API returns it.
class AdminUser {
  const AdminUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.blocked = false,
    this.createdAt,
  });

  final int id;
  final String name;
  final String email;
  final AppRole role;
  final bool blocked;
  final DateTime? createdAt;

  AdminUser copyWith({AppRole? role, bool? blocked}) => AdminUser(
        id: id,
        name: name,
        email: email,
        role: role ?? this.role,
        blocked: blocked ?? this.blocked,
        createdAt: createdAt,
      );

  factory AdminUser.fromJson(Map<String, dynamic> json) => AdminUser(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: json['name'] as String? ?? '',
        email: json['email'] as String? ?? '',
        role: AppRoleKey.fromKey(json['role'] as String?),
        blocked: json['blocked'] as bool? ?? false,
        createdAt: json['created_at'] == null
            ? null
            : DateTime.tryParse(json['created_at'] as String),
      );
}
