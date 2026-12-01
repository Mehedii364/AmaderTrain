/// Audit log — every admin data change is recorded with who/when.
///
/// Data-management edits (train / station / schedule) append an entry
/// here AND to the server audit table (POST /api/v1/admin/audit is
/// implicit in each admin data endpoint — see docs/live-api.md §9).
/// The log is shown in the admin panel's Audit tab.
class AuditLogEntry {
  const AuditLogEntry({
    required this.id,
    required this.actor,
    required this.action,
    required this.target,
    required this.details,
    required this.at,
  });

  final String id;

  /// Who made the change (admin display name / "you (local)").
  final String actor;

  /// e.g. 'train.edit', 'station.edit', 'schedule.edit', 'user.block',
  /// 'user.role', 'announcement.send', 'points.rules'.
  final String action;

  /// What was changed, e.g. 'train:subarna-express' or 'user:42'.
  final String target;

  final String details;
  final DateTime at;

  Map<String, dynamic> toJson() => {
        'id': id,
        'actor': actor,
        'action': action,
        'target': target,
        'details': details,
        'at': at.toIso8601String(),
      };

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) =>
      AuditLogEntry(
        id: json['id'] as String? ?? '',
        actor: json['actor'] as String? ?? '',
        action: json['action'] as String? ?? '',
        target: json['target'] as String? ?? '',
        details: json['details'] as String? ?? '',
        at: DateTime.tryParse(json['at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}
