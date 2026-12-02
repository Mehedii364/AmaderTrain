import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/rail_safety.dart';
import '../providers/app_state.dart';

/// Rail safety lessons — 17 short lessons, stepped through one at a time.
///
/// Each lesson shows a two-panel illustration (green = do, red =
/// don't), a title, one "do" line and one "don't" line, plus a
/// Bangla voice clip of the lesson. The lessons are general safety
/// guidance written for this app — NOT an official Bangladesh
/// Railway publication, and the screen says so at the bottom.
class RailSafetyScreen extends StatefulWidget {
  const RailSafetyScreen({super.key});

  @override
  State<RailSafetyScreen> createState() => _RailSafetyScreenState();
}

class _RailSafetyScreenState extends State<RailSafetyScreen> {
  final PageController _controller = PageController();
  final AudioPlayer _player = AudioPlayer();
  int _index = 0;
  int? _playingLesson;

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingLesson = null);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _toggleAudio(RailSafetyLesson lesson) async {
    if (_playingLesson == lesson.id) {
      await _player.stop();
      if (mounted) setState(() => _playingLesson = null);
      return;
    }
    await _player.stop();
    await _player.play(AssetSource(lesson.audioAsset));
    if (mounted) setState(() => _playingLesson = lesson.id);
  }

  void _goTo(int index) {
    if (index < 0 || index >= railSafetyLessons.length) return;
    _controller.animateToPage(
      index,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
    );
  }

  IconData _iconFor(String name) {
    switch (name) {
      case 'directions_walk':
        return Icons.directions_walk;
      case 'warning_amber':
        return Icons.warning_amber;
      case 'directions_run':
        return Icons.directions_run;
      case 'exit_to_app':
        return Icons.exit_to_app;
      case 'open_in_new':
        return Icons.open_in_new;
      case 'priority_high':
        return Icons.priority_high;
      case 'location_on':
        return Icons.location_on;
      case 'luggage':
        return Icons.luggage;
      case 'child_care':
        return Icons.child_care;
      case 'schedule':
        return Icons.schedule;
      case 'phone':
        return Icons.phone;
      case 'roofing':
        return Icons.roofing;
      case 'swap_horiz':
        return Icons.swap_horiz;
      case 'block':
        return Icons.block;
      case 'headphones':
        return Icons.headphones;
      case 'fastfood':
        return Icons.fastfood;
      case 'photo_camera':
        return Icons.photo_camera;
      default:
        return Icons.health_and_safety;
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final total = railSafetyLessons.length;
    final isLast = _index == total - 1;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('rail_safety'))),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.get('rail_safety_subtitle'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(
                        value: (_index + 1) / total,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      strings.get('rail_safety_lesson_of', {
                        'n': '${_index + 1}',
                        'total': '$total',
                      }),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _controller,
              itemCount: total,
              onPageChanged: (i) {
                _player.stop();
                setState(() {
                  _index = i;
                  _playingLesson = null;
                });
              },
              itemBuilder: (context, i) {
                final lesson = railSafetyLessons[i];
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        lesson.imageAsset,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            Container(
                          height: 180,
                          color: Theme.of(context)
                              .colorScheme
                              .primaryContainer,
                          child: Icon(
                            _iconFor(lesson.iconName),
                            size: 64,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      strings.get(lesson.titleKey),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: FilledButton.tonalIcon(
                        onPressed: () => _toggleAudio(lesson),
                        icon: Icon(
                          _playingLesson == lesson.id
                              ? Icons.stop
                              : Icons.volume_up,
                        ),
                        label: Text(
                          strings.get(
                            _playingLesson == lesson.id
                                ? 'rail_safety_stop'
                                : 'rail_safety_listen',
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    _ruleCard(
                      context,
                      icon: Icons.check_circle,
                      color: Colors.green.shade700,
                      label: strings.get('rail_safety_do'),
                      text: strings.get(lesson.doKey),
                    ),
                    const SizedBox(height: 12),
                    _ruleCard(
                      context,
                      icon: Icons.cancel,
                      color: Colors.red.shade700,
                      label: strings.get('rail_safety_dont'),
                      text: strings.get(lesson.dontKey),
                    ),
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _index == 0 ? null : () => _goTo(_index - 1),
                    child: Text(strings.get('rail_safety_prev')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: isLast
                        ? () => Navigator.pop(context)
                        : () => _goTo(_index + 1),
                    child: Text(
                      isLast
                          ? strings.get('rail_safety_done')
                          : strings.get('rail_safety_next'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(
              strings.get('rail_safety_note'),
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ruleCard(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String label,
    required String text,
  }) {
    return Card(
      shape: RoundedRectangleBorder(
        side: BorderSide(color: color.withOpacity(0.4)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: color,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(text, style: Theme.of(context).textTheme.bodyLarge),
          ],
        ),
      ),
    );
  }
}
