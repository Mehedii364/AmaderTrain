import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';

/// Kids corner — "বাচ্চাদের কর্নার".
///
/// Short original Bangla train stories (wholesome, written for
/// this app) and two offline games: count the coaches, and find
/// the green train. Premium illustrated style with drawn trains
/// (CustomPainter) — no external assets needed.
class KidsCornerScreen extends StatelessWidget {
  const KidsCornerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(strings.get('kids_title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            strings.get('kids_intro'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Text(
            strings.get('kids_stories'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final story in _stories)
            Card(
              child: ExpansionTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: Text(story.title),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(story.body),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 20),
          Text(
            strings.get('kids_games'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const _CountCoachesGame(),
          const SizedBox(height: 12),
          const _FindGreenTrainGame(),
        ],
      ),
    );
  }
}

class _Story {
  const _Story({required this.title, required this.body});
  final String title;
  final String body;
}

/// Original short stories written for Amader Train.
const List<_Story> _stories = [
  _Story(
    title: 'ছোট্ট সবুজ ট্রেন',
    body:
        'এক ছিল ছোট্ট সবুজ ট্রেন। প্রতিদিন ভোরে সে ঘুম থেকে উঠে বলত, "চু-চু! আজ আমি অনেক দূর যাব!" সে পাহাড় পেরিয়ে, নদী পেরিয়ে, চা-বাগানের পাশ দিয়ে ছুটে যেত। পথে পাখিরা তাকে গান শোনাত, আর গাছেরা হাত নেড়ে বলত, "ভালো থেকো, সবুজ ট্রেন!" সন্ধ্যায় স্টেশনে ফিরে সে হাসিমুখে ঘুমিয়ে পড়ত। কারণ সে জানত, কাল আবার নতুন যাত্রা শুরু হবে।',
  ),
  _Story(
    title: 'ট্রেনের জানালা',
    body:
        'মিমি প্রথমবার ট্রেনে উঠল। জানালার পাশে বসে সে দেখল—সবুজ মাঠ ছুটে যাচ্ছে, নদীর পানি ঝিলমিল করছে, দূরে পাহাড় দাঁড়িয়ে আছে। মা বললেন, "দেখো মিমি, আমাদের দেশটা কত সুন্দর!" মিমি হেসে বলল, "ট্রেনের জানালা দিয়ে পুরো দেশ দেখা যায়!" সেদিন থেকে ট্রেনের জানালা তার সবচেয়ে প্রিয় জায়গা।',
  ),
  _Story(
    title: 'বগি বন্ধুরা',
    body:
        'একটা ট্রেনে ছিল পাঁচটা বগি—ক, খ, গ, ঘ আর ঙ। ক বগি ছিল সবার আগে, সে পথ দেখাত। মাঝখানের গ বগি গান গাইত। আর সবার পেছনের ঙ বগি সবাইকে আগলে রাখত। একদিন বৃষ্টিতে ট্রেন ধীরে চলল, কিন্তু বগি বন্ধুরা একসঙ্গে থাকল বলে কেউ ভয় পেল না। তারা শিখল—একসঙ্গে থাকলেই পথ সহজ হয়।',
  ),
  _Story(
    title: 'স্টেশনের ঘণ্টা',
    body:
        'ছোট্ট স্টেশনে একটা পুরনো ঘণ্টা ছিল। ট্রেন আসার আগে ঘণ্টা বাজত—টং টং টং! ছোট্ট রাফি প্রতিদিন ঘণ্টার শব্দ শুনে দৌড়ে আসত ট্রেন দেখতে। একদিন স্টেশন মাস্টার তাকে বললেন, "বড় হয়ে তুমিও ট্রেন চালাতে পারো।" রাফির চোখ জ্বলজ্বল করে উঠল। সেদিন থেকে সে মন দিয়ে পড়াশোনা শুরু করল।',
  ),
];

/// Game 1: count the coaches.
class _CountCoachesGame extends StatefulWidget {
  const _CountCoachesGame();

  @override
  State<_CountCoachesGame> createState() => _CountCoachesGameState();
}

class _CountCoachesGameState extends State<_CountCoachesGame> {
  final math.Random _random = math.Random();
  late int _coaches;
  int? _picked;
  int _score = 0;

  @override
  void initState() {
    super.initState();
    _newRound();
  }

