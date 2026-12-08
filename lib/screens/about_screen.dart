import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../models/experience.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../widgets/social_share.dart';

/// About this app — disclaimers, data sources and credits.
///
/// The honesty rules are stated here in plain language:
/// - NOT official, NOT affiliated with Bangladesh Railway.
/// - No public Bangladesh Railway API exists; live data is user-reported.
/// - Fares come from official fare lists (mostly 2016, excl. VAT).
/// - International trains (Maitree/Bandhan/Mitali) are suspended since
///   18 Jul 2024 and are never listed as running.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('about_app'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            strings.get('app_name'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text('v${AppConfig.appVersion}'),
          const SizedBox(height: 16),
          _section(
            context,
            strings.get('about_app'),
            strings.get('not_official_note'),
          ),
          _section(
            context,
            strings.get('data_sources'),
            '${strings.get('timetable_source')}\n\n'
            '${strings.get('fare_note')}\n\n'
            '${strings.get('offline_data_detail')}',
          ),
          _section(
            context,
            strings.get('live_map'),
            strings.get('user_reported_estimate'),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.verified_user_outlined),
              title: Text(strings.get('trust_link_tile')),
              subtitle: Text(strings.get('trust_intro')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, '/trust'),
            ),
          ),
          _section(
            context,
            strings.get('photo_credits_title'),
            'Subarna Express — Ifthekhar Omer (CC BY-SA 4.0)\n'
            'Train on Hardinge Bridge — Shariful Islam (Masum) (CC BY-SA 4.0)\n'
            'Kamalapur Railway Station — S.M.M.Musabbir Uddin (CC BY 4.0)\n'
            'Ekota Express and Drutajan crossing — Wiki_Ruhan (CC0)\n'
            'Rajshahi Railway Station — Nahid.rajbd (CC BY-SA 4.0)\n'
            'Dinajpur station platform at night — Salim_Khandoker (CC BY-SA 4.0)\n'
            'Domar railway — Nasif05 (CC BY-SA 4.0)\n'
            'Munshiganj station tracks — Kabir1122 (CC BY 4.0)\n\n'
            'Source: Wikimedia Commons. Photos are real Bangladesh '
            'Railway scenes; where a photo illustrates a specific '
            'train or station it is symbolic, not that exact service.',
          ),
          const SizedBox(height: 16),
          const _SocialLinksCard(),
          const SizedBox(height: 16),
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

  Widget _section(BuildContext context, String title, String body) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(body),
          ],
        ),
      ),
    );
  }
}

/// Official social + store links (admin-set; hidden when unset)
/// and one-tap app sharing (v2.13.3).
class _SocialLinksCard extends StatefulWidget {
  const _SocialLinksCard();

  @override
  State<_SocialLinksCard> createState() => _SocialLinksCardState();
}

class _SocialLinksCardState extends State<_SocialLinksCard> {
  SocialLinks _links = const SocialLinks();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final links = await context.read<ApiService>().getSocialLinks();
      if (mounted) setState(() => _links = links);
    } catch (_) {
      // Offline: only the share row shows.
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.get('follow_us'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (_links.hasSocial)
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
            if (_links.hasSocial) const SizedBox(height: 12),
            SocialShareRow(
              text: strings.get('share_app_text'),
              strings: strings,
            ),
          ],
        ),
      ),
    );
  }
}
