import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:url_launcher/url_launcher.dart';

import '../map/estimated_position.dart';
import '../models/experience.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../providers/app_state.dart';
import '../services/announcement_service.dart';
import '../services/auth_service.dart';
import '../services/authz_service.dart';
import '../theme/app_theme.dart';
import '../widgets/eid_special_card.dart';
import '../widgets/live_stats_card.dart';
import '../widgets/nearest_station_card.dart';
import '../widgets/prayer_times_card.dart';
import '../services/api_service.dart';
import '../services/local_data_service.dart';
import '../widgets/live_widgets.dart';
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
          const AnimatedEntrance(index: 1, child: _FeaturedTrainCard()),
          const AnimatedEntrance(index: 2, child: _VisitorChip()),
          const SizedBox(height: 20),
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
          // v2.16.0: Fast Ticket entry banner.
          AnimatedEntrance(
            index: 3,
            child: InkWell(
              onTap: () => Navigator.pushNamed(context, '/fast-ticket'),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                decoration: BoxDecoration(
                  gradient: AppColors.heroGradient,
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        gradient: AppColors.goldGradient,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.bolt,
                          color: AppColors.green900, size: 26),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.get('fast_ticket'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            strings.get('ft_subtitle'),
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios,
                        color: AppColors.gold300, size: 18),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const AnimatedEntrance(index: 3, child: LiveStatsCard()),
          const SizedBox(height: 12),
          const AnimatedEntrance(index: 4, child: NearestStationCard()),
          const SizedBox(height: 12),
          const AnimatedEntrance(index: 5, child: PrayerTimesCard()),
          const SizedBox(height: 12),
          const AnimatedEntrance(index: 6, child: EidSpecialCard()),
          const SizedBox(height: 12),
          AnimatedEntrance(
            index: 7,
            child: PremiumCard(
              child: ListTile(
                leading: const Icon(Icons.play_circle_fill),
                title: Text(strings.get('demo_video')),
                subtitle: Text(strings.get('demo_video_watch')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.pushNamed(context, '/demo-video'),
              ),
            ),
          ),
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
                  icon: Icons.menu_book_outlined,
                  label: strings.get('experiences'),
                  onTap: () => Navigator.pushNamed(context, '/experiences'),
                ),
                _PremiumLink(
                  icon: Icons.auto_stories_rounded,
                  label: strings.get('passenger_diary_title'),
                  onTap: () =>
                      Navigator.pushNamed(context, '/passenger-diary'),
                ),
                _PremiumLink(
                  icon: Icons.route_rounded,
                  label: strings.get('route_planner'),
                  onTap: () =>
                      Navigator.pushNamed(context, '/route-planner'),
                ),
                _PremiumLink(
                  icon: Icons.star_outline_rounded,
                  label: strings.get('feedback'),
                  onTap: () => Navigator.pushNamed(context, '/feedback'),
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
class _HeroSection extends StatefulWidget {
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
  State<_HeroSection> createState() => _HeroSectionState();
}

class _HeroSectionState extends State<_HeroSection> {
  int? _runningCount;
  int? _liveCount;

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  Future<void> _loadCounts() async {
    try {
      final running =
          await context.read<LocalDataService>().trainsRunningNow();
      var live = 0;
      try {
        final reports = await context.read<ApiService>().getAllLive();
        live = reports.where((r) => r.isActiveAt(DateTime.now())).length;
      } catch (_) {
        // Live count stays 0 offline; running count is local.
      }
      if (mounted) {
        setState(() {
          _runningCount = running.length;
          _liveCount = live;
        });
      }
    } catch (_) {
      // Hero still renders with photos + tagline.
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final fmt = context.read<AppState>().formatNumber;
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
                const PhotoCarousel(images: BrPhotos.heroes, height: 216),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          AppColors.green900.withValues(alpha: 0.62),
                        ],
                        stops: const [0.4, 1],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 46,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.tagline,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 8),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (_runningCount != null)
                            _heroChip(
                              icon: Icons.train,
                              label:
                                  '${fmt(_runningCount!)} ${strings.get('trains_running_now')}',
                            ),
                          if (_liveCount != null && _liveCount! > 0)
                            _heroChip(
                              pulse: true,
                              label:
                                  '${fmt(_liveCount!)} ${strings.get('live_reports_now')}',
                            ),
                          _heroChip(
                            icon: Icons.map_outlined,
                            label: strings.get('live_map'),
                            gold: true,
                            onTap: () =>
                                Navigator.pushNamed(context, '/live-map'),
                          ),
                        ],
                      ),
                    ],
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
            hint: widget.searchHint,
            onTap: widget.onSearch,
            onMicTap: widget.onMic,
            micTooltip: widget.micTooltip,
          ),
        ),
        const SizedBox(height: 240),
      ],
    );
  }

  Widget _heroChip({
    IconData? icon,
    required String label,
    bool pulse = false,
    bool gold = false,
    VoidCallback? onTap,
  }) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        gradient: gold ? AppColors.goldGradient : null,
        color: gold ? null : AppColors.green900.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: gold
              ? AppColors.gold300
              : Colors.white.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse)
            const LivePulseDot(size: 7)
          else if (icon != null)
            Icon(
              icon,
              size: 15,
              color: gold ? AppColors.green900 : AppColors.gold300,
            ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: gold ? AppColors.green900 : Colors.white,
            ),
          ),
        ],
      ),
    );
    return onTap == null ? chip : InkWell(onTap: onTap, child: chip);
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

/// Visitor counter chip (v2.14.1): sends an anonymous heartbeat
/// and shows the server's real counts — total, today, online now.
/// Hidden until the first successful response; never shows
/// invented numbers.
class _VisitorChip extends StatefulWidget {
  const _VisitorChip();

