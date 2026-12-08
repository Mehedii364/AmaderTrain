import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_strings.dart';
import '../models/fast_ticket.dart';
import '../models/station.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/fast_ticket_service.dart';
import '../services/local_data_service.dart';
import '../services/local_notification_service.dart';
import '../theme/app_theme.dart';
import '../widgets/premium.dart';

/// Fast Ticket (দ্রুত টিকিট) hub — v2.16.0.
///
/// One tap from a saved route to the official Bangladesh Railway
/// eTicket search, with a copy-helper that keeps every form value
/// ready. Login, OTP and payment always happen on the official
/// site, entered by the user. Passenger data never leaves the
/// device (see FastTicketService).
class FastTicketScreen extends StatefulWidget {
  const FastTicketScreen({super.key});

  @override
  State<FastTicketScreen> createState() => _FastTicketScreenState();
}

class _FastTicketScreenState extends State<FastTicketScreen> {
  List<RoutePreset> _presets = [];
  List<PassengerProfile> _profiles = [];
  bool _loading = true;
  DateTime? _calcDate;

  /// Premium hamburger-menu sections (owner instruction 2026-12-04):
  /// 0 = আমার রুট, 1 = প্রোফাইল, 2 = টিকিট ছাড়ার সময়, 3 = রিমাইন্ডার.
  int _section = 0;
  bool _notifAllowed = false;

  FastTicketService get _service => FastTicketService(
      notifications: context.read<LocalNotificationService>());

