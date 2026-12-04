import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';

import '../models/experience.dart';
import '../models/journey.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/connectivity_service.dart';
import '../services/fast_ticket_service.dart';
import '../services/favourites_service.dart';
import '../services/local_data_service.dart';
import '../services/local_notification_service.dart';
import '../services/location_service.dart';
import '../services/push_notification_service.dart';
import '../services/smart_alert_service.dart';
import '../services/station_alarm_service.dart';
import '../services/update_service.dart';
import '../services/drive_backup_service.dart';
import 'chats_list_screen.dart';
import 'home_screen.dart';
import 'onboarding_screen.dart';
import 'live_trains_screen.dart';
import 'profile_screen.dart';
import 'radar_screen.dart';

/// Bottom-navigation shell for the five main sections:
/// হোম / লাইভ / রাডার / চ্যাট / প্রোফাইল.
///
/// Detail screens (train detail, journey, 3D ride, map, chat
/// channel…) are still pushed on top of the shell as before, so the
/// bottom bar only appears on the five main tabs.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  Timer? _smartAlertTimer;
  StreamSubscription<String?>? _notificationTapSub;

  static const List<Widget> _tabs = [
    HomeScreen(),
    LiveTrainsScreen(),
    RadarScreen(),
    ChatsListScreen(),
    ProfileScreen(),
  ];

  @override
  void initState() {
    super.initState();
    // Smart alerts evaluate in-app every minute (existing alert
    // plumbing is in-app; see SmartAlertService docs).
    _smartAlertTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_evaluateSmartAlerts()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_evaluateSmartAlerts());
      unawaited(_initNotifications());
      unawaited(_checkUpdate());
      unawaited(DriveBackupService().maybeAutoBackup());
      unawaited(_maybeShowOnboarding());
    });
  }

  /// v2.13.0: premium welcome on first launch only.
  Future<void> _maybeShowOnboarding() async {
    try {
      if (!mounted) return;
      if (await OnboardingScreen.shouldShow() && mounted) {
        await Navigator.pushNamed(context, '/onboarding');
      }
    } catch (_) {
      // Onboarding must never break the shell.
    }
  }

  /// v2.11.0: free-store builds have no store auto-update —
  /// check the website for a newer version and prompt once.
  Future<void> _checkUpdate() async {
    if (!mounted) return;
    try {
      final service = UpdateService();
      final update = await service.checkForUpdate();
      if (update == null || !mounted) return;
      final strings = context.read<AppState>().strings;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(strings.get('update_available_title')),
          content: Text(
            '${strings.get('update_available_body', {
                  'new': update.latestVersion,
                  'current': update.currentVersion,
                })}${update.note.isEmpty ? '' : '\n\n${update.note}'}',
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await service.dismiss(update.latestVersion);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(strings.get('update_later')),
            ),
            FilledButton(
              onPressed: () async {
                await launchUrl(
                  Uri.parse(update.downloadUrl),
                  mode: LaunchMode.externalApplication,
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(strings.get('update_now')),
            ),
          ],
        ),
      );
    } catch (_) {
      // Update check must never break the shell.
    }
  }

  /// v2.0.9: resume a configured station alarm, route notification
  /// taps (including cold-start payloads) to the right screen.
  Future<void> _initNotifications() async {
    if (!mounted) return;
    try {
      final localNotifications = context.read<LocalNotificationService>();
      final push = context.read<PushNotificationService>();
      _notificationTapSub =
          localNotifications.onNotificationTap.listen(_openPayload);
      await context.read<StationAlarmService>().resumeIfConfigured();
      // v2.16.0: keep Fast Ticket seat-opening alerts scheduled.
      await FastTicketService(notifications: localNotifications)
          .refreshAlerts(context.read<AppState>().strings);
      final launchPayload = await localNotifications.getLaunchPayload();
      if (launchPayload != null) _openPayload(launchPayload);
      final pushPayload = push.initialPayload;
      if (pushPayload != null) _openPayload(pushPayload);
    } catch (_) {
      // Notifications must never break the shell.
    }
  }

  void _openPayload(String? payload) {
    if (!mounted || payload == null) return;
    final trainSlug = LocalNotificationService.trainSlugFromPayload(payload);
    if (trainSlug != null && trainSlug.isNotEmpty) {
      Navigator.pushNamed(context, '/train', arguments: trainSlug);
      return;
    }
    if (payload.startsWith('station_alarm:')) {
      Navigator.pushNamed(context, '/alerts');
      return;
    }
    if (payload.startsWith('fast_ticket:')) {
      Navigator.pushNamed(context, '/fast-ticket');
      return;
    }
    if (payload == 'announcement') {
      setState(() => _index = 0);
    }
  }

  @override
  void dispose() {
    _smartAlertTimer?.cancel();
    _notificationTapSub?.cancel();
    super.dispose();
  }

  /// The user's station for departure reminders: nearest station
  /// with verified coordinates when location is already permitted,
  /// otherwise null (origin station is used per train).
  Future<String?> _userStationSlug() async {
    try {
      final location = context.read<LocationService>();
      if (!await location.hasPermission()) return null;
      final position = await location.currentPosition();
      if (position == null) return null;
      final local = context.read<LocalDataService>();
      final stations = await local.searchStations();
      String? bestSlug;
      var bestDistance = double.infinity;
      for (final station in stations) {
        if (!station.hasCoordinates) continue;
        final dLat = station.lat! - position.latitude;
        final dLng = station.lng! - position.longitude;
        final distance = math.sqrt(dLat * dLat + dLng * dLng);
        if (distance < bestDistance) {
          bestDistance = distance;
          bestSlug = station.slug;
        }
      }
      return bestSlug;
    } catch (_) {
      return null;
    }
  }

  Future<void> _evaluateSmartAlerts() async {
    if (!mounted) return;
    try {
      final smartAlerts = context.read<SmartAlertService>();
      final favourites = context.read<FavouritesService>();
      final local = context.read<LocalDataService>();
      final api = context.read<ApiService>();
      final appState = context.read<AppState>();
      final lang = appState.language;
      final now = DateTime.now();
      final userStationSlug = await _userStationSlug();

      for (final slug in favourites.trainSlugs) {
        if (!smartAlerts.isEnabled(slug)) continue;
        final detail = await local.getTrainDetail(slug);
        if (detail.stops.isEmpty) continue;

        // Departure from the user's station (or origin fallback).
        DateTime? departure;
        String? stationLabel;
        String? departureLabel;
        for (final stop in detail.stops) {
          final isUserStation = userStationSlug != null
              ? stop.station.slug == userStationSlug
              : stop == detail.stops.first;
          if (!isUserStation) continue;
          departure = stopDateTime(stop, now, useArrival: false);
          stationLabel = stop.station.nameFor(lang);
          departureLabel = departure == null
              ? null
              : appState.formatTimeOfDay(departure);
          break;
        }

        // Delay from passenger live reports only.
        int? delayMinutes;
        try {
          final liveStatus = await api.getTrainLive(slug);
          final progress = JourneyProgress.compute(
            stops: detail.stops,
            journeyDate: now,
            now: now,
            live: liveStatus.live,
          );
          delayMinutes = progress.delayMinutes;
        } catch (_) {
          // No live data: no delay alert (never invented).
        }

        // v2.0.9: fired smart alerts also become system
        // notifications (polling fallback until Firebase push is
        // configured; delay text stays passenger-reported).
        await context.read<PushNotificationService>().evaluateWithFallback(
              smartAlerts: smartAlerts,
              trainSlug: slug,
          trainLabel:
              '${detail.train.nameFor(lang)} (${detail.train.trainNumber})',
          now: now,
          nextDepartureFromUserStation: departure,
          userStationLabel: stationLabel,
          departureTimeLabel: departureLabel,
          delayMinutes: delayMinutes,
        );
      }
    } catch (_) {
      // Smart alerts must never break the shell.
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final isOnline = context.watch<ConnectivityService>().isOnline;
    final smartAlerts = context.watch<SmartAlertService>();
    final pendingAlerts = smartAlerts.pendingBanner;

    return Scaffold(
      floatingActionButton: const _ContactFab(),
      body: Column(
        children: [
          // Offline badge: schedules/fares/stations/safety keep
          // working from the bundled dataset.
          if (!isOnline)
            Material(
              color: Theme.of(context).colorScheme.errorContainer,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.cloud_off_outlined,
                        size: 18,
                        color:
                            Theme.of(context).colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          strings.get('offline_note'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Chip(
                        label: Text(strings.get('offline')),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize:
                            MaterialTapTargetSize.shrinkWrap,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          // Smart alert banner (departure reminders + passenger-
          // reported delay alerts for favourite trains).
          for (final alert in pendingAlerts)
            Material(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      Icon(
                        alert.kind == SmartAlertKind.delay
                            ? Icons.schedule_outlined
                            : Icons.notifications_active_outlined,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          alert.kind == SmartAlertKind.delay
                              ? strings.get('smart_alert_delay', {
                                  'train': alert.trainLabel,
                                  'minutes': '${alert.delayMinutes ?? 0}',
                                })
                              : strings.get('smart_alert_departure', {
                                  'train': alert.trainLabel,
                                  'station': alert.stationLabel ?? '',
                                  'time': alert.departureTimeLabel ?? '',
                                }),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: smartAlerts.acknowledgeBanner,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _index,
              children: _tabs,
            ),
          ),
        ],
      ),
      bottomNavigationBar: _PremiumBottomNav(
        index: _index,
        onSelected: (index) {
          HapticFeedback.selectionClick();
          setState(() => _index = index);
        },
        items: [
          _NavItem(Icons.home_outlined, Icons.home, strings.get('nav_home')),
          _NavItem(
              Icons.rss_feed_outlined, Icons.rss_feed, strings.get('nav_live')),
          _NavItem(Icons.radar_outlined, Icons.radar, strings.get('nav_radar')),
          _NavItem(
              Icons.message_outlined, Icons.message, strings.get('nav_chat')),
          _NavItem(
              Icons.person_outlined, Icons.person, strings.get('nav_profile')),
        ],
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Floating premium bottom navigation (v2.13.0): rounded bar with
/// soft shadow and an animated gold pill behind the active tab.
class _PremiumBottomNav extends StatelessWidget {
  const _PremiumBottomNav({
    required this.index,
    required this.onSelected,
    required this.items,
  });

  final int index;
  final ValueChanged<int> onSelected;
  final List<_NavItem> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isLight = scheme.brightness == Brightness.light;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: scheme.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: scheme.shadow.withValues(alpha: isLight ? 0.14 : 0.4),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: _NavButton(
                  item: items[i],
                  selected: i == index,
                  onTap: () => onSelected(i),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            gradient: selected ? AppColors.goldGradient : null,
            borderRadius: BorderRadius.circular(20),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: AppColors.gold600.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: selected ? 1.12 : 1,
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutBack,
                child: Icon(
                  selected ? item.selectedIcon : item.icon,
                  size: 23,
                  color: selected
                      ? AppColors.green900
                      : scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  color: selected
                      ? AppColors.green900
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Floating admin-contact button (v2.15.0): WhatsApp-style green
/// button opening Messenger / WhatsApp / Email options from the
/// admin-set social settings. Hidden when nothing is set.
class _ContactFab extends StatefulWidget {
  const _ContactFab();

  @override
  State<_ContactFab> createState() => _ContactFabState();
}

class _ContactFabState extends State<_ContactFab> {
  SocialLinks? _links;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final links = await context.read<ApiService>().getSocialLinks();
      if (mounted) setState(() => _links = links);
    } catch (_) {}
  }

  void _openSheet() {
    final links = _links!;
    final t = context.read<AppState>().strings;
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.get('contact_admin_title'),
                style: Theme.of(sheetContext)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (links.messengerUrl.isNotEmpty)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1877F2)),
                icon: const Icon(Icons.forum_rounded),
                label: Text(t.get('contact_messenger')),
                onPressed: () {
                  Navigator.pop(sheetContext);
                  launchUrl(Uri.parse(links.messengerUrl),
                      mode: LaunchMode.externalApplication);
                },
              ),
            if (links.whatsappUrl.isNotEmpty) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366)),
                icon: const Icon(Icons.chat_rounded),
                label: Text(t.get('contact_whatsapp')),
                onPressed: () {
                  Navigator.pop(sheetContext);
                  launchUrl(Uri.parse(links.whatsappUrl),
                      mode: LaunchMode.externalApplication);
                },
              ),
            ],
            if (links.contactEmail.isNotEmpty) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                style:
                    FilledButton.styleFrom(backgroundColor: AppColors.gold500),
                icon: const Icon(Icons.email_rounded, color: AppColors.green900),
                label: Text(t.get('contact_email'),
                    style: const TextStyle(color: AppColors.green900)),
                onPressed: () {
                  Navigator.pop(sheetContext);
                  launchUrl(Uri.parse('mailto:${links.contactEmail}'));
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final links = _links;
    if (links == null || !links.hasContact) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 76),
      child: FloatingActionButton(
        heroTag: 'contactFab',
        backgroundColor: const Color(0xFF25D366),
        foregroundColor: Colors.white,
        onPressed: _openSheet,
        child: const Icon(Icons.chat_rounded),
      ),
    );
  }
}
