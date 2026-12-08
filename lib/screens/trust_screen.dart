import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../providers/app_state.dart';
import '../widgets/social_share.dart';

/// Trust & data page (v2.18.0): where the data comes from, what
/// is estimated versus passenger-reported, the privacy summary,
/// how GPS sharing works, and how to delete an account.
///
/// The honesty rules, in plain language:
/// - Times: Bangladesh Railway Time Table No. 54.
/// - Fares: official BR rates, checked against live e-ticket fares.
/// - Map: OpenStreetMap (ODbL); boundaries: OCHA COD-AB.
/// - Grey = timetable estimate; green = passenger GPS (consent,
///   10-minute expiry, no history, no background tracking).
/// - NOT official, NOT affiliated with Bangladesh Railway.
class TrustScreen extends StatelessWidget {
  const TrustScreen({super.key});

  static const String privacyUrl =
      'https://amadertrain.site.je/privacy.html';
  static const String deleteAccountUrl =
      'https://amadertrain.site.je/delete-account.html';

  /// Primary data sources (v2.18.0 source links).
  static const String timetableUrl = 'https://railway.gov.bd';
  static const String eticketUrl = 'https://eticket.railway.gov.bd';
  static const String osmUrl = 'https://www.openstreetmap.org/copyright';
  static const String codAbUrl =
      'https://data.humdata.org/dataset/cod-ab-bgd';

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('trust_title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            strings.get('app_name'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text('v${AppConfig.appVersion}'),
          const SizedBox(height: 8),
          Text(strings.get('trust_intro')),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.play_circle_fill),
              title: Text(strings.get('demo_video')),
              subtitle: Text(strings.get('demo_video_watch')),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () => Navigator.pushNamed(context, '/demo-video'),
            ),
          ),
          const SizedBox(height: 16),
          _section(
            context,
            icon: Icons.schedule,
            title: strings.get('data_sources'),
            body: '${strings.get('trust_timetable_body')}\n\n'
                '${strings.get('trust_fare_body')}\n\n'
                '${strings.get('trust_map_body')}',
            actions: [
              OutlinedButton.icon(
                onPressed: () => _open(context, timetableUrl),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(strings.get('trust_link_timetable')),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _open(context, eticketUrl),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(strings.get('trust_link_eticket')),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _open(context, osmUrl),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(strings.get('trust_link_osm')),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _open(context, codAbUrl),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(strings.get('trust_link_codab')),
              ),
            ],
          ),
          _section(
            context,
            icon: Icons.help_outline,
            title: strings.get('trust_unknown_title'),
            body: strings.get('trust_unknown_body'),
          ),
          _section(
            context,
            icon: Icons.rate_review_outlined,
            title: strings.get('report_correction'),
            body: strings.get('trust_correction_body'),
            actions: [
              FilledButton.icon(
                onPressed: () => Navigator.pushNamed(
                  context,
                  '/feedback',
                  arguments: const <String, String?>{'kind': 'problem'},
                ),
                icon: const Icon(Icons.send_outlined, size: 18),
                label: Text(strings.get('report_correction')),
              ),
            ],
          ),
          _section(
            context,
            icon: Icons.compare_arrows,
            title: strings.get('trust_position_title'),
            body: strings.get('trust_position_body'),
          ),
          _section(
            context,
            icon: Icons.gps_fixed,
            title: strings.get('trust_gps_title'),
            body: strings.get('trust_gps_body'),
          ),
          _section(
            context,
            icon: Icons.privacy_tip_outlined,
            title: strings.get('trust_privacy_title'),
            body: strings.get('trust_privacy_body'),
            actions: [
              OutlinedButton.icon(
                onPressed: () => _open(context, privacyUrl),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(strings.get('trust_privacy_link')),
              ),
            ],
          ),
          _section(
            context,
            icon: Icons.delete_forever_outlined,
            title: strings.get('trust_delete_title'),
            body: strings.get('trust_delete_body'),
            actions: [
              FilledButton.icon(
                onPressed: () =>
                    Navigator.pushNamed(context, '/settings'),
                icon: const Icon(Icons.settings, size: 18),
                label: Text(strings.get('trust_delete_settings_button')),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _open(context, deleteAccountUrl),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(strings.get('trust_delete_web_link')),
              ),
            ],
          ),
          _section(
            context,
            icon: Icons.info_outline,
            title: strings.get('trust_not_official_title'),
            body: strings.get('not_official_note'),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              strings.get('developed_by'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, String url) async {
    final strings = context.read<AppState>().strings;
    final ok = await SocialShare.openLink(url);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.get('open_web_page_failed'))),
      );
    }
  }

  Widget _section(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String body,
    List<Widget> actions = const [],
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(body),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 12),
              ...actions,
            ],
          ],
        ),
      ),
    );
  }
}

