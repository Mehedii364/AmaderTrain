import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/announcement_service.dart';
import '../services/auth_service.dart';
import '../services/authz_service.dart';
import '../theme/app_theme.dart';
import '../widgets/eid_special_card.dart';
import '../widgets/live_stats_card.dart';
import '../widgets/nearest_station_card.dart';
import '../widgets/prayer_times_card.dart';
import '../widgets/premium.dart';

/// Premium home (v2.13.0): illustrated hero with overlapping
/// search, quick-action grid, live sections and premium cards —
/// every existing feature kept, presentation upgraded.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final auth = context.watch<AuthService>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                gradient: AppColors.goldGradient,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.train,
                size: 20,
                color: AppColors.green900,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(child: Text(strings.appName)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => context.read<AppState>().toggleLanguage(),
            child: Text(
              appState.language == 'en' ? 'বাংলা' : 'EN',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontFamily: 'NotoSansBengali',
                fontWeight: FontWeight.w700,
              ),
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
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          AnimatedEntrance(
            child: _HeroSection(
              tagline: strings.get('tagline'),
              searchHint: strings.get('home_search_prompt'),
              micTooltip: strings.get('voice_search'),
              onSearch: () => Navigator.pushNamed(context, '/search'),
              onMic: () => Navigator.pushNamed(
                context,
                '/search',
                arguments: 'voice',
              ),
            ),
          ),
          const SizedBox(height: 38),
          ...context.watch<AnnouncementService>().activeAnnouncements.map(
                (announcement) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: PremiumCard(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            gradient: AppColors.goldGradient,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.campaign,
                            color: AppColors.green900,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                announcement.title,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                announcement.displayBody,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: () => context
                              .read<AnnouncementService>()
                              .dismiss(announcement.id),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          AnimatedEntrance(
            index: 1,
            child: SectionHeader(title: strings.get('quick_links')),
          ),
          AnimatedEntrance(
            index: 2,
            child: GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.70,
              children: [
                QuickActionTile(
                  icon: Icons.rss_feed,
                  label: strings.get('live_trains'),
                  gold: true,
                  onTap: () => Navigator.pushNamed(context, '/live-trains'),
                ),
                QuickActionTile(
                  icon: Icons.radar,
                  label: strings.get('radar'),
                  onTap: () => Navigator.pushNamed(context, '/radar'),
                ),
                QuickActionTile(
                  icon: Icons.train,
                  label: strings.get('search_trains'),
                  onTap: () => Navigator.pushNamed(context, '/search'),
                ),
                QuickActionTile(
                  icon: Icons.location_on,
                  label: strings.get('stations'),
                  onTap: () => Navigator.pushNamed(context, '/stations'),
                ),
                QuickActionTile(
                  icon: Icons.map,
                  label: strings.get('live_map'),
                  onTap: () => Navigator.pushNamed(context, '/live-map'),
                ),
                QuickActionTile(
                  icon: Icons.health_and_safety,
                  label: strings.get('rail_safety'),
                  onTap: () => Navigator.pushNamed(context, '/safety'),
                ),
                QuickActionTile(
                  icon: Icons.favorite,
                  label: strings.get('favourites'),
                  onTap: () => Navigator.pushNamed(context, '/favourites'),
                ),
                QuickActionTile(
                  icon: Icons.notifications,
                  label: strings.get('station_alerts'),
                  onTap: () => Navigator.pushNamed(context, '/alerts'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const AnimatedEntrance(index: 3, child: LiveStatsCard()),
          const SizedBox(height: 12),
          const AnimatedEntrance(index: 4, child: NearestStationCard()),
          const SizedBox(height: 12),
          const AnimatedEntrance(index: 5, child: PrayerTimesCard()),
          const SizedBox(height: 12),
          const AnimatedEntrance(index: 6, child: EidSpecialCard()),
          const SizedBox(height: 24),
          AnimatedEntrance(
            index: 7,
            child: SectionHeader(title: strings.get('more_features')),
          ),
          AnimatedEntrance(
            index: 8,
            child: Column(
              children: [
                _PremiumLink(
                  icon: Icons.emergency_outlined,
                  label: strings.get('emergency_title'),
                  onTap: () => Navigator.pushNamed(context, '/emergency'),
                ),
                _PremiumLink(
                  icon: Icons.auto_stories_outlined,
                  label: strings.get('diary_title'),
                  onTap: () => Navigator.pushNamed(context, '/diary'),
                ),
                _PremiumLink(
                  icon: Icons.child_care_outlined,
                  label: strings.get('kids_title'),
                  onTap: () => Navigator.pushNamed(context, '/kids'),
                ),
                _PremiumLink(
                  icon: Icons.share_location,
                  label: strings.get('share_location'),
                  onTap: () => Navigator.pushNamed(context, '/share'),
                ),
                _PremiumLink(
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
                _PremiumLink(
                  icon: Icons.forum,
                  label: strings.get('train_chats'),
                  onTap: () => Navigator.pushNamed(context, '/chats'),
                ),
                _PremiumLink(
                  icon: Icons.shopping_bag,
                  label: strings.get('shop'),
                  onTap: () => Navigator.pushNamed(context, '/shop'),
                ),
                _PremiumLink(
                  icon: Icons.search,
                  label: strings.get('lost_found'),
                  onTap: () => Navigator.pushNamed(context, '/lost-found'),
                ),
                _PremiumLink(
                  icon: Icons.person,
                  label: strings.get('profile'),
                  onTap: () => Navigator.pushNamed(context, '/profile'),
                ),
                _PremiumLink(
                  icon: Icons.leaderboard,
                  label: strings.get('leaderboard'),
                  onTap: () => Navigator.pushNamed(context, '/leaderboard'),
                ),
                if (context.watch<AuthZService>().isStaff)
                  _PremiumLink(
                    icon: Icons.admin_panel_settings,
                    label: strings.get('admin_panel'),
                    onTap: () => Navigator.pushNamed(context, '/admin'),
                  ),
                _PremiumLink(
                  icon: Icons.info,
                  label: strings.get('about_app'),
                  onTap: () => Navigator.pushNamed(context, '/about'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          AnimatedEntrance(
            index: 9,
            child: auth.isLoggedIn
                ? PremiumCard(
                    child: Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: const BoxDecoration(
                            gradient: AppColors.heroGradient,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.person,
                            color: AppColors.gold300,
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                auth.user?.name ?? '',
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(
                                auth.user?.email ?? '',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              context.read<AuthService>().logout(),
                          child: Text(strings.get('logout')),
                        ),
                      ],
                    ),
                  )
                : PremiumCard(
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                Navigator.pushNamed(context, '/login'),
                            child: Text(strings.get('login')),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: PremiumButton(
                            label: strings.get('register'),
                            gold: true,
                            onPressed: () =>
                                Navigator.pushNamed(context, '/register'),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 28),
          Text(
            strings.disclaimer,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Text(
            strings.get('map_data_note'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Illustrated hero banner with the search pill overlapping its
/// lower edge.
class _HeroSection extends StatelessWidget {
  const _HeroSection({
    required this.tagline,
    required this.searchHint,
    required this.micTooltip,
    required this.onSearch,
    required this.onMic,
  });

  final String tagline;
  final String searchHint;
  final String micTooltip;
  final VoidCallback onSearch;
  final VoidCallback onMic;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: AppColors.green900.withValues(alpha: 0.25),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              children: [
                Image.asset(
                  'assets/images/premium/hero_train.jpg',
                  height: 200,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          AppColors.green900.withValues(alpha: 0.55),
                        ],
                        stops: const [0.45, 1],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 44,
                  child: Text(
                    tagline,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      shadows: [
                        Shadow(color: Colors.black54, blurRadius: 8),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: -24,
          child: PremiumSearchField(
            hint: searchHint,
            onTap: onSearch,
            onMicTap: onMic,
            micTooltip: micTooltip,
          ),
        ),
        const SizedBox(height: 224),
      ],
    );
  }
}

class _PremiumLink extends StatelessWidget {
  const _PremiumLink({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PremiumCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: theme.colorScheme.primary, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(label, style: theme.textTheme.titleSmall),
            ),
            Icon(
              Icons.chevron_right,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
