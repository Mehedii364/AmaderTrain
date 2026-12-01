import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/points.dart';
import '../providers/app_state.dart';
import '../services/chat_service.dart';
import '../services/points_service.dart';
import '../widgets/sign_in_gate.dart';

/// Community chat ("Msg").
///
/// Channels: one per train (channel id = train slug) plus 'general'.
/// Messages are anonymous (device nickname only), expire after 24h,
/// and can be reported — 3 reports from different devices hides a
/// message automatically. Phone numbers are rejected at send time.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.channelId, this.title});

  final String channelId;
  final String? title;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _controller = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    // Opening a channel marks it read (drives the unread badge in
    // the chats list). Fire and forget — never blocks the UI.
    unawaited(
      context.read<ChatService>().markRead(widget.channelId),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text;
    if (text.trim().isEmpty || _sending) return;
    // Chat is a signed-in feature: guests see the sign-in prompt.
    final allowed = await SignInGate.ensure(context);
    if (!allowed || !mounted) return;
    setState(() => _sending = true);
    final error = await context.read<ChatService>().send(
          widget.channelId,
          text,
        );
    if (mounted) {
      setState(() => _sending = false);
      if (error == null) {
        _controller.clear();
        // One chat-point per day (the ledger dedupes by refId).
        final now = DateTime.now();
        await context.read<PointsService>().award(
              PointType.chatPost,
              refId: 'chat:${now.year}-${now.month}-${now.day}',
            );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_errorText(error, context))),
        );
      }
    }
  }

  String _errorText(String code, BuildContext context) {
    final strings = context.read<AppState>().strings;
    return switch (code) {
      'TOO_LONG' => strings.get('chat_too_long'),
      'BLOCKED_WORD' => strings.get('chat_blocked'),
      'NO_PHONE_NUMBERS' => strings.get('chat_no_phone'),
      _ => strings.errorGeneric,
    };
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final chat = context.watch<ChatService>();
    final messages = chat.messagesFor(widget.channelId);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? strings.get('chat_general')),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            color: Colors.amber.shade50,
            child: Text(
              strings.get('chat_rules'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: messages.isEmpty
                ? Center(child: Text(strings.get('chat_empty')))
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final message = messages[index];
                      final mine = chat.isMine(message);
                      return Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Card(
                          color: mine
                              ? Theme.of(context)
                                  .colorScheme
                                  .primaryContainer
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      message.senderNickname,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      appState.formatTimeOfDay(message.sentAt),
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall,
                                    ),
                                    if (!mine)
                                      IconButton(
                                        icon: const Icon(Icons.flag, size: 16),
                                        tooltip: strings.get('report'),
                                        onPressed: () async {
                                          final hidden = await chat.report(
                                            message.id,
                                          );
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  hidden
                                                      ? strings.get(
                                                          'chat_report_hidden',
                                                        )
                                                      : strings.get(
                                                          'chat_reported',
                                                        ),
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                      ),
                                  ],
                                ),
                                Text(message.text),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    maxLines: 3,
                    minLines: 1,
                    decoration: InputDecoration(
                      hintText: strings.get('chat_hint'),
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send),
                  tooltip: strings.get('send'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
