import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/announcement_service.dart';
import '../services/auth_service.dart';
import '../services/authz_service.dart';
import '../widgets/eid_special_card.dart';
import '../widgets/live_stats_card.dart';
import '../widgets/nearest_station_card.dart';
import '../widgets/prayer_times_card.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final auth = context.watch<AuthService>();

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.appName),
        actions: [
          TextButton(
            onPressed: () => context.read<AppState>().toggleLanguage(),
            child: Text(
              appState.language == 'en' ? 'বাংলা' : 'EN',
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: strings.get('settings'),
            onPressed: () => Navigator.pushNamed(context, '/settings'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ...context.watch<AnnouncementService>().activeAnnouncements.map(
                (announcement) => Card(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: ListTile(
                    leading: const Icon(Icons.campaign),
                    title: Text(announcement.title),
                    subtitle: Text(announcement.displayBody),
                    trailing: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => context
                          .read<AnnouncementService>()
                          .dismiss(announcement.id),
                    ),
                  ),
                ),
              ),
          Text(
            strings.get('tagline'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            readOnly: true,
            onTap: () => Navigator.pushNamed(context, '/search'),
            decoration: InputDecoration(
              hintText: strings.get('home_search_prompt'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                icon: const Icon(Icons.mic_none_outlined),
                tooltip: strings.get('voice_search'),
                onPressed: () => Navigator.pushNamed(
                  context,
                  '/search',
                  arguments: 'voice',
                ),
              ),
              border: const OutlineInputBorder(),
              filled: true,
            ),
          ),
          const SizedBox(height: 16),
          const PrayerTimesCard(),
          const SizedBox(height: 16),
          const EidSpecialCard(),
          const SizedBox(height: 16),
          const LiveStatsCard(),
          const SizedBox(height: 16),
          const NearestStationCard(),
          const SizedBox(height: 24),
          Text(
            strings.get('quick_links'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          _QuickLink(
            icon: Icons.rss_feed,
            label: strings.get('live_trains'),
            onTap: () => Navigator.pushNamed(context, '/live-trains'),
          ),
          _QuickLink(
            icon: Icons.radar,
            label: strings.get('radar'),
            onTap: () => Navigator.pushNamed(context, '/radar'),
          ),
          _QuickLink(
            icon: Icons.train,
            label: strings.get('search_trains'),
            onTap: () => Navigator.pushNamed(context, '/search'),
          ),
          _QuickLink(
            icon: Icons.location_on,
            label: strings.get('stations'),
            onTap: () => Navigator.pushNamed(context, '/stations'),
          ),
          _QuickLink(
            icon: Icons.health_and_safety,
            label: strings.get('rail_safety'),
            onTap: () => Navigator.pushNamed(context, '/safety'),
          ),
          _QuickLink(
            icon: Icons.emergency_outlined,
            label: strings.get('emergency_title'),
            onTap: () => Navigator.pushNamed(context, '/emergency'),
          ),
          _QuickLink(
            icon: Icons.auto_stories_outlined,
            label: strings.get('diary_title'),
            onTap: () => Navigator.pushNamed(context, '/diary'),
          ),
          _QuickLink(
            icon: Icons.child_care_outlined,
            label: strings.get('kids_title'),
            onTap: () => Navigator.pushNamed(context, '/kids'),
          ),
          _QuickLink(
            icon: Icons.map,
            label: strings.get('live_map'),
            onTap: () => Navigator.pushNamed(context, '/live-map'),
          ),
          _QuickLink(
            icon: Icons.share_location,
            label: strings.get('share_location'),
            onTap: () => Navigator.pushNamed(context, '/share'),
          ),
          _QuickLink(
            icon: Icons.favorite,
            label: strings.get('favourites'),
            onTap: () => Navigator.pushNamed(context, '/favourites'),
          ),
          _QuickLink(
            icon: Icons.notifications,
            label: strings.get('station_alerts'),
            onTap: () => Navigator.pushNamed(context, '/alerts'),
          ),
          _QuickLink(
            icon: Icons.message,
            label: strings.get('msg'),
            onTap: () => Navigator.pushNamed(
              context,
              '/chat',
              arguments: <String, String?>{
                'channelId': 'general',
                'title': strings.get('chat_general'),
              },
            ),
          ),
          _QuickLink(
            icon: Icons.forum,
            label: strings.get('train_chats'),
            onTap: () => Navigator.pushNamed(context, '/chats'),
          ),
          _QuickLink(
            icon: Icons.shopping_bag,
            label: strings.get('shop'),
            onTap: () => Navigator.pushNamed(context, '/shop'),
          ),
          _QuickLink(
            icon: Icons.search,
            label: strings.get('lost_found'),
            onTap: () => Navigator.pushNamed(context, '/lost-found'),
          ),
          _QuickLink(
            icon: Icons.person,
            label: strings.get('profile'),
            onTap: () => Navigator.pushNamed(context, '/profile'),
          ),
          _QuickLink(
            icon: Icons.leaderboard,
            label: strings.get('leaderboard'),
            onTap: () => Navigator.pushNamed(context, '/leaderboard'),
          ),
          if (context.watch<AuthZService>().isStaff)
            _QuickLink(
              icon: Icons.admin_panel_settings,
              label: strings.get('admin_panel'),
              onTap: () => Navigator.pushNamed(context, '/admin'),
            ),
          _QuickLink(
            icon: Icons.info,
            label: strings.get('about_app'),
            onTap: () => Navigator.pushNamed(context, '/about'),
          ),
          const SizedBox(height: 24),
          if (auth.isLoggedIn)
            ListTile(
              leading: const Icon(Icons.person),
              title: Text(auth.user?.name ?? ''),
              subtitle: Text(auth.user?.email ?? ''),
              trailing: TextButton(
                onPressed: () => context.read<AuthService>().logout(),
                child: Text(strings.get('logout')),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pushNamed(context, '/login'),
                    child: Text(strings.get('login')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pushNamed(context, '/register'),
                    child: Text(strings.get('register')),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 32),
          Text(
            strings.disclaimer,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Colors.grey.shade600),
          ),
          const SizedBox(height: 8),
          Text(
            strings.get('map_data_note'),
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }
}

class _QuickLink extends StatelessWidget {
  const _QuickLink({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(label),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
