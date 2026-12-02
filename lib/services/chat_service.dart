import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/chat_message.dart';
import 'anonymous_id.dart';

/// In-app community chat ("Msg").
///
/// Channels: one per train (channel id = train slug) plus 'general'.
/// Messages are anonymous (device-derived nickname only) and expire
/// after 24 hours. Moderation: any user can report a message; a message
/// reported by 3 different devices is hidden automatically. A small
/// banned-words list blocks common abuse before sending.
///
/// In v1 messages live on-device only; the server contract for sync is
/// in docs/live-api.md. No names, phone numbers or addresses are ever
/// collected — the send box rejects pasted phone-like numbers.
class ChatService extends ChangeNotifier {
  ChatService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _messagesKey = 'chat_messages';
  static const String _reportersKey = 'chat_reporters';

  /// Reports by 3 different devices hide a message.
  static const int reportThreshold = 3;

  static const List<String> bannedWords = [
    // Common abuse — kept short; the server contract documents the
    // full moderation flow (report → hide → human review).
    'fuck', 'shit', 'bitch', 'bastard', 'motherfucker',
    'চুদ', 'মাগি', 'খানকি', 'বোকাচোদা', 'হারামজাদা',
  ];

  final List<ChatMessage> _messages = [];
  final Map<String, Set<String>> _reporters = {};
  String _deviceId = '';

  String get deviceId => _deviceId;

  /// Anonymous nickname in the sender's UI language (stored on the
  /// message, so readers see the sender's language).
  String get myNickname {
    final language = _prefs?.getString('language') ?? 'bn';
    return AppStrings(language).get('chat_passenger_nickname', {
      'n': '${AnonymousId.nicknameNumber(_deviceId)}',
    });
  }

