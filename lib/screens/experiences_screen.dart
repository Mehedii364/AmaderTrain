import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../models/experience.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/empty_state.dart';
import '../widgets/experience_share_card.dart';
import '../widgets/live_widgets.dart';
import '../widgets/premium.dart';
import '../widgets/social_share.dart';

/// Journey experiences (v2.13.3): passengers share journey
/// stories with a rating and photo. Everything is moderated —
/// a new experience appears publicly only after admin approval.
/// Experiences are passenger opinions, labelled as such.
class ExperiencesScreen extends StatefulWidget {
  const ExperiencesScreen({super.key});

  @override
  State<ExperiencesScreen> createState() => _ExperiencesScreenState();
}

class _ExperiencesScreenState extends State<ExperiencesScreen> {
  List<JourneyExperience>? _items;
  List<JourneyExperience> _mine = const [];
  String? _error;
  var _tab = 0; // 0 = all, 1 = mine

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final api = context.read<ApiService>();
      final items = await api.getExperiences();
      var mine = const <JourneyExperience>[];
      if (context.read<AuthService>().isLoggedIn) {
        mine = await api.getMyExperiences();
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        _mine = mine;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = context.read<AppState>().strings.get('load_failed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final loggedIn = context.watch<AuthService>().isLoggedIn;
    final shown = _tab == 0 ? _items : _mine;
    return Scaffold(
      appBar: AppBar(title: Text(strings.get('experiences'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          if (!loggedIn) {
            Navigator.pushNamed(context, '/login');
            return;
          }
          final added = await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (_) => const ExperienceNewScreen(),
            ),
          );
          if (added == true) _load();
        },
        icon: const Icon(Icons.edit_note_outlined),
        label: Text(strings.get('experience_write')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SegmentedButton<int>(
              segments: [
                ButtonSegment(
                  value: 0,
                  label: Text(strings.get('experiences_all')),
                  icon: const Icon(Icons.public_outlined),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text(strings.get('experiences_mine')),
                  icon: const Icon(Icons.person_outline),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
          Expanded(child: _body(strings, shown)),
        ],
      ),
    );
  }

  Widget _body(dynamic strings, List<JourneyExperience>? shown) {
    if (_error != null) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: strings.get('experiences'),
        message: _error!,
        action: PremiumButton(
          label: strings.get('retry'),
          icon: Icons.refresh,
          onPressed: _load,
        ),
      );
    }
    if (shown == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: SkeletonTrainList(),
      );
    }
    if (shown.isEmpty) {
      return EmptyState(
        icon: Icons.menu_book_outlined,
        title: strings.get('experiences'),
        message: strings.get('experiences_empty'),
        imageAsset: 'assets/images/premium/onboarding_journey.jpg',
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: shown.length,
        itemBuilder: (context, i) => AnimatedEntrance(
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _ExperienceCard(experience: shown[i], strings: strings),
          ),
        ),
      ),
    );
  }
}

class _ExperienceCard extends StatelessWidget {
  const _ExperienceCard({required this.experience, required this.strings});

  final JourneyExperience experience;
  final dynamic strings;

  @override
  Widget build(BuildContext context) {
    final e = experience;
    final theme = Theme.of(context);
    return PremiumCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (e.photoUrl != null)
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
              child: Image.network(
                e.photoUrl!,
                height: 180,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.title,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    StarRating(rating: e.rating, size: 18),
                  ],
                ),
                const SizedBox(height: 6),
                Text(e.body, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _chip(context, Icons.person_outline, e.userName),
                    if (e.trainNumber.isNotEmpty)
                      _chip(context, Icons.train_outlined,
                          '${strings.get('train')} ${e.trainNumber}'),
                    if (e.stationName.isNotEmpty)
                      _chip(context, Icons.location_on_outlined,
                          e.stationName),
                    _chip(context, Icons.verified_user_outlined,
                        strings.get('experience_passenger_opinion')),
                    if (!e.isApproved)
                      _chip(
                        context,
                        Icons.hourglass_top_outlined,
                        e.status == 'rejected'
                            ? strings.get('experience_rejected')
                            : strings.get('experience_pending'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _shareCard(context),
                        icon: const Icon(Icons.image_outlined),
                        label: Text(strings.get('experience_share_card')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: strings.get('share'),
                      onPressed: () => SocialShare.shareViaSheet(
                        '${e.title}\n${e.body}',
                      ),
                      icon: const Icon(Icons.share_outlined),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.gold600),
          const SizedBox(width: 5),
          Text(label, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }

  Future<void> _shareCard(BuildContext context) async {
    final cardKey = GlobalKey();
    final strings = this.strings;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        contentPadding: const EdgeInsets.all(12),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(
                key: cardKey,
                child: ExperienceShareCard(experience: experience),
              ),
              const SizedBox(height: 12),
              PremiumButton(
                label: strings.get('share'),
                icon: Icons.share_outlined,
                gold: true,
                expand: true,
                onPressed: () async {
                  final ok = await shareExperienceCard(cardKey, experience);
                  if (!ok) {
                    await SocialShare.shareViaSheet(
                      '${experience.title}\n${experience.body}',
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// New-experience form (login required; server moderates).
class ExperienceNewScreen extends StatefulWidget {
  const ExperienceNewScreen({super.key});

  @override
  State<ExperienceNewScreen> createState() => _ExperienceNewScreenState();
}

class _ExperienceNewScreenState extends State<ExperienceNewScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _trainNumber = TextEditingController();
  var _rating = 5;
  String? _photoPath;
  var _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _trainNumber.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked != null) setState(() => _photoPath = picked.path);
  }

  Future<void> _submit() async {
    final strings = context.read<AppState>().strings;
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.get('experience_fill_all'))),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await context.read<ApiService>().submitExperience(
            title: _title.text.trim(),
            body: _body.text.trim(),
            rating: _rating,
            trainNumber: _trainNumber.text.trim(),
            photoPath: _photoPath,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.get('experience_submitted'))),
      );
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.get('load_failed'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return Scaffold(
      appBar: AppBar(title: Text(strings.get('experience_write'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PhotoHeader(
            imageAsset: BrPhotos.stationRural,
            title: strings.get('experience_write'),
            subtitle: strings.get('experience_subtitle'),
            caption: strings.get('photo_symbolic_caption'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: strings.get('experience_title'),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _body,
            maxLines: 6,
            maxLength: 2000,
            decoration: InputDecoration(
              labelText: strings.get('experience_body'),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _trainNumber,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: strings.get('experience_train_optional'),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text(
                strings.get('experience_rating'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(width: 12),
              StarRating(
                rating: _rating,
                size: 34,
                onChanged: (v) => setState(() => _rating = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickPhoto,
            icon: const Icon(Icons.photo_outlined),
            label: Text(
              _photoPath == null
                  ? strings.get('experience_add_photo')
                  : strings.get('experience_photo_added'),
            ),
          ),
          const SizedBox(height: 20),
          PremiumButton(
            label: strings.get('experience_submit'),
            icon: Icons.send_outlined,
            gold: true,
            expand: true,
            loading: _busy,
            onPressed: _busy ? null : _submit,
          ),
          const SizedBox(height: 12),
          Text(
            strings.get('experience_moderation_note'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
