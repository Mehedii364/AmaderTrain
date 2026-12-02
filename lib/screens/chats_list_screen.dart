import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../providers/app_state.dart';
import '../services/chat_service.dart';
import '../services/local_data_service.dart';
import '../widgets/empty_state.dart';

/// Train chats list — all active train chats in one place.
///
/// Each row: train name, last message + time, unread-count badge and
/// member count. Search filters by train name or number.
///
/// Honesty: the member count is the number of distinct senders in
/// the messages stored on this device (a lower bound — in v1 there
/// is no server yet). The note under the list says so. Unread counts
/// are tracked per channel from the last time the channel was opened.
class ChatsListScreen extends StatefulWidget {
  const ChatsListScreen({super.key});

  @override
  State<ChatsListScreen> createState() => _ChatsListScreenState();
}

class _ChatsListScreenState extends State<ChatsListScreen> {
  String _query = '';

  @override
  void initState() {
    super.initState();
    context.read<LocalDataService>().ensureLoaded();
  }

  String _channelTitle(
    String channelId,
    AppStrings strings,
    String lang,
  ) {
    if (channelId == 'general') return strings.get('chat_general');
    final train = context.read<LocalDataService>().trainBySlug(channelId);
    if (train == null) return channelId;
    return '${train.nameFor(lang)} (${train.trainNumber})';
  }

  String _timeText(DateTime sentAt, AppState appState) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final sentDay = DateTime(sentAt.year, sentAt.month, sentAt.day);
    if (sentDay == today) return appState.formatTimeOfDay(sentAt);
    return DateFormat('d MMM', appState.language == 'bn' ? 'bn' : 'en_US')
        .format(sentAt);
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final chat = context.watch<ChatService>();
    final query = _query.trim().toLowerCase();
    final summaries = chat.channelSummaries().where((summary) {
      if (query.isEmpty) return true;
      final title =
          _channelTitle(summary.channelId, strings, lang).toLowerCase();
      return title.contains(query);
    }).toList();

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('train_chats'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              decoration: InputDecoration(
                hintText: strings.get('search_chat_hint'),
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                filled: true,
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: summaries.isEmpty
                ? EmptyState(
                    icon: Icons.message,
                    title: strings.get('no_chats'),
                    message: strings.get('no_chats_detail'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    itemCount: summaries.length,
                    itemBuilder: (context, index) {
                      final summary = summaries[index];
                      final title = _channelTitle(
                        summary.channelId,
                        strings,
                        lang,
                      );
                      return Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            child: Icon(Icons.train, size: 20),
                          ),
                          title: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            summary.lastMessage.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                _timeText(
                                  summary.lastMessage.sentAt,
                                  appState,
                                ),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    strings.get('chat_members', {
                                      'n': '${summary.memberCount}',
                                    }),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                  if (summary.unread > 0) ...[
                                    const SizedBox(width: 6),
                                    CircleAvatar(
                                      radius: 10,
                                      backgroundColor: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                      child: Text(
                                        '${summary.unread}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          onTap: () async {
                            await context
                                .read<ChatService>()
                                .markRead(summary.channelId);
                            if (!context.mounted) return;
                            Navigator.pushNamed(
                              context,
                              '/chat',
                              arguments: <String, String?>{
                                'channelId': summary.channelId,
                                'title': title,
                              },
                            );
                          },
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(
              strings.get('chat_members_note'),
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