  @override
  State<_VisitorChip> createState() => _VisitorChipState();
}

class _VisitorChipState extends State<_VisitorChip> {
  VisitorStats? _stats;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _beat();
    _timer = Timer.periodic(const Duration(seconds: 120), (_) => _beat());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<String> _visitorId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('visitor_id');
    if (id == null || id.isEmpty) {
      final r = Random();
      id = 'app-${DateTime.now().microsecondsSinceEpoch}-'
          '${r.nextInt(1 << 32).toRadixString(16)}';
      await prefs.setString('visitor_id', id);
    }
    return id;
  }

  Future<void> _beat() async {
    try {
      final api = context.read<ApiService>();
      final id = await _visitorId();
      final stats = await api.visitorHeartbeat(id);
      if (mounted) setState(() => _stats = stats);
    } catch (_) {
      // Offline or pre-deploy server: keep the last real numbers.
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _stats;
    if (s == null) return const SizedBox.shrink();
    final t = context.watch<AppState>().strings;
    final fmt = context.read<AppState>().formatNumber;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.green800,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.gold500.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.groups_rounded, color: AppColors.gold400, size: 18),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '${t.get('visitors_total')} ${fmt(s.total)} · '
                '${t.get('visitors_today')} ${fmt(s.today)} · '
                '${t.get('visitors_online')} ${fmt(s.online)}',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Concept featured-train card (v2.14.0): the most relevant train
/// running right now — live passenger report first, otherwise a
/// timetable estimate clearly labelled অনুমান. Progress, next
/// stop and remaining journey come from [JourneyProgress]; no
/// number is invented when the timetable lacks it.
class _FeaturedTrainCard extends StatefulWidget {
  const _FeaturedTrainCard();

  @override
  State<_FeaturedTrainCard> createState() => _FeaturedTrainCardState();
}

class _FeaturedTrainCardState extends State<_FeaturedTrainCard> {
  RunningTrain? _running;
  LiveReport? _live;
  JourneyProgress? _progress;
  int _runningCount = 0;
  var _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final local = context.read<LocalDataService>();
      final running = await local.trainsRunningNow();
      List<LiveReport> live = const [];
      try {
        live = await context.read<ApiService>().getAllLive();
      } catch (_) {
        live = const [];
      }
      final active = live.where((r) => r.isActiveAt(DateTime.now())).toList();
      RunningTrain? pick;
      LiveReport? pickLive;
      for (final r in active) {
        for (final rt in running) {
          if (rt.detail.train.slug == r.train.slug) {
            pick = rt;
            pickLive = r;
            break;
          }
        }
        if (pick != null) break;
      }
      pick ??= running.isEmpty ? null : running.first;
      JourneyProgress? progress;
      if (pick != null) {
        progress = JourneyProgress.compute(
          stops: pick.detail.stops,
          journeyDate: pick.journeyDate,
          now: DateTime.now(),
          live: pickLive?.position,
        );
      }
      if (!mounted) return;
      setState(() {
        _running = pick;
        _live = pickLive;
        _progress = progress;
        _runningCount = running.length;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _running == null || _progress == null) {
      return const SizedBox.shrink();
    }
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final fmt = appState.formatNumber;
    final train = _running!.detail.train;
    final progress = _progress!;
    final stops = _running!.detail.stops;
    final origin = stops.isEmpty ? '' : stops.first.station.nameFor(lang);
    final dest = stops.isEmpty ? '' : stops.last.station.nameFor(lang);
    final next = progress.nextStop;
    final expected = progress.expectedArrivalNextStop;
    final nextTime = expected ??
        (next == null
            ? null
            : stopDateTime(next, _running!.journeyDate));
    final minsToNext = nextTime == null
        ? null
        : nextTime.difference(DateTime.now()).inMinutes;
    final remainingStops = progress.nextStopIndex == null
        ? 0
        : stops.length - progress.nextStopIndex!;
    final remainingKm = (progress.totalDistanceKm != null &&
            progress.distanceCoveredKm != null)
        ? (progress.totalDistanceKm! - progress.distanceCoveredKm!)
        : null;
    final isLive = _live != null;

    return Column(
      children: [
        PremiumCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: isLive
                          ? const Color(0xFFD32F2F)
                          : AppColors.green700,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isLive) const LivePulseDot(size: 7),
                        if (isLive) const SizedBox(width: 5),
                        Text(
                          isLive
                              ? strings.get('live_now')
                              : strings.get('estimated_schedule'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    int.tryParse(train.trainNumber) != null
                        ? fmt(int.parse(train.trainNumber))
                        : train.trainNumber,
                    style: TextStyle(
                      color: AppColors.gold600,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                train.nameFor(lang),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                '$origin → $dest',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              AnimatedProgressTrain(
                fraction: progress.progressFraction,
                color: appState.trainColor,
                live: isLive,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: PremiumButton(
                      label: strings.get('track_now'),
                      icon: Icons.my_location,
                      gold: true,
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/journey',
                        arguments: train.slug,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PremiumButton(
                      label: strings.get('book_ticket'),
                      icon: Icons.confirmation_number_outlined,
                      onPressed: () => launchUrl(
                        Uri.parse('https://eticket.railway.gov.bd'),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.get('next_stop'),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      next?.station.nameFor(lang) ?? '—',
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      minsToNext == null
                          ? strings.get('time_unknown')
                          : '${fmt(minsToNext < 0 ? 0 : minsToNext)} ${strings.get('minutes_away')}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.get('todays_journey'),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${fmt(remainingStops)} ${strings.get('stops_left')}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      remainingKm != null
                          ? '${fmt(remainingKm.round())} ${strings.get('km')} ${strings.get('remaining')}'
                          : '${fmt(_runningCount)} ${strings.get('trains_running_now')}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
