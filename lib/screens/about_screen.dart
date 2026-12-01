import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../providers/app_state.dart';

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
