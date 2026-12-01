/// In-app community chat ("Msg").
///
/// Channels: one per train (channel id = train slug) plus one "general"
/// channel for all passengers. Messages are anonymous: the sender is
/// shown only as a device-derived nickname ("যাত্রী #1234"), never a
/// real name or phone number.
///
/// Moderation (honesty rule): every message can be reported. A message
/// reported by 3 different devices is hidden automatically ("reported —
/// hidden pending review"). A small banned-words list blocks the most
/// common abuse before sending. Messages expire after 24 hours.
/// In v1 messages live on-device only; the server contract for sync is
/// in docs/live-api.md.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.channelId,
    required this.senderNickname,
    required this.senderDeviceId,
    required this.text,
    required this.sentAt,
    this.reportCount = 0,
    this.hidden = false,
  });

  final String id;

  /// Train slug, or 'general'.
  final String channelId;

  /// Anonymous nickname, e.g. "যাত্রী #1234".
  final String senderNickname;

  final String senderDeviceId;
  final String text;
  final DateTime sentAt;

  /// How many distinct devices reported this message.
  final int reportCount;

  /// True when hidden by moderation (report threshold reached).
  final bool hidden;

  /// A message is shown only while it is fresh and not hidden.
  bool isVisibleAt(DateTime now) =>
      !hidden && now.difference(sentAt) <= const Duration(hours: 24);

  ChatMessage copyWith({int? reportCount, bool? hidden}) => ChatMessage(
        id: id,
        channelId: channelId,
        senderNickname: senderNickname,
        senderDeviceId: senderDeviceId,
        text: text,
        sentAt: sentAt,
        reportCount: reportCount ?? this.reportCount,
        hidden: hidden ?? this.hidden,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'channel_id': channelId,
        'sender_nickname': senderNickname,
        'sender_device_id': senderDeviceId,
        'text': text,
        'sent_at': sentAt.toIso8601String(),
        'report_count': reportCount,
        'hidden': hidden,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'] as String? ?? '',
        channelId: json['channel_id'] as String? ?? 'general',
        senderNickname: json['sender_nickname'] as String? ?? '',
        senderDeviceId: json['sender_device_id'] as String? ?? '',
        text: json['text'] as String? ?? '',
        sentAt: DateTime.tryParse(json['sent_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        reportCount: (json['report_count'] as num?)?.toInt() ?? 0,
        hidden: json['hidden'] as bool? ?? false,
      );
}
