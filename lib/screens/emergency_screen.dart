import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers/app_state.dart';

/// Emergency numbers — "জরুরি নম্বর".
///
/// One-tap call buttons for public helplines: জাতীয় জরুরি সেবা
/// ৯৯৯ (999) and the Bangladesh Railway call centre ১৩১ (131).
/// Uses tel: intents with a clipboard fallback so the buttons are
/// never dead.
class EmergencyScreen extends StatelessWidget {
  const EmergencyScreen({super.key});

  Future<void> _call(BuildContext context, String number) async {
    final strings = context.read<AppState>().strings;
    final uri = Uri(scheme: 'tel', path: number);
    try {
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) throw Exception('dialer unavailable');
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: number));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              strings.get('emergency_copied', {'number': number}),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('emergency_title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            strings.get('emergency_intro'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          _EmergencyCard(
            icon: Icons.emergency_outlined,
            title: strings.get('emergency_national'),
            numberDisplay: context.read<AppState>().formatNumber(999),
            numberDial: '999',
            description: strings.get('emergency_national_desc'),
            color: theme.colorScheme.error,
            onCall: () => _call(context, '999'),
          ),
          const SizedBox(height: 12),
          _EmergencyCard(
            icon: Icons.train_outlined,
            title: strings.get('emergency_railway'),
            numberDisplay: context.read<AppState>().formatNumber(131),
            numberDial: '131',
            description: strings.get('emergency_railway_desc'),
            color: theme.colorScheme.primary,
            onCall: () => _call(context, '131'),
          ),
          const SizedBox(height: 12),
          Text(
            strings.get('emergency_source_note'),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.get('emergency_tips_title'),
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(strings.get('emergency_tips_body')),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmergencyCard extends StatelessWidget {
  const _EmergencyCard({
    required this.icon,
    required this.title,
    required this.numberDisplay,
    required this.numberDial,
    required this.description,
    required this.color,
    required this.onCall,
  });

  final IconData icon;
  final String title;
  final String numberDisplay;
  final String numberDial;
  final String description;
  final Color color;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final strings = context.read<AppState>().strings;
    final theme = Theme.of(context);
    // Tapping the number (or anywhere on the card) opens the
    // dialer, same as the call button.
    return Card(
      child: InkWell(
        onTap: onCall,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(icon, color: color, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleMedium),
                  Text(
                    numberDisplay,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: color,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(description, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: onCall,
              icon: const Icon(Icons.call),
              label: Text(strings.get('emergency_call')),
            ),
          ],
        ),
        ),
      ),
    );
  }
}
