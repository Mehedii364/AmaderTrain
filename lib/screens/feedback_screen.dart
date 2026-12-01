import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/feedback.dart';
import '../providers/app_state.dart';
import '../services/feedback_service.dart';

/// Send feedback / report a problem.
///
/// In v1 items are stored on-device (status "sent — local only"); when
/// a server exists they are posted to POST /api/v1/feedback.
class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  final _controller = TextEditingController();
  var _kind = FeedbackKind.feedback;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final service = context.watch<FeedbackService>();

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('feedback'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<FeedbackKind>(
            value: _kind,
            decoration: InputDecoration(
              labelText: strings.get('feedback_type'),
              border: const OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem(
                value: FeedbackKind.feedback,
                child: Text(strings.get('feedback_general')),
              ),
              DropdownMenuItem(
                value: FeedbackKind.problem,
                child: Text(strings.get('report_problem')),
              ),
            ],
            onChanged: (value) => setState(
              () => _kind = value ?? FeedbackKind.feedback,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            maxLines: 6,
            decoration: InputDecoration(
              labelText: strings.get('feedback_hint'),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () async {
                final text = _controller.text.trim();
                if (text.isEmpty) return;
                await service.submit(kind: _kind, text: text);
                _controller.clear();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(strings.get('feedback_sent'))),
                  );
                }
              },
              child: Text(strings.get('send')),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            strings.get('my_feedback'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (service.items.isEmpty)
            Text(strings.get('no_feedback'))
          else
            ...service.items.map(
              (item) => Card(
                child: ListTile(
                  leading: Icon(
                    item.kind == FeedbackKind.problem
                        ? Icons.bug_report
                        : Icons.feedback,
                  ),
                  title: Text(item.text),
                  subtitle: Text(item.status),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
