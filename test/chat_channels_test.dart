import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:train_tracker_bd/services/chat_service.dart';

void main() {
  Future<ChatService> freshChat() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final chat = ChatService(prefs: prefs);
    await chat.load();
    return chat;
  }

  group('ChatService channels', () {
    test('empty: no channel summaries', () async {
      final chat = await freshChat();
      expect(chat.channelSummaries(), isEmpty);
    });

    test('last message, unread and member counts per channel', () async {
      final chat = await freshChat();
      // Two messages in the Ekota channel from two different devices
      // is impossible to fake through send() (one device id), so the
      // member count here is 1 — the device itself. The point of the
      // test: counts are computed from stored messages, never invented.
      await chat.send('ekota-express', 'Hello from Ekota');
      await chat.send('ekota-express', 'Second message');
      await chat.send('general', 'General chat here');

      final summaries = chat.channelSummaries();
      expect(summaries.length, 2);
      // Newest activity first: general was last.
      expect(summaries.first.channelId, 'general');
      final ekota = summaries.firstWhere((s) => s.channelId == 'ekota-express');
      expect(ekota.lastMessage.text, 'Second message');
      expect(ekota.memberCount, 1);
      // Own messages are never unread.
      expect(ekota.unread, 0);
    });

    test('own messages never count as unread, before or after markRead',
        () async {
      final chat = await freshChat();
      await chat.send('ekota-express', 'First');
      expect(chat.unreadCount('ekota-express'), 0);
      await chat.markRead('ekota-express');
      await chat.send('ekota-express', 'Second');
      expect(chat.unreadCount('ekota-express'), 0);
    });

    test('banned words and phone numbers are still rejected', () async {
      final chat = await freshChat();
      final error = await chat.send('general', 'Call me 01712345678');
      expect(error, 'NO_PHONE_NUMBERS');
      expect(chat.channelSummaries(), isEmpty);
    });
  });
}
