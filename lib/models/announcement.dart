/// Announcements — notices from admins to all users.
///
/// Created in the admin panel (permission: sendAnnouncements, enforced
/// server-side). Shown as a banner on the home screen until dismissed.
/// In v1 announcements are local; the server feed is
/// GET /api/v1/announcements (docs/live-api.md §9).
class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    required this.createdBy,
    required this.createdAt,
    this.active = true,
  });

  final String id;
  final String title;
  final String body;
  final String createdBy;
  final DateTime createdAt;
  final bool active;

  Announcement copyWith({bool? active}) => Announcement(
        id: id,
        title: title,
        body: body,
        createdBy: createdBy,
        createdAt: createdAt,
        active: active ?? this.active,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'created_by': createdBy,
        'created_at': createdAt.toIso8601String(),
        'active': active,
      };

  factory Announcement.fromJson(Map<String, dynamic> json) => Announcement(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        createdBy: json['created_by'] as String? ?? '',
        createdAt:
            DateTime.tryParse(json['created_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
        active: json['active'] as bool? ?? true,
      );
}
