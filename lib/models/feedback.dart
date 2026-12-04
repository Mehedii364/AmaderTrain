/// Feedback / report-a-problem items.
///
/// Sent from the Help section. In v1 items are stored on-device with
/// status "sent (local only)"; when a server exists they are posted to
/// POST /api/v1/feedback (see docs/live-api.md §10).
enum FeedbackKind { feedback, problem }

extension FeedbackKindKey on FeedbackKind {
  String get key => switch (this) {
        FeedbackKind.feedback => 'feedback',
        FeedbackKind.problem => 'problem',
      };

  static FeedbackKind fromKey(String key) => switch (key) {
        'problem' => FeedbackKind.problem,
        _ => FeedbackKind.feedback,
      };
}

class FeedbackItem {
  const FeedbackItem({
    required this.id,
    required this.kind,
    required this.text,
    required this.createdAt,
    this.status = 'sent',
    this.rating = 0,
  });

  final String id;
  final FeedbackKind kind;
  final String text;
  final DateTime createdAt;

  /// Star rating 0–5 (0 = not rated).
  final int rating;

  /// 'sent' = posted to the server; 'queued' = stored on-device
  /// only (server unreachable — never presented as delivered).
  final String status;

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.key,
        'text': text,
        'created_at': createdAt.toIso8601String(),
        'status': status,
        'rating': rating,
      };

  factory FeedbackItem.fromJson(Map<String, dynamic> json) => FeedbackItem(
        id: json['id'] as String? ?? '',
        kind: FeedbackKindKey.fromKey(json['kind'] as String? ?? 'feedback'),
        text: json['text'] as String? ?? '',
        createdAt:
            DateTime.tryParse(json['created_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
        status: json['status'] as String? ?? 'sent',
        rating: (json['rating'] as num?)?.toInt() ?? 0,
      );
}