  void _newRound() {
    _coaches = 3 + _random.nextInt(6); // 3..8 coaches
    _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final theme = Theme.of(context);
    final correct = _picked == _coaches;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.get('kids_count_game'),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(strings.get('kids_count_prompt')),
            const SizedBox(height: 12),
            SizedBox(
              height: 90,
              child: CustomPaint(
                painter: _KidsTrainPainter(coaches: _coaches),
                size: Size.infinite,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (var n = 3; n <= 8; n++)
                  ChoiceChip(
                    label: Text(appState.formatNumber(n)),
                    selected: _picked == n,
                    onSelected: (_) {
                      setState(() {
                        _picked = n;
                        if (n == _coaches) _score++;
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_picked != null)
              Text(
                correct
                    ? strings.get('kids_correct')
                    : strings.get('kids_try_again', {
                        'answer': appState.formatNumber(_coaches),
                      }),
                style: TextStyle(
                  color: correct ? Colors.green : Colors.red,
                  fontWeight: FontWeight.bold,
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings.get('kids_score', {
                      'score': appState.formatNumber(_score),
                    }),
                  ),
                ),
                FilledButton(
                  onPressed: () => setState(_newRound),
                  child: Text(strings.get('kids_next')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Game 2: find the green train among coloured trains.
class _FindGreenTrainGame extends StatefulWidget {
  const _FindGreenTrainGame();

  @override
  State<_FindGreenTrainGame> createState() => _FindGreenTrainGameState();
}

class _FindGreenTrainGameState extends State<_FindGreenTrainGame> {
  final math.Random _random = math.Random();
  late List<Color> _colors;
  late int _greenIndex;
  int? _picked;
  int _score = 0;

  static const List<Color> _palette = [
    Color(0xFFB23A48),
    Color(0xFF2D6A9F),
    Color(0xFFF4A259),
    Color(0xFF7D5BA6),
    Color(0xFFBC6C25),
  ];

  @override
  void initState() {
    super.initState();
    _newRound();
  }

  void _newRound() {
    _greenIndex = _random.nextInt(6);
    _colors = List.generate(6, (i) {
      if (i == _greenIndex) return const Color(0xFF1B4332);
      return _palette[_random.nextInt(_palette.length)];
    });
    _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final theme = Theme.of(context);
    final correct = _picked == _greenIndex;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.get('kids_green_game'),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(strings.get('kids_green_prompt')),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 1.4,
              ),
              itemCount: 6,
              itemBuilder: (context, index) {
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _picked = index;
                      if (index == _greenIndex) _score++;
                    });
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _picked == index
                            ? (correct ? Colors.green : Colors.red)
                            : theme.colorScheme.outlineVariant,
                        width: _picked == index ? 3 : 1,
                      ),
                    ),
                    child: CustomPaint(
                      painter: _KidsSingleTrainPainter(
                        color: _colors[index],
                      ),
                      size: Size.infinite,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            if (_picked != null)
              Text(
                correct
                    ? strings.get('kids_correct')
                    : strings.get('kids_green_wrong'),
                style: TextStyle(
                  color: correct ? Colors.green : Colors.red,
                  fontWeight: FontWeight.bold,
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings.get('kids_score', {
                      'score': appState.formatNumber(_score),
                    }),
                  ),
                ),
                FilledButton(
                  onPressed: () => setState(_newRound),
                  child: Text(strings.get('kids_next')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Draws a friendly side-profile train with [coaches] coaches.
class _KidsTrainPainter extends CustomPainter {
  _KidsTrainPainter({required this.coaches});

  final int coaches;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    final ground = size.height * 0.85;
    // Track
    paint.color = const Color(0xFF6B4F2E);
    canvas.drawRect(
      Rect.fromLTWH(0, ground, size.width, 3),
      paint,
    );
    final totalUnits = coaches + 1; // + loco
    final unitW = size.width / totalUnits;
    for (var i = 0; i < totalUnits; i++) {
      final isLoco = i == totalUnits - 1;
      final x = i * unitW + 2;
      final w = unitW - 4;
      final top = size.height * (isLoco ? 0.18 : 0.30);
      paint.color = isLoco
          ? const Color(0xFF1B4332)
          : const Color(0xFF2D6A4F);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, top, w, ground - top - 8),
          const Radius.circular(6),
        ),
        paint,
      );
      // Gold stripe
      paint.color = const Color(0xFFC9A227);
      canvas.drawRect(
        Rect.fromLTWH(x, ground - 20, w, 5),
        paint,
      );
      // Windows
      paint.color = const Color(0xFFD6F0E4);
      final windows = isLoco ? 2 : 3;
      for (var k = 0; k < windows; k++) {
        final wx = x + w * (0.15 + k * 0.3);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(wx, top + 8, w * 0.18, 12),
            const Radius.circular(3),
          ),
          paint,
        );
      }
      // Wheels
      paint.color = const Color(0xFF121C17);
      canvas.drawCircle(Offset(x + w * 0.25, ground - 4), 5, paint);
      canvas.drawCircle(Offset(x + w * 0.75, ground - 4), 5, paint);
    }
  }

  @override
  bool shouldRepaint(_KidsTrainPainter oldDelegate) =>
      oldDelegate.coaches != coaches;
}

class _KidsSingleTrainPainter extends CustomPainter {
  _KidsSingleTrainPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final ground = size.height * 0.82;
    final top = size.height * 0.25;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * 0.08, top, size.width * 0.84,
            ground - top - 6),
        const Radius.circular(8),
      ),
      paint,
    );
    paint.color = const Color(0xFFD6F0E4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
            size.width * 0.62, top + 6, size.width * 0.22, size.height * 0.22),
        const Radius.circular(3),
      ),
      paint,
    );
    paint.color = const Color(0xFFC9A227);
    canvas.drawRect(
      Rect.fromLTWH(size.width * 0.08, ground - 16, size.width * 0.84, 4),
      paint,
    );
    paint.color = const Color(0xFF121C17);
    canvas.drawCircle(Offset(size.width * 0.3, ground - 3), 5, paint);
    canvas.drawCircle(Offset(size.width * 0.7, ground - 3), 5, paint);
    paint.color = const Color(0xFF6B4F2E);
    canvas.drawRect(Rect.fromLTWH(0, ground, size.width, 3), paint);
  }

  @override
  bool shouldRepaint(_KidsSingleTrainPainter oldDelegate) =>
      oldDelegate.color != color;
}
