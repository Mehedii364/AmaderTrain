import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/experience.dart';
import '../models/feedback.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/feedback_service.dart';
import '../theme/app_theme.dart';
import '../widgets/live_widgets.dart';
import '../widgets/premium.dart';
import '../widgets/social_share.dart';

/// Store feedback (v2.13.3): star rating + message posted to the
/// server (visible in the admin panel), "rate on store" buttons
/// when store links are configured, and one-tap social sharing.
///
/// Also the data-correction path (v2.18.0): station/train pages
/// open this screen with [initialText] prefilled ("Station: X —
/// correction: ") and [initialKind] problem. Corrections are
/// applied only after verification — the screen says so.
class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key, this.initialText, this.initialKind});

  /// Prefilled message (correction context), or null.
  final String? initialText;

  /// Initial feedback kind, or null for general feedback.
  final FeedbackKind? initialKind;

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  final _controller = TextEditingController();
  var _kind = FeedbackKind.feedback;
  var _rating = 5;
  var _busy = false;
  SocialLinks _links = const SocialLinks();

  @override
  void initState() {
    super.initState();
    if (widget.initialKind != null) _kind = widget.initialKind!;
    final initial = widget.initialText;
    if (initial != null && initial.isNotEmpty) {
      _controller.text = initial;
      _controller.selection = TextSelection.fromPosition(
        TextPosition(offset: initial.length),
      );
    }
    _loadLinks();
  }

  Future<void> _loadLinks() async {
    try {
      final links = await context.read<ApiService>().getSocialLinks();
      if (mounted) setState(() => _links = links);
    } catch (_) {
      // Store/social buttons simply stay hidden offline.
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final strings = context.read<AppState>().strings;
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    setState(() => _busy = true);
    final item = await context.read<FeedbackService>().submit(
          kind: _kind,
          text: text,
          rating: _kind == FeedbackKind.feedback ? _rating : 0,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    _controller.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          item.status == 'sent'
              ? strings.get('feedback_sent')
              : strings.get('feedback_queued'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final service = context.watch<FeedbackService>();

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('feedback'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PhotoHeader(
            imageAsset: BrPhotos.heroSubarna,
            title: strings.get('feedback'),
            subtitle: strings.get('feedback_subtitle'),
            caption: strings.get('photo_symbolic_caption'),
          ),
          const SizedBox(height: 16),
          if (widget.initialText != null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.fact_check_outlined, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(strings.get('correction_verify_note')),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (_kind == FeedbackKind.feedback) ...[
            Row(
              children: [
                Text(
                  strings.get('feedback_rating'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(width: 12),
                StarRating(
                  rating: _rating,
                  size: 36,
                  onChanged: (v) => setState(() => _rating = v),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          DropdownButtonFormField<FeedbackKind>(
            value: _kind,
            decoration: InputDecoration(
              labelText: strings.get('feedback_type'),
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
            maxLength: 2000,
            decoration: InputDecoration(
              labelText: strings.get('feedback_hint'),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          PremiumButton(
            label: strings.get('send'),
            icon: Icons.send_outlined,
            gold: true,
            expand: true,
            loading: _busy,
            onPressed: _busy ? null : _submit,
          ),
          if (_links.hasStores) ...[
            const SizedBox(height: 24),
            SectionHeader(title: strings.get('rate_on_store')),
            const SizedBox(height: 8),
            if (_links.apkpureUrl.isNotEmpty)
              PremiumButton(
                label: '${strings.get('rate_on_store')} · APKPure',
                icon: Icons.storefront_outlined,
                expand: true,
                onPressed: () => SocialShare.openLink(_links.apkpureUrl),
              ),
            if (_links.uptodownUrl.isNotEmpty) ...[
              const SizedBox(height: 8),
              PremiumButton(
                label: '${strings.get('rate_on_store')} · Uptodown',
                icon: Icons.storefront_outlined,
                expand: true,
                onPressed: () => SocialShare.openLink(_links.uptodownUrl),
              ),
            ],
          ],
          const SizedBox(height: 24),
          SectionHeader(title: strings.get('share_app')),
          const SizedBox(height: 8),
          SocialShareRow(
            text: strings.get('share_app_text'),
            strings: strings,
          ),
          if (_links.hasSocial) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (_links.facebookUrl.isNotEmpty)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          SocialShare.openLink(_links.facebookUrl),
                      icon: const Icon(Icons.thumb_up_alt_outlined),
                      label: const Text('Facebook'),
                    ),
                  ),
                if (_links.facebookUrl.isNotEmpty &&
                    _links.whatsappUrl.isNotEmpty)
                  const SizedBox(width: 8),
                if (_links.whatsappUrl.isNotEmpty)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          SocialShare.openLink(_links.whatsappUrl),
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const Text('WhatsApp'),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          SectionHeader(title: strings.get('my_feedback')),
          const SizedBox(height: 8),
          if (service.items.isEmpty)
            Text(strings.get('no_feedback'))
          else
            ...service.items.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PremiumCard(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        item.kind == FeedbackKind.problem
                            ? Icons.bug_report_outlined
                            : Icons.feedback_outlined,
                        color: AppColors.gold600,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (item.rating > 0) ...[
                              StarRating(rating: item.rating, size: 16),
                              const SizedBox(height: 4),
                            ],
                            Text(item.text),
                            const SizedBox(height: 4),
                            Text(
                              item.status == 'sent'
                                  ? strings.get('feedback_sent')
                                  : strings.get('feedback_queued'),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