  Future<void> load() async {
    _deviceId = await AnonymousId.get(_prefs);
    final raw = _prefs?.getString(_messagesKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        _messages
          ..clear()
          ..addAll(
            list.whereType<Map<String, dynamic>>().map(
                  ChatMessage.fromJson,
                ),
          );
      } catch (_) {
        _messages.clear();
      }
    }
    final reportersRaw = _prefs?.getString(_reportersKey);
    if (reportersRaw != null && reportersRaw.isNotEmpty) {
      try {
        final map = jsonDecode(reportersRaw) as Map<String, dynamic>;
        _reporters.clear();
        for (final entry in map.entries) {
          _reporters[entry.key] =
              (entry.value as List<dynamic>).map((e) => '$e').toSet();
        }
      } catch (_) {
        _reporters.clear();
      }
    }
    _pruneOld();
    _loadRead();
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _messagesKey,
      jsonEncode(_messages.map((m) => m.toJson()).toList()),
    );
    await _prefs?.setString(
      _reportersKey,
      jsonEncode(
        _reporters.map((k, v) => MapEntry(k, v.toList())),
      ),
    );
  }

  void _pruneOld() {
    final now = DateTime.now();
    _messages.removeWhere((m) => !m.isVisibleAt(now) && m.reportCount == 0);
  }

  /// Returns an error code when the text may not be sent, else null.
  static String? validateText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 'EMPTY';
    if (trimmed.length > 500) return 'TOO_LONG';
    final lower = trimmed.toLowerCase();
    for (final word in bannedWords) {
      if (lower.contains(word)) return 'BLOCKED_WORD';
    }
    // Reject phone-number-like strings (11-digit BD numbers).
    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length >= 11) return 'NO_PHONE_NUMBERS';
    return null;
  }

  Future<String?> send(String channelId, String text) async {
    final error = validateText(text);
    if (error != null) return error;
    final message = ChatMessage(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      channelId: channelId,
      senderNickname: myNickname,
      senderDeviceId: _deviceId,
      text: text.trim(),
      sentAt: DateTime.now(),
    );
    _messages.add(message);
    await _persist();
    notifyListeners();
    return null;
  }

  List<ChatMessage> messagesFor(String channelId, {DateTime? now}) {
    final at = now ?? DateTime.now();
    return _messages
        .where((m) => m.channelId == channelId && m.isVisibleAt(at))
        .toList()
      ..sort((a, b) => a.sentAt.compareTo(b.sentAt));
  }

  /// Messages reported at least once (admin moderation queue).
  List<ChatMessage> get reportedMessages =>
      _messages.where((m) => m.reportCount > 0).toList()
        ..sort((a, b) => b.reportCount.compareTo(a.reportCount));

  /// All messages on this device (admin moderation queue).
  List<ChatMessage> get allMessages =>
      List<ChatMessage>.unmodifiable(_messages);

  /// Reports a message. Returns true when this report hid the message.
  Future<bool> report(String messageId) async {
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index < 0) return false;
    final reporters =
        _reporters.putIfAbsent(messageId, () => <String>{});
    if (!reporters.add(_deviceId)) return false; // already reported
    final message = _messages[index];
    final updated = message.copyWith(
      reportCount: message.reportCount + 1,
      hidden: message.reportCount + 1 >= reportThreshold ? true : null,
    );
    _messages[index] = updated;
    await _persist();
    notifyListeners();
    return updated.hidden;
  }

  bool isMine(ChatMessage message) => message.senderDeviceId == _deviceId;

  /// Last-read timestamps per channel, for unread counts. Persisted
  /// in SharedPreferences (key `chat_last_read`).
  static const String _lastReadKey = 'chat_last_read';

  final Map<String, DateTime> _lastRead = {};

  /// Marks a channel as read up to now. Called when the channel is
  /// opened, and when the user sends a message in it.
  Future<void> markRead(String channelId) async {
    _lastRead[channelId] = DateTime.now();
    await _persistRead();
    notifyListeners();
  }

  Future<void> _persistRead() async {
    await _prefs?.setString(
      _lastReadKey,
      jsonEncode(
        _lastRead.map((k, v) => MapEntry(k, v.toIso8601String())),
      ),
    );
  }

  void _loadRead() {
    final raw = _prefs?.getString(_lastReadKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      _lastRead.clear();
      for (final entry in map.entries) {
        final parsed = DateTime.tryParse(entry.value as String? ?? '');
        if (parsed != null) _lastRead[entry.key] = parsed;
      }
    } catch (_) {
      _lastRead.clear();
    }
  }

  /// Unread visible messages in a channel (excluding this device's
  /// own messages). Zero when the channel was never opened and has
  /// no messages after the last read time.
  int unreadCount(String channelId, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final lastRead = _lastRead[channelId];
    return messagesFor(channelId, now: at)
        .where(
          (m) =>
              !isMine(m) &&
              (lastRead == null || m.sentAt.isAfter(lastRead)),
        )
        .length;
  }

  /// Distinct participants of a channel, counted from the visible
  /// (unexpired, not hidden) messages stored on this device. This is
  /// a lower bound, not a server member count — in v1 there is no
  /// server yet, so the UI labels it as participants from stored
  /// messages.
  int memberCount(String channelId, {DateTime? now}) {
    final senders = messagesFor(channelId, now: now)
        .map((m) => m.senderDeviceId)
        .toSet();
    return senders.length;
  }

  /// One summary per channel that has visible messages, newest
  /// activity first. Used by the chats list screen.
  List<ChatChannelSummary> channelSummaries({DateTime? now}) {
    final at = now ?? DateTime.now();
    final byChannel = <String, List<ChatMessage>>{};
    for (final message in _messages) {
      if (!message.isVisibleAt(at)) continue;
      byChannel.putIfAbsent(message.channelId, () => []).add(message);
    }
    final summaries = <ChatChannelSummary>[];
    for (final entry in byChannel.entries) {
      final messages = entry.value
        ..sort((a, b) => a.sentAt.compareTo(b.sentAt));
      summaries.add(
        ChatChannelSummary(
          channelId: entry.key,
          lastMessage: messages.last,
          unread: unreadCount(entry.key, now: at),
          memberCount: messages.map((m) => m.senderDeviceId).toSet().length,
        ),
      );
    }
    summaries.sort(
      (a, b) => b.lastMessage.sentAt.compareTo(a.lastMessage.sentAt),
    );
    return summaries;
  }

  /// Moderation: hide or restore a message. Admin-only in the panel;
  /// the server re-checks the permission (docs/live-api.md §9).
  Future<void> setHidden(String messageId, bool hidden) async {
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    _messages[index] = _messages[index].copyWith(hidden: hidden);
    await _persist();
    notifyListeners();
  }
}

/// Summary of one chat channel for the chats list: last message,
/// unread count and participant count (distinct senders of the
/// visible messages stored on this device — a lower bound, not a
/// server member count).
class ChatChannelSummary {
  const ChatChannelSummary({
    required this.channelId,
    required this.lastMessage,
    required this.unread,
    required this.memberCount,
  });

  final String channelId;
  final ChatMessage lastMessage;
  final int unread;
  final int memberCount;
}
