import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/lost_found.dart';
import '../models/points.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/lost_found_service.dart';
import '../services/points_service.dart';
import '../widgets/sign_in_gate.dart';

/// Lost & Found — posts for items lost or found on trains.
///
/// Every post is a USER CLAIM, labelled "unverified" — never presented
/// as confirmed by the railway. The form warns reporters not to put a
/// phone number or address in the post; contact happens through the
/// in-app chat instead.
class LostFoundScreen extends StatefulWidget {
  const LostFoundScreen({super.key, this.trainSlug});

  final String? trainSlug;

  @override
  State<LostFoundScreen> createState() => _LostFoundScreenState();
}

class _LostFoundScreenState extends State<LostFoundScreen> {
  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final service = context.watch<LostFoundService>();
    final posts = service.visiblePosts(trainSlug: widget.trainSlug);

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('lost_found'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showPostForm(context),
        icon: const Icon(Icons.add),
        label: Text(strings.get('post_lost_found')),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            color: Colors.amber.shade50,
            child: Text(
              strings.get('lost_found_unverified'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: posts.isEmpty
                ? Center(child: Text(strings.get('lost_found_empty')))
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: posts.length,
                    itemBuilder: (context, index) {
                      final post = posts[index];
                      final mine = service.isMine(post);
                      return Card(
                        child: ListTile(
                          leading: Icon(
                            post.status == LostFoundStatus.found
                                ? Icons.search
                                : Icons.help_outline,
                          ),
                          title: Text(post.itemName),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${strings.get('train')} ${post.trainNumber}'
                                '${post.stationNameFor(context.read<AppState>().language) != null ? ' · ${post.stationNameFor(context.read<AppState>().language)}' : ''}',
                              ),
                              if (post.description != null &&
                                  post.description!.isNotEmpty)
                                Text(post.description!),
                              Text(
                                '${strings.get('lost_found_unverified_short')} · '
                                '${DateFormat.yMd(context.read<AppState>().language == 'bn' ? 'bn' : 'en_US').format(post.lostDate)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                          trailing: mine
                              ? PopupMenuButton<String>(
                                  onSelected: (value) async {
                                    if (value == 'returned') {
                                      await service
                                          .markReturned(post.id);
                                    } else if (value == 'delete') {
                                      await service.removePost(post.id);
                                    }
                                  },
                                  itemBuilder: (context) => [
                                    PopupMenuItem(
                                      value: 'returned',
                                      child: Text(
                                        strings.get('mark_returned'),
                                      ),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text(strings.get('delete')),
                                    ),
                                  ],
                                )
                              : Chip(
                                  label: Text(
                                    post.status == LostFoundStatus.found
                                        ? strings.get('found_item')
                                        : strings.get('lost_item'),
                                  ),
                                ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _showPostForm(BuildContext context) async {
    final appState = context.read<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final service = context.read<LostFoundService>();
    final itemController = TextEditingController();
    final descriptionController = TextEditingController();
    var status = LostFoundStatus.lost;
    var trainSlug = widget.trainSlug;
    String? trainNumber;
    DateTime lostDate = DateTime.now();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(strings.get('post_lost_found')),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      strings.get('lost_found_no_phone'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<LostFoundStatus>(
                      value: status,
                      decoration: InputDecoration(
                        labelText: strings.get('status'),
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: LostFoundStatus.lost,
                          child: Text(strings.get('lost_item')),
                        ),
                        DropdownMenuItem(
                          value: LostFoundStatus.found,
                          child: Text(strings.get('found_item')),
                        ),
                      ],
                      onChanged: (value) => setDialogState(
                        () => status = value ?? LostFoundStatus.lost,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FutureBuilder(
                      future: context
                          .read<ApiService>()
                          .searchTrains(page: 1, perPage: 100),
                      builder: (context, snapshot) {
                        final trains = snapshot.data?.items ?? [];
                        return DropdownButtonFormField<String>(
                          value: trainSlug,
                          decoration: InputDecoration(
                            labelText: strings.get('train'),
                            border: const OutlineInputBorder(),
                          ),
                          items: trains
                              .map(
                                (t) => DropdownMenuItem<String>(
                                  value: t.slug,
                                  child: Text(
                                    '${t.nameFor(lang)} (${t.trainNumber})',
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) => setDialogState(() {
                            trainSlug = value;
                            trainNumber = trains
                                .firstWhere((t) => t.slug == value)
                                .trainNumber;
                          }),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: itemController,
                      decoration: InputDecoration(
                        labelText: strings.get('item_name'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: descriptionController,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: strings.get('description'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(strings.get('lost_date')),
                      subtitle: Text(
                        DateFormat.yMd(context.read<AppState>().language == 'bn' ? 'bn' : 'en_US')
                            .format(lostDate),
                      ),
                      trailing: const Icon(Icons.calendar_today),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: lostDate,
                          firstDate:
                              DateTime.now().subtract(const Duration(days: 30)),
                          lastDate: DateTime.now(),
                        );
                        if (picked != null) {
                          setDialogState(() => lostDate = picked);
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(strings.get('cancel')),
                ),
                FilledButton(
                  onPressed: () async {
                    final item = itemController.text.trim();
                    if (item.isEmpty || trainSlug == null) return;
                    // Posting needs sign-in (guests can only browse).
                    final allowed = await SignInGate.ensure(context);
                    if (!allowed || !context.mounted) return;
                    await service.addPost(
                      trainSlug: trainSlug!,
                      trainNumber: trainNumber ?? trainSlug!,
                      itemName: item,
                      description: descriptionController.text.trim(),
                      lostDate: lostDate,
                      status: status,
                    );
                    await context.read<PointsService>().award(
                          PointType.lostFoundPost,
                          refId:
                              'lostfound:${trainSlug!}:${item.hashCode}:${lostDate.year}-${lostDate.month}-${lostDate.day}',
                        );
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                  },
                  child: Text(strings.get('post')),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