  AppStrings get _strings => context.read<AppState>().strings;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = _service;
    final presets = await service.loadPresets();
    final profiles = await service.loadProfiles();
    final allowed =
        await context.read<LocalNotificationService>().areNotificationsEnabled();
    if (!mounted) return;
    setState(() {
      _presets = presets;
      _profiles = profiles;
      _notifAllowed = allowed;
      _loading = false;
    });
  }

  Future<void> _openPresetEditor([RoutePreset? preset]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _PresetEditorScreen(
          preset: preset,
          profiles: _profiles,
        ),
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _openProfileEditor([PassengerProfile? profile]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _ProfileEditorScreen(profile: profile),
      ),
    );
    if (saved == true) await _load();
  }

  void _openLaunch(RoutePreset preset) {
    PassengerProfile? profile;
    for (final p in _profiles) {
      if (p.id == preset.profileId) profile = p;
    }
    profile ??= _profiles.where((p) => p.isSelf).firstOrNull ??
        (_profiles.isEmpty ? null : _profiles.first);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _LaunchScreen(preset: preset, profile: profile),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final state = context.read<AppState>();
    const monthsBn = [
      'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
      'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর'
    ];
    const monthsEn = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final bn = state.language == 'bn';
    final month = bn ? monthsBn[date.month - 1] : monthsEn[date.month - 1];
    return '${state.formatNumber(date.day)} $month ${state.formatNumber(date.year)}';
  }

  String _saleLine(RoutePreset preset) {
    final strings = _strings;
    final journey = preset.journeyDateTime;
    if (journey == null) return '';
    final window = SaleWindow.forJourney(journey);
    switch (window.status) {
      case SaleStatus.open:
        return strings.get('ft_sale_open');
      case SaleStatus.journeyPassed:
        return strings.get('ft_sale_passed');
      case SaleStatus.notYetOpen:
        return strings.get('ft_sale_opens', {
          'date': _formatDate(window.releaseAt),
        });
    }
  }

  String _sectionTitle(int section) {
    final strings = _strings;
    return switch (section) {
      0 => strings.get('ft_my_routes'),
      1 => strings.get('ft_profiles'),
      2 => strings.get('ft_sec_release'),
      _ => strings.get('ft_sec_reminders'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('fast_ticket')),
        actions: [
          Builder(
            builder: (ctx) => IconButton(
              icon: const Icon(Icons.menu),
              tooltip: strings.get('ft_menu'),
              onPressed: () => Scaffold.of(ctx).openEndDrawer(),
            ),
          ),
        ],
      ),
      endDrawer: _buildMenuDrawer(),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _buildSectionBar(),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                    children: [
                      switch (_section) {
                        0 => _routesSection(),
                        1 => _profilesSection(),
                        2 => _releaseSection(),
                        _ => _remindersSection(),
                      },
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  /// Premium hamburger drawer: gold-on-green section navigation.
  Widget _buildMenuDrawer() {
    final strings = _strings;
    final theme = Theme.of(context);
    final items = <(IconData, String)>[
      (Icons.route_outlined, strings.get('ft_my_routes')),
      (Icons.person_outline, strings.get('ft_profiles')),
      (Icons.schedule, strings.get('ft_sec_release')),
      (Icons.notifications_outlined, strings.get('ft_sec_reminders')),
    ];
    return Drawer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: const BoxDecoration(gradient: AppColors.heroGradient),
            padding: const EdgeInsets.fromLTRB(20, 48, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: AppColors.goldGradient,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.bolt,
                      color: AppColors.green900, size: 28),
                ),
                const SizedBox(height: 12),
                Text(
                  strings.get('fast_ticket'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  strings.get('ft_subtitle'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: Colors.white70),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: Material(
                color: _section == i
                    ? AppColors.gold500.withValues(alpha: 0.16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: ListTile(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  leading: Icon(
                    items[i].$1,
                    color: _section == i
                        ? AppColors.gold600
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  title: Text(
                    items[i].$2,
                    style: TextStyle(
                      fontWeight:
                          _section == i ? FontWeight.w800 : FontWeight.w600,
                      color: _section == i
                          ? AppColors.gold700
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                  trailing: _section == i
                      ? const Icon(Icons.check_circle,
                          color: AppColors.gold600, size: 20)
                      : null,
                  onTap: () {
                    setState(() => _section = i);
                    Navigator.pop(context);
                  },
                ),
              ),
            ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              strings.get('ft_privacy_title'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Premium section bar under the app bar: current section title
  /// with a gold menu button (same drawer as the app-bar ☰).
  Widget _buildSectionBar() {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 24,
            decoration: BoxDecoration(
              gradient: AppColors.goldGradient,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _sectionTitle(_section),
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          Builder(
            builder: (ctx) => FilledButton.tonalIcon(
              icon: const Icon(Icons.menu, size: 18),
              label: Text(_strings.get('ft_menu')),
              onPressed: () => Scaffold.of(ctx).openEndDrawer(),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------
  // Section 0 — আমার রুট
  // ------------------------------------------------------------------
  Widget _routesSection() {
    final strings = _strings;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: AppColors.heroGradient,
            borderRadius: BorderRadius.circular(20),
          ),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.get('ft_how_title'),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: AppColors.gold300,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                strings.get('ft_how_body'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: Colors.white70),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            icon: const Icon(Icons.add),
            label: Text(strings.get('ft_add_route')),
            onPressed: () => _openPresetEditor(),
          ),
        ),
        const SizedBox(height: 16),
        if (_presets.isEmpty)
          PremiumCard(
            padding: const EdgeInsets.all(16),
            child: Text(strings.get('ft_no_routes')),
          )
        else
          for (final preset in _presets) ...[
            PremiumCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${preset.fromNameFor(strings.language)} → ${preset.toNameFor(strings.language)}',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: strings.get('ft_edit_route'),
                        onPressed: () => _openPresetEditor(preset),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _chip(Icons.event_seat,
                          preset.ticketClass.nameFor(strings.language)),
                      if (preset.trainLabel != null)
                        _chip(Icons.train, preset.trainLabel!),
                      if (preset.windowSeat)
                        _chip(Icons.window, strings.get('ft_window_seat')),
                      _chip(Icons.people,
                          '${context.read<AppState>().formatNumber(preset.passengerCount)}'),
                      if (preset.journeyDateTime != null)
                        _chip(Icons.calendar_month,
                            _formatDate(preset.journeyDateTime!)),
                    ],
                  ),
                  if (preset.journeyDateTime != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.schedule,
                            size: 16, color: AppColors.gold600),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(_saleLine(preset),
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.bolt),
                      label: Text(strings.get('ft_start')),
                      onPressed: () => _openLaunch(preset),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    strings.get('ft_official_handoff_note'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  // ------------------------------------------------------------------
  // Section 1 — প্রোফাইল
  // ------------------------------------------------------------------
  Widget _profilesSection() {
    final strings = _strings;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PremiumCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.lock_outline, color: AppColors.green600),
                  const SizedBox(width: 8),
                  Text(strings.get('ft_privacy_title'),
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 6),
              Text(strings.get('ft_privacy_body'),
                  style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            icon: const Icon(Icons.person_add_alt),
            label: Text(strings.get('ft_add_profile')),
            onPressed: () => _openProfileEditor(),
          ),
        ),
        const SizedBox(height: 16),
        if (_profiles.isEmpty)
          PremiumCard(
            padding: const EdgeInsets.all(16),
            child: Text(strings.get('ft_no_profiles')),
          )
        else
          for (final profile in _profiles) ...[
            PremiumCard(
              padding: const EdgeInsets.all(16),
              onTap: () => _openProfileEditor(profile),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: AppColors.green700,
                    child: Icon(Icons.person, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(profile.nameEn,
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700)),
                        Text(
                          '${strings.get('ft_nid')}: ${profile.nidMasked} · ${profile.mobile}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (profile.isSelf)
                    const Icon(Icons.verified, color: AppColors.gold600),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  // ------------------------------------------------------------------
  // Section 2 — টিকিট ছাড়ার সময়
  // ------------------------------------------------------------------
  Widget _releaseSection() {
    final strings = _strings;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PremiumCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.schedule, color: AppColors.gold600),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(strings.get('ft_calculator'),
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(strings.get('ft_release_rule'),
                  style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_month),
                label: Text(_calcDate == null
                    ? strings.get('ft_pick_date')
                    : _formatDate(_calcDate!)),
                onPressed: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate:
                        _calcDate ?? now.add(const Duration(days: 10)),
                    firstDate: now,
                    lastDate: now.add(const Duration(days: 90)),
                  );
                  if (picked != null) setState(() => _calcDate = picked);
                },
              ),
              if (_calcDate != null) ...[
                const SizedBox(height: 12),
                Builder(builder: (context) {
                  final window = SaleWindow.forJourney(_calcDate!);
                  final text = switch (window.status) {
                    SaleStatus.open => strings.get('ft_sale_open'),
                    SaleStatus.journeyPassed =>
                      strings.get('ft_sale_passed'),
                    SaleStatus.notYetOpen => strings.get('ft_sale_opens', {
                        'date': _formatDate(window.releaseAt),
                      }),
                  };
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: AppColors.heroGradient,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.bolt,
                            color: AppColors.gold300, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            text,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
              const SizedBox(height: 10),
              Text(strings.get('ft_eid_note'),
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Upcoming releases from saved routes.
        for (final preset in _presets)
          if (preset.journeyDateTime != null) ...[
            PremiumCard(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(Icons.train, color: AppColors.green600),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${preset.fromNameFor(strings.language)} → ${preset.toNameFor(strings.language)}',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${strings.get('ft_journey_date')}: ${_formatDate(preset.journeyDateTime!)}',
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          _saleLine(preset),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  // ------------------------------------------------------------------
  // Section 3 — রিমাইন্ডার
  // ------------------------------------------------------------------
  Widget _remindersSection() {
    final strings = _strings;
    final theme = Theme.of(context);
    final withDates =
        _presets.where((p) => p.journeyDateTime != null).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PremiumCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    _notifAllowed
                        ? Icons.notifications_active_outlined
                        : Icons.notifications_off_outlined,
                    color: _notifAllowed
                        ? AppColors.green600
                        : AppColors.gold600,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _notifAllowed
                          ? strings.get('ft_perm_on')
                          : strings.get('ft_perm_off'),
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(strings.get('ft_reminders_note'),
                  style: theme.textTheme.bodySmall),
              if (!_notifAllowed) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.notifications_outlined),
                    label: Text(strings.get('ft_perm_button')),
                    onPressed: () async {
                      final notifications =
                          context.read<LocalNotificationService>();
                      await notifications.requestPermission();
                      final allowed =
                          await notifications.areNotificationsEnabled();
                      if (!mounted) return;
                      setState(() => _notifAllowed = allowed);
                      await _service.refreshAlerts(strings);
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (withDates.isEmpty)
          PremiumCard(
            padding: const EdgeInsets.all(16),
            child: Text(strings.get('ft_no_reminders')),
          )
        else
          for (final preset in withDates) ...[
            PremiumCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${preset.fromNameFor(strings.language)} → ${preset.toNameFor(strings.language)}',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Switch(
                        value: preset.alertsEnabled,
                        onChanged: (value) async {
                          await _service.savePreset(
                            preset.copyWith(alertsEnabled: value),
                            strings,
                          );
                          await _load();
                        },
                      ),
                    ],
                  ),
                  Text(
                    '${strings.get('ft_journey_date')}: ${_formatDate(preset.journeyDateTime!)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  _alertRow(
                    strings.get('ft_alert_eve'),
                    SaleWindow.forJourney(preset.journeyDateTime!)
                        .releaseAt
                        .subtract(const Duration(hours: 12)),
                    preset.alertsEnabled,
                  ),
                  _alertRow(
                    strings.get('ft_alert_ready'),
                    SaleWindow.forJourney(preset.journeyDateTime!)
                        .releaseAt
                        .subtract(const Duration(minutes: 5)),
                    preset.alertsEnabled,
                  ),
                  _alertRow(
                    strings.get('ft_alert_open'),
                    SaleWindow.forJourney(preset.journeyDateTime!).releaseAt,
                    preset.alertsEnabled,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _alertRow(String label, DateTime when, bool enabled) {
    final strings = _strings;
    final theme = Theme.of(context);
    final past = when.isBefore(DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(
            past || !enabled
                ? Icons.notifications_off_outlined
                : Icons.notifications_active_outlined,
            size: 18,
            color: past || !enabled
                ? theme.colorScheme.onSurfaceVariant
                : AppColors.green600,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          Text(
            '${_formatDate(when)} · ${past ? strings.get('ft_alert_done') : strings.get('ft_alert_set')}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String label) {
    return Chip(
      avatar: Icon(icon, size: 16),
      label: Text(label),
      visualDensity: VisualDensity.compact,
    );
  }
}

// ---------------------------------------------------------------------------
// Station picker (shared)
// ---------------------------------------------------------------------------

Future<Station?> _pickStation(BuildContext context, AppStrings strings) {
  final data = context.read<LocalDataService>();
  return showModalBottomSheet<Station>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      var query = '';
      return StatefulBuilder(
        builder: (context, setSheetState) {
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.75,
            maxChildSize: 0.95,
            builder: (context, scrollController) {
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: strings.get('search_stations'),
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onChanged: (value) =>
                          setSheetState(() => query = value),
                    ),
                  ),
                  Expanded(
                    child: FutureBuilder<List<Station>>(
                      future: data.searchStations(q: query),
                      builder: (context, snapshot) {
                        final stations = snapshot.data ?? const <Station>[];
                        if (snapshot.connectionState ==
                                ConnectionState.waiting &&
                            stations.isEmpty) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }
                        return ListView.builder(
                          controller: scrollController,
                          itemCount: stations.length,
                          itemBuilder: (context, index) {
                            final station = stations[index];
                            return ListTile(
                              leading: const Icon(Icons.location_on_outlined),
                              title: Text(
                                  station.nameFor(strings.language)),
                              subtitle: strings.language == 'bn' &&
                                      station.nameEn.isNotEmpty
                                  ? Text(station.nameEn)
                                  : null,
                              onTap: () =>
                                  Navigator.pop(sheetContext, station),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          );
        },
      );
    },
  );
}

// ---------------------------------------------------------------------------
// Route preset editor
// ---------------------------------------------------------------------------

class _PresetEditorScreen extends StatefulWidget {
  const _PresetEditorScreen({this.preset, required this.profiles});

  final RoutePreset? preset;
  final List<PassengerProfile> profiles;

  @override
  State<_PresetEditorScreen> createState() => _PresetEditorScreenState();
}

class _PresetEditorScreenState extends State<_PresetEditorScreen> {
  Station? _from;
  Station? _to;
  TrainSummary? _train;
  List<TrainSummary> _trains = [];
  TicketClass _ticketClass = TicketClass.shovanChair;
  final _coachController = TextEditingController();
  bool _windowSeat = true;
  int _pax = 1;
  String? _profileId;
  DateTime? _journeyDate;
  bool _alerts = true;
  bool _saving = false;

  AppStrings get _strings => context.read<AppState>().strings;
  LocalDataService get _data => context.read<LocalDataService>();

  @override
  void initState() {
    super.initState();
    final p = widget.preset;
    if (p != null) {
      _ticketClass = p.ticketClass;
      _coachController.text = p.coachPreference;
      _windowSeat = p.windowSeat;
      _pax = p.passengerCount;
      _profileId = p.profileId;
      _journeyDate = p.journeyDateTime;
      _alerts = p.alertsEnabled;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _data.ensureLoaded();
        if (!mounted) return;
        setState(() {
          _from = _data.stationById(p.fromStationId);
          _to = _data.stationById(p.toStationId);
        });
        await _loadTrains();
        if (!mounted) return;
        if (p.trainSlug != null) {
          for (final t in _trains) {
            if (t.slug == p.trainSlug) setState(() => _train = t);
          }
        }
      });
    }
  }

  @override
  void dispose() {
    _coachController.dispose();
    super.dispose();
  }

  Future<void> _loadTrains() async {
    if (_from == null || _to == null) {
      setState(() => _trains = []);
      return;
    }
    final trains = await _data.searchTrains(
      from: _from!.nameEn,
      to: _to!.nameEn,
    );
    if (!mounted) return;
    setState(() {
      _trains = trains;
      if (_train != null &&
          !_trains.any((t) => t.slug == _train!.slug)) {
        _train = null;
      }
    });
  }

  Future<void> _pickFrom() async {
    final station = await _pickStation(context, _strings);
    if (station == null || !mounted) return;
    setState(() => _from = station);
    await _loadTrains();
  }

  Future<void> _pickTo() async {
    final station = await _pickStation(context, _strings);
    if (station == null || !mounted) return;
    setState(() => _to = station);
    await _loadTrains();
  }

  String _trainLabel(TrainSummary train) {
    final name = _strings.language == 'bn' && train.nameBn.isNotEmpty
        ? train.nameBn
        : train.nameEn;
    return '${train.trainNumber} $name';
  }

  Future<void> _save() async {
    final strings = _strings;
    if (_from == null || _to == null || _from!.id == _to!.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.get('ft_invalid_route'))),
      );
      return;
    }
    setState(() => _saving = true);
    final existing = widget.preset;
    final preset = RoutePreset(
      id: existing?.id ?? FastTicketService.newId(),
      fromStationId: _from!.id,
      fromNameEn: _from!.nameEn,
      fromNameBn: _from!.nameBn,
      toStationId: _to!.id,
      toNameEn: _to!.nameEn,
      toNameBn: _to!.nameBn,
      trainSlug: _train?.slug,
      trainLabel: _train == null ? null : _trainLabel(_train!),
      ticketClass: _ticketClass,
      coachPreference: _coachController.text.trim(),
      windowSeat: _windowSeat,
      passengerCount: _pax,
      profileId: _profileId,
      journeyDate: _journeyDate == null
          ? null
          : '${_journeyDate!.year.toString().padLeft(4, '0')}-${_journeyDate!.month.toString().padLeft(2, '0')}-${_journeyDate!.day.toString().padLeft(2, '0')}',
      alertsEnabled: _alerts,
    );
    final notifications = context.read<LocalNotificationService>();
    if (_alerts && _journeyDate != null) {
      final granted = await notifications.requestPermission();
      if (!granted && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.get('ft_permission_note'))),
        );
      }
    }
    await FastTicketService(notifications: notifications)
        .savePreset(preset, strings);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final strings = _strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(strings.get('ft_delete_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.get('ft_cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.get('ft_delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await FastTicketService(
            notifications: context.read<LocalNotificationService>())
        .deletePreset(widget.preset!.id, strings);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final theme = Theme.of(context);
    final state = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.preset == null
            ? strings.get('ft_add_route')
            : strings.get('ft_edit_route')),
        actions: [
          if (widget.preset != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: strings.get('ft_delete'),
              onPressed: _delete,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _stationField(
            label: strings.get('ft_from'),
            station: _from,
            onTap: _pickFrom,
          ),
          const SizedBox(height: 12),
          Center(
            child: IconButton.filledTonal(
              icon: const Icon(Icons.swap_vert),
              onPressed: () async {
                setState(() {
                  final tmp = _from;
                  _from = _to;
                  _to = tmp;
                });
                await _loadTrains();
              },
            ),
          ),
          const SizedBox(height: 12),
          _stationField(
            label: strings.get('ft_to'),
            station: _to,
            onTap: _pickTo,
          ),
          const SizedBox(height: 20),
          Text(strings.get('ft_train_optional'),
              style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          DropdownButtonFormField<TrainSummary?>(
            value: _train,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.train),
            ),
            items: [
              DropdownMenuItem<TrainSummary?>(
                value: null,
                child: Text(strings.get('ft_any_train')),
              ),
              for (final train in _trains)
                DropdownMenuItem<TrainSummary?>(
                  value: train,
                  child: Text(_trainLabel(train),
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => setState(() => _train = value),
          ),
          const SizedBox(height: 20),
          Text(strings.get('ft_class'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final cls in TicketClass.values)
                ChoiceChip(
                  label: Text(cls.nameFor(strings.language)),
                  selected: _ticketClass == cls,
                  onSelected: (_) => setState(() => _ticketClass = cls),
                ),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _coachController,
            decoration: InputDecoration(
              labelText: strings.get('ft_coach_pref'),
              hintText: strings.get('ft_coach_hint'),
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.view_column_outlined),
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.get('ft_window_seat')),
            value: _windowSeat,
            onChanged: (value) => setState(() => _windowSeat = value),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.get('ft_passengers')),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: _pax > 1
                      ? () => setState(() => _pax--)
                      : null,
                ),
                Text(state.formatNumber(_pax),
                    style: theme.textTheme.titleMedium),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: _pax < 4
                      ? () => setState(() => _pax++)
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(strings.get('ft_profiles'),
              style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            value: _profileId,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.person_outline),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('—'),
              ),
              for (final profile in widget.profiles)
                DropdownMenuItem<String?>(
                  value: profile.id,
                  child: Text(profile.nameEn),
                ),
            ],
            onChanged: (value) => setState(() => _profileId = value),
          ),
          const SizedBox(height: 20),
          Text(strings.get('ft_journey_date'),
              style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_month),
            label: Text(_journeyDate == null
                ? strings.get('ft_pick_date')
                : _formatDateShort(_journeyDate!)),
            onPressed: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate:
                    _journeyDate ?? now.add(const Duration(days: 10)),
                firstDate: now,
                lastDate: now.add(const Duration(days: 90)),
              );
              if (picked != null) setState(() => _journeyDate = picked);
            },
          ),
          if (_journeyDate != null) ...[
            const SizedBox(height: 8),
            Builder(builder: (context) {
              final window = SaleWindow.forJourney(_journeyDate!);
              final text = switch (window.status) {
                SaleStatus.open => strings.get('ft_sale_open'),
                SaleStatus.journeyPassed => strings.get('ft_sale_passed'),
                SaleStatus.notYetOpen => strings.get('ft_sale_opens', {
                    'date': _formatDateShort(window.releaseAt),
                  }),
              };
              return Row(
                children: [
                  const Icon(Icons.schedule,
                      size: 18, color: AppColors.gold600),
                  const SizedBox(width: 6),
                  Expanded(child: Text(text)),
                ],
              );
            }),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.get('ft_alerts')),
            subtitle: Text(strings.get('ft_alerts_note')),
            value: _alerts,
            onChanged: (value) => setState(() => _alerts = value),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              label: Text(strings.get('ft_save')),
              onPressed: _saving ? null : _save,
            ),
          ),
        ],
      ),
    );
  }

  Widget _stationField({
    required String label,
    required Station? station,
    required VoidCallback onTap,
  }) {
    final strings = _strings;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          prefixIcon: const Icon(Icons.location_on_outlined),
          suffixIcon: const Icon(Icons.arrow_drop_down),
        ),
        child: Text(
          station?.nameFor(strings.language) ??
              strings.get('ft_pick_station'),
          style: TextStyle(
            color: station == null
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : null,
          ),
        ),
      ),
    );
  }

  String _formatDateShort(DateTime date) {
    final state = context.read<AppState>();
    return '${state.formatNumber(date.day)}/${state.formatNumber(date.month)}/${state.formatNumber(date.year)}';
  }
}

// ---------------------------------------------------------------------------
// Passenger profile editor
// ---------------------------------------------------------------------------

class _ProfileEditorScreen extends StatefulWidget {
  const _ProfileEditorScreen({this.profile});

  final PassengerProfile? profile;

  @override
  State<_ProfileEditorScreen> createState() => _ProfileEditorScreenState();
}

class _ProfileEditorScreenState extends State<_ProfileEditorScreen> {
  final _nameController = TextEditingController();
  final _nidController = TextEditingController();
  final _mobileController = TextEditingController();
  DateTime? _dob;
  bool _isSelf = false;
  bool _saving = false;

  AppStrings get _strings => context.read<AppState>().strings;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    if (p != null) {
      _nameController.text = p.nameEn;
      _nidController.text = p.nid;
      _mobileController.text = p.mobile;
      _dob = p.dateOfBirth == null ? null : DateTime.tryParse(p.dateOfBirth!);
      _isSelf = p.isSelf;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nidController.dispose();
    _mobileController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final strings = _strings;
    final name = _nameController.text.trim();
    final nid = _nidController.text.replaceAll(RegExp(r'[^0-9]'), '');
    final mobile = _mobileController.text.replaceAll(RegExp(r'[^0-9]'), '');
    String? error;
    if (name.isEmpty) {
      error = strings.get('ft_invalid_name');
    } else if (!PassengerProfile.isValidNid(nid)) {
      error = strings.get('ft_invalid_nid');
    } else if (!PassengerProfile.isValidMobile(mobile)) {
      error = strings.get('ft_invalid_mobile');
    }
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    setState(() => _saving = true);
    final profile = PassengerProfile(
      id: widget.profile?.id ?? FastTicketService.newId(),
      nameEn: name.toUpperCase(),
      nid: nid,
      mobile: mobile,
      dateOfBirth: _dob == null
          ? null
          : '${_dob!.year.toString().padLeft(4, '0')}-${_dob!.month.toString().padLeft(2, '0')}-${_dob!.day.toString().padLeft(2, '0')}',
      isSelf: _isSelf,
    );
    await FastTicketService(
            notifications: context.read<LocalNotificationService>())
        .saveProfile(profile);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final strings = _strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(strings.get('ft_delete_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.get('ft_cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.get('ft_delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await FastTicketService(
            notifications: context.read<LocalNotificationService>())
        .deleteProfile(widget.profile!.id);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final state = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.profile == null
            ? strings.get('ft_add_profile')
            : strings.get('ft_edit_profile')),
        actions: [
          if (widget.profile != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: strings.get('ft_delete'),
              onPressed: _delete,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PremiumCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lock_outline, color: AppColors.green600),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(strings.get('ft_privacy_title'),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(strings.get('ft_privacy_body'),
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _nameController,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: strings.get('ft_name_en'),
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.person_outline),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nidController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: strings.get('ft_nid'),
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.badge_outlined),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _mobileController,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: strings.get('ft_mobile'),
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.phone_outlined),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.cake_outlined),
            label: Text(_dob == null
                ? strings.get('ft_dob')
                : '${state.formatNumber(_dob!.day)}/${state.formatNumber(_dob!.month)}/${state.formatNumber(_dob!.year)}'),
            onPressed: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: _dob ?? DateTime(now.year - 25),
                firstDate: DateTime(1930),
                lastDate: now,
              );
              if (picked != null) setState(() => _dob = picked);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.get('ft_is_self')),
            value: _isSelf,
            onChanged: (value) => setState(() => _isSelf = value),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              label: Text(strings.get('ft_save')),
              onPressed: _saving ? null : _save,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Launch flow — step card with one-tap copy buttons (core feature)
// ---------------------------------------------------------------------------

class _LaunchScreen extends StatefulWidget {
  const _LaunchScreen({required this.preset, this.profile});

  final RoutePreset preset;
  final PassengerProfile? profile;

  @override
  State<_LaunchScreen> createState() => _LaunchScreenState();
}

class _LaunchScreenState extends State<_LaunchScreen> {
  bool _nidVisible = false;
  DateTime? _journeyDate;

  AppStrings get _strings => context.read<AppState>().strings;

  @override
  void initState() {
    super.initState();
    _journeyDate = widget.preset.journeyDateTime;
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_strings.get('ft_copied')),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Future<void> _openOfficial({required bool search}) async {
    final Uri uri;
    if (search && _journeyDate != null) {
      uri = FastTicketService.searchUri(widget.preset, _journeyDate!);
    } else {
      uri = Uri.parse(FastTicketService.officialSiteUrl);
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String _dateText(DateTime date) {
    final state = context.read<AppState>();
    return '${state.formatNumber(date.day)}/${state.formatNumber(date.month)}/${state.formatNumber(date.year)}';
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final theme = Theme.of(context);
    final preset = widget.preset;
    final profile = widget.profile;
    final journey = _journeyDate;
    final window = journey == null ? null : SaleWindow.forJourney(journey);

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('ft_launch_title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Trip summary
          PremiumCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(strings.get('ft_summary'),
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(
                  '${preset.fromNameFor(strings.language)} → ${preset.toNameFor(strings.language)}',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Chip(
                      avatar: const Icon(Icons.event_seat, size: 16),
                      label:
                          Text(preset.ticketClass.nameFor(strings.language)),
                      visualDensity: VisualDensity.compact,
                    ),
                    if (preset.trainLabel != null)
                      Chip(
                        avatar: const Icon(Icons.train, size: 16),
                        label: Text(preset.trainLabel!),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (preset.windowSeat)
                      Chip(
                        avatar: const Icon(Icons.window, size: 16),
                        label: Text(strings.get('ft_window_seat')),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (preset.coachPreference.isNotEmpty)
                      Chip(
                        avatar: const Icon(Icons.view_column_outlined,
                            size: 16),
                        label: Text(preset.coachPreference),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_month),
                        label: Text(journey == null
                            ? strings.get('ft_pick_date')
                            : _dateText(journey)),
                        onPressed: () async {
                          final now = DateTime.now();
                          final picked = await showDatePicker(
                            context: context,
                            initialDate:
                                journey ?? now.add(const Duration(days: 10)),
                            firstDate: now,
                            lastDate: now.add(const Duration(days: 90)),
                          );
                          if (picked != null) {
                            setState(() => _journeyDate = picked);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                if (window != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.schedule,
                          size: 18, color: AppColors.gold600),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          switch (window.status) {
                            SaleStatus.open => strings.get('ft_sale_open'),
                            SaleStatus.journeyPassed =>
                              strings.get('ft_sale_passed'),
                            SaleStatus.notYetOpen =>
                              strings.get('ft_sale_opens', {
                                'date': _dateText(window.releaseAt),
                              }),
                          },
                          style: theme.textTheme.bodySmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Open official site — the purchase itself happens
          // there, never inside this app.
          Text(
            strings.get('ft_official_handoff_note'),
            style: theme.textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: const Icon(Icons.open_in_browser),
              label: Text(strings.get('ft_open_official')),
              onPressed: () => _openOfficial(search: true),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.home_outlined),
              label: Text(strings.get('ft_open_home')),
              onPressed: () => _openOfficial(search: false),
            ),
          ),
          const SizedBox(height: 20),

          // Steps
          _step(
            title: strings.get('ft_step1_title'),
            body: strings.get('ft_step1_body'),
            children: [
              if (profile != null)
                _copyRow(
                  label: strings.get('ft_mobile'),
                  value: profile.mobile,
                ),
            ],
          ),
          _step(
            title: strings.get('ft_step2_title'),
            body: strings.get('ft_step2_body'),
            children: [
              _copyRow(
                label: strings.get('ft_from'),
                value: FastTicketService.eticketStationName(
                    preset.fromNameEn),
              ),
              _copyRow(
                label: strings.get('ft_to'),
                value: FastTicketService.eticketStationName(preset.toNameEn),
              ),
              if (journey != null)
                _copyRow(
                  label: strings.get('ft_journey_date'),
                  value:
                      '${journey.year.toString().padLeft(4, '0')}-${journey.month.toString().padLeft(2, '0')}-${journey.day.toString().padLeft(2, '0')}',
                ),
              _copyRow(
                label: strings.get('ft_class'),
                value: preset.ticketClass.code,
              ),
            ],
          ),
          _step(
            title: strings.get('ft_step3_title'),
            body: strings.get('ft_step3_body'),
            children: [
              if (preset.trainLabel != null)
                _copyRow(
                  label: strings.get('ft_train_optional'),
                  value: preset.trainLabel!,
                ),
              if (preset.coachPreference.isNotEmpty)
                _copyRow(
                  label: strings.get('ft_coach_pref'),
                  value: preset.coachPreference,
                ),
              if (preset.windowSeat)
                _noteRow(Icons.window, strings.get('ft_step3_window')),
              _noteRow(Icons.timer_outlined, strings.get('ft_step3_hold')),
            ],
          ),
          _step(
            title: strings.get('ft_step4_title'),
            body: strings.get('ft_step4_body'),
          ),
          _step(
            title: strings.get('ft_step5_title'),
            body: strings.get('ft_step5_body'),
            children: [
              if (profile != null) ...[
                _copyRow(
                  label: strings.get('ft_name_en'),
                  value: profile.nameEn,
                ),
                _copyRow(
                  label: strings.get('ft_nid'),
                  value: profile.nid,
                  maskedValue: profile.nidMasked,
                  visible: _nidVisible,
                  onToggleVisibility: () =>
                      setState(() => _nidVisible = !_nidVisible),
                ),
                if (profile.dateOfBirth != null)
                  _copyRow(
                    label: strings.get('ft_dob'),
                    value: profile.dateOfBirth!,
                  ),
              ],
            ],
          ),
          _step(
            title: strings.get('ft_step6_title'),
            body: strings.get('ft_step6_body'),
          ),
          const SizedBox(height: 8),
          Text(
            strings.get('ft_eid_note'),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _step({
    required String title,
    required String body,
    List<Widget> children = const [],
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PremiumCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(body, style: theme.textTheme.bodySmall),
            for (final child in children) ...[
              const SizedBox(height: 8),
              child,
            ],
          ],
        ),
      ),
    );
  }

  Widget _noteRow(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.gold600),
        const SizedBox(width: 8),
        Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
      ],
    );
  }

  Widget _copyRow({
    required String label,
    required String value,
    String? maskedValue,
    bool visible = true,
    VoidCallback? onToggleVisibility,
  }) {
    final strings = _strings;
    final shown = (maskedValue != null && !visible) ? maskedValue : value;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color:
                            Theme.of(context).colorScheme.onSurfaceVariant)),
                Text(shown,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          if (onToggleVisibility != null)
            IconButton(
              icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
              tooltip:
                  visible ? strings.get('ft_hide') : strings.get('ft_show'),
              onPressed: onToggleVisibility,
            ),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.copy, size: 16),
            label: Text(strings.get('ft_copy')),
            onPressed: () => _copy(value),
          ),
        ],
      ),
    );
  }
}
