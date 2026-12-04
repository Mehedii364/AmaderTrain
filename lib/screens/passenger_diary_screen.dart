import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/experience.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/premium.dart';

/// Passenger Diary (v2.15.0) — public passenger stories.
/// Anyone may post (no login) with a math captcha; posts are
/// passenger opinions, labelled as such. A poster's Facebook
/// link is public only when they choose. Report button on every
/// post; admin can edit/hide/delete from the web admin panel.
class PassengerDiaryScreen extends StatefulWidget {
  const PassengerDiaryScreen({super.key});

  @override
  State<PassengerDiaryScreen> createState() => _PassengerDiaryScreenState();
}

class _PassengerDiaryScreenState extends State<PassengerDiaryScreen> {
  List<DiaryPost>? _posts;
  String? _error;
  final Set<int> _reported = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final posts = await context.read<ApiService>().getDiaryPosts();
      if (mounted) {
        setState(() {
          _posts = posts;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _report(DiaryPost post) async {
    try {
      await context.read<ApiService>().reportDiaryPost(post.id);
      if (mounted) setState(() => _reported.add(post.id));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().strings;
    return Scaffold(
      appBar: AppBar(title: Text(t.get('passenger_diary_title'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final posted = await Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (_) => const _DiaryPostForm()),
          );
          if (posted == true) _load();
        },
        icon: const Icon(Icons.edit_rounded),
        label: Text(t.get('diary_write')),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _posts == null
            ? (_error != null
                ? ListView(children: [
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(t.get('passenger_diary_load_failed'),
                          textAlign: TextAlign.center),
                    )
                  ])
                : const Center(child: CircularProgressIndicator()))
            : _posts!.isEmpty
                ? ListView(children: [
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(t.get('passenger_diary_empty'),
                          textAlign: TextAlign.center),
                    )
                  ])
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    itemCount: _posts!.length,
                    itemBuilder: (context, i) =>
                        _DiaryCard(post: _posts![i], reported: _reported.contains(_posts![i].id), onReport: () => _report(_posts![i])),
                  ),
      ),
    );
  }
}

class _DiaryCard extends StatelessWidget {
  const _DiaryCard(
      {required this.post, required this.reported, required this.onReport});

  final DiaryPost post;
  final bool reported;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().strings;
    final theme = Theme.of(context);
    return PremiumCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: AppColors.green700,
                child: Text(
                  post.name.isNotEmpty ? post.name.characters.first : '?',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      post.nickname.isNotEmpty
                          ? '${post.name} (${post.nickname})'
                          : post.name,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (post.identity.isNotEmpty)
                      Text(post.identity, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              if (post.facebookUrl.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.facebook, color: Color(0xFF1877F2)),
                  tooltip: 'Facebook',
                  onPressed: () => launchUrl(Uri.parse(post.facebookUrl),
                      mode: LaunchMode.externalApplication),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(post.story, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.gold500.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  post.label.isNotEmpty ? post.label : t.get('diary_label'),
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.gold700),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: reported ? null : onReport,
                icon: const Icon(Icons.flag_outlined, size: 16),
                label: Text(reported
                    ? t.get('diary_reported')
                    : t.get('diary_report')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DiaryPostForm extends StatefulWidget {
  const _DiaryPostForm();

  @override
  State<_DiaryPostForm> createState() => _DiaryPostFormState();
}

class _DiaryPostFormState extends State<_DiaryPostForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _nick = TextEditingController();
  final _identity = TextEditingController();
  final _fb = TextEditingController();
  final _story = TextEditingController();
  final _captchaAnswer = TextEditingController();
  bool _fbPublic = false;
  bool _sending = false;
  DiaryCaptcha? _captcha;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCaptcha();
  }

  @override
  void dispose() {
    for (final c in [_name, _nick, _identity, _fb, _story, _captchaAnswer]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCaptcha() async {
    try {
      final c = await context.read<ApiService>().getDiaryCaptcha();
      if (mounted) setState(() => _captcha = c);
    } catch (_) {}
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate() || _captcha == null) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await context.read<ApiService>().postDiary(
            name: _name.text.trim(),
            nickname: _nick.text.trim(),
            identity: _identity.text.trim(),
            facebookUrl: _fb.text.trim(),
            fbPublic: _fbPublic,
            story: _story.text.trim(),
            captchaAnswer: int.tryParse(_captchaAnswer.text.trim()) ?? -1,
            captcha: _captcha!,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = e.toString();
        });
        _loadCaptcha();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().strings;
    return Scaffold(
      appBar: AppBar(title: Text(t.get('diary_write'))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              maxLength: 60,
              decoration: InputDecoration(labelText: '${t.get('diary_name')} *'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? t.get('diary_name') : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nick,
              maxLength: 40,
              decoration: InputDecoration(labelText: t.get('diary_nickname')),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _identity,
              maxLength: 80,
              decoration: InputDecoration(labelText: t.get('diary_identity')),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _fb,
              maxLength: 200,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                  labelText: t.get('diary_facebook'),
                  hintText: 'https://facebook.com/yourname'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.get('diary_fb_public')),
              subtitle: Text(t.get('diary_fb_private_note')),
              value: _fbPublic,
              onChanged: (v) => setState(() => _fbPublic = v),
            ),
            TextFormField(
              controller: _story,
              maxLength: 3000,
              minLines: 5,
              maxLines: 10,
              decoration: InputDecoration(
                  labelText: '${t.get('diary_story')} *',
                  alignLabelWithHint: true),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? t.get('diary_story') : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _captchaAnswer,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                  labelText:
                      '${t.get('diary_captcha')} ${_captcha?.question ?? '…'}'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? t.get('diary_captcha') : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 20),
            PremiumButton(
              label: t.get('diary_publish'),
              icon: Icons.send_rounded,
              loading: _sending,
              onPressed: _sending ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}
