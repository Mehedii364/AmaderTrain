import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../l10n/app_strings.dart';
import '../providers/app_state.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/drive_backup_service.dart';
import '../services/favourite_alerts_service.dart';
import '../services/favourites_service.dart';
import '../theme/app_theme.dart';
import '../services/local_data_service.dart';
import '../services/local_data_wipe.dart';
import '../services/notification_settings_service.dart';
import '../widgets/home_widget_settings_card.dart';
import '../widgets/push_settings_card.dart';
import '../widgets/station_alarm_card.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final auth = context.watch<AuthService>();

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('settings'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            strings.get('language'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          RadioListTile<String>(
            title: const Text('English'),
            value: 'en',
            groupValue: appState.language,
            onChanged: (value) {
              if (value != null) context.read<AppState>().setLanguage(value);
            },
          ),
          RadioListTile<String>(
            title: const Text('বাংলা'),
            value: 'bn',
            groupValue: appState.language,
            onChanged: (value) {
              if (value != null) context.read<AppState>().setLanguage(value);
            },
          ),
          const SizedBox(height: 16),
          Text(
            strings.get('theme'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          RadioListTile<ThemeMode>(
            title: Text(strings.get('theme_light')),
            value: ThemeMode.light,
            groupValue: appState.themeMode,
            onChanged: (value) {
              if (value != null) context.read<AppState>().setThemeMode(value);
            },
          ),
          RadioListTile<ThemeMode>(
            title: Text(strings.get('theme_dark')),
            value: ThemeMode.dark,
            groupValue: appState.themeMode,
            onChanged: (value) {
              if (value != null) context.read<AppState>().setThemeMode(value);
            },
          ),
          RadioListTile<ThemeMode>(
            title: Text(strings.get('theme_system')),
            value: ThemeMode.system,
            groupValue: appState.themeMode,
            onChanged: (value) {
              if (value != null) context.read<AppState>().setThemeMode(value);
            },
          ),
          const SizedBox(height: 16),
          Text(
            strings.get('theme_accent'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          // Premium theme (v2.18.0): deep navy-teal + warm gold.
          // Picking it selects the premium accent and dark mode
          // together so the deep showcase variant shows at once;
          // the light variant stays premium-styled if the user
          // later switches back to Light above.
          _PremiumThemeCard(
            selected: AppTheme.isPremiumAccent(appState.accentName),
            isBangla: appState.language == 'bn',
            onTap: () async {
              final state = context.read<AppState>();
              await state.setAccentName(AppTheme.premiumAccentName);
              await state.setThemeMode(ThemeMode.dark);
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in AppTheme.accents.entries)
                ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: entry.value, radius: 8),
                  label: Text(_accentLabel(strings, entry.key)),
                  selected: appState.accentName == entry.key,
                  onSelected: (_) async {
                    final state = context.read<AppState>();
                    await state.setAccentName(entry.key);
                    if (AppTheme.isPremiumAccent(entry.key)) {
                      await state.setThemeMode(ThemeMode.dark);
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            strings.get('leave_buffer'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final mins in [15, 30, 45, 60])
                ChoiceChip(
                  label: Text(
                      '${appState.formatNumber(mins)} ${strings.get('planner_minutes')}'),
                  selected: appState.leaveBufferMin == mins,
                  onSelected: (_) =>
                      context.read<AppState>().setLeaveBufferMin(mins),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const _FavAlertsTile(),
          const SizedBox(height: 16),
          Text(
            strings.get('clock_format'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          RadioListTile<String>(
            title: Text(strings.get('clock_12')),
            value: '12',
            groupValue: appState.clockFormat,
            onChanged: (value) {
              if (value != null) {
                context.read<AppState>().setClockFormat(value);
              }
            },
          ),
          RadioListTile<String>(
            title: Text(strings.get('clock_24')),
            value: '24',
            groupValue: appState.clockFormat,
            onChanged: (value) {
              if (value != null) {
                context.read<AppState>().setClockFormat(value);
              }
            },
          ),
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Text(
              strings.get('clock_preview', {
                'time': appState.formatTimeOfDay(DateTime(2000, 1, 1, 13, 5)),
              }),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            strings.get('train_color'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            strings.get('train_color_hint'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: AppState.trainColorOptions.map((color) {
              final selected = appState.trainColor.value == color.value;
              return GestureDetector(
                onTap: () => context.read<AppState>().setTrainColor(color),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? Theme.of(context).colorScheme.onSurface
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: selected
                      ? const Icon(Icons.check, color: Colors.white)
                      : null,
                ),
              );
            }).toList(),
          ),
          if (auth.isLoggedIn) ...[
            const SizedBox(height: 16),
            Text(
              strings.get('notifications'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            _notificationToggles(context),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.lock),
              title: Text(strings.get('change_password')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _showChangePassword(context),
            ),
            ListTile(
              leading: const Icon(Icons.help),
              title: Text(strings.get('help_faq')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, '/help'),
            ),
            ListTile(
              leading: const Icon(Icons.feedback),
              title: Text(strings.get('feedback')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, '/feedback'),
            ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: Text(strings.get('logout')),
              subtitle: Text(auth.user?.email ?? ''),
              onTap: () => context.read<AuthService>().logout(),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_forever,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                strings.get('delete_account'),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
              onTap: () => _showDeleteAccount(context),
            ),
          ] else ...[
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.help),
              title: Text(strings.get('help_faq')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, '/help'),
            ),
            ListTile(
              leading: const Icon(Icons.feedback),
              title: Text(strings.get('feedback')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, '/feedback'),
            ),
          ],
          const SizedBox(height: 24),
          const HomeWidgetSettingsCard(),
          const SizedBox(height: 16),
          // v2.0.9: push topics follow favourite trains; station
          // alarm destination from the full station list.
          PushSettingsCard(
            trains: [
              for (final slug in context.watch<FavouritesService>().trainSlugs)
                if (context.read<LocalDataService>().trainBySlug(slug)
                    case final train?)
                  train,
            ],
          ),
          const SizedBox(height: 16),
          // v2.9.0: user-data backup — export to Drive/share,
          // restore from file. Secrets never leave the phone.
          const _DriveBackupCard(),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.backup),
                  title: Text(strings.get('backup_export')),
                  subtitle: Text(strings.get('backup_export_sub')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final count = await BackupService.exportAndShare();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(count >= 0
                            ? strings.get('backup_export_done', {
                                'count': count.toString(),
                              })
                            : strings.get('backup_failed')),
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.restore),
                  title: Text(strings.get('backup_import')),
                  subtitle: Text(strings.get('backup_import_sub')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final count = await BackupService.importFromFile();
                    if (!context.mounted) return;
                    if (count == 0) return; // cancelled
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(count > 0
                            ? strings.get('backup_import_done', {
                                'count': count.toString(),
                              })
                            : strings.get('backup_failed')),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FutureBuilder(
            future: context.read<LocalDataService>().searchStations(),
            builder: (context, snapshot) {
              final stations = snapshot.data;
              if (stations == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return StationAlarmCard(stations: stations);
            },
          ),
          const SizedBox(height: 24),
          Text(
            strings.get('about'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text('${AppConfig.appName} ${AppConfig.appVersion}'),
          const SizedBox(height: 8),
          Text(strings.disclaimer),
          const SizedBox(height: 8),
          Text(strings.get('map_data_note')),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.info),
            title: Text(strings.get('about_app')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pushNamed(context, '/about'),
          ),
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: Text(strings.get('trust_link_tile')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pushNamed(context, '/trust'),
          ),
          const SizedBox(height: 8),
          Text(
            strings.get('developed_by'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  /// Accent chip label. The premium accent has no string-table
  /// entry yet, so its label is spelled out here (both
  /// languages) instead of leaking the raw key.
  String _accentLabel(AppStrings strings, String key) {
    if (AppTheme.isPremiumAccent(key)) {
      return strings.language == 'bn'
          ? 'প্রিমিয়াম · নীল-সবুজ ও সোনালি'
          : 'Premium · Navy-teal & Gold';
    }
    return strings.get('accent_$key');
  }

  Widget _notificationToggles(BuildContext context) {
    final strings = context.read<AppState>().strings;
    final service = context.watch<NotificationSettingsService>();
    final settings = service.settings;

    Widget toggle(
      String label,
      bool value,
      ValueChanged<bool> onChanged,
    ) {
      return SwitchListTile(
        title: Text(label),
        value: value,
        onChanged: onChanged,
      );
    }

    return Column(
      children: [
        toggle(
          strings.get('notifications_all'),
          settings.alertsEnabled,
          (value) => service.update(
            settings.copyWith(alertsEnabled: value),
          ),
        ),
        toggle(
          strings.get('alert_on_arrival'),
          settings.arrivalAlerts,
          (value) => service.update(
            settings.copyWith(arrivalAlerts: value),
          ),
        ),
        toggle(
          strings.get('alert_on_departure'),
          settings.departureAlerts,
          (value) => service.update(
            settings.copyWith(departureAlerts: value),
          ),
        ),
        toggle(
          strings.get('alert_distance_toggle'),
          settings.distanceAlerts,
          (value) => service.update(
            settings.copyWith(distanceAlerts: value),
          ),
        ),
        toggle(
          strings.get('alert_pre_departure'),
          settings.preDepartureReminders,
          (value) => service.update(
            settings.copyWith(preDepartureReminders: value),
          ),
        ),
        toggle(
          strings.get('announcements'),
          settings.announcements,
          (value) => service.update(
            settings.copyWith(announcements: value),
          ),
        ),
        toggle(
          strings.get('alert_sound'),
          settings.soundEnabled,
          (value) => service.update(
            settings.copyWith(soundEnabled: value),
          ),
        ),
      ],
    );
  }

  Future<void> _showChangePassword(BuildContext context) async {
    final strings = context.read<AppState>().strings;
    final currentController = TextEditingController();
    final newController = TextEditingController();
    final confirmController = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(strings.get('change_password')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: currentController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: strings.get('current_password'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: newController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: strings.get('new_password'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: confirmController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: strings.get('confirm_password'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(strings.get('cancel')),
            ),
            FilledButton(
              onPressed: () async {
                if (newController.text != confirmController.text ||
                    newController.text.length < 8) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(
                      content: Text(strings.get('password_mismatch')),
                    ),
                  );
                  return;
                }
                final ok = await context.read<AuthService>().changePassword(
                      currentPassword: currentController.text,
                      newPassword: newController.text,
                    );
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext);
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? strings.get('password_changed')
                            : context.read<AuthService>().error ??
                                strings.errorGeneric,
                      ),
                    ),
                  );
                }
              },
              child: Text(strings.get('save')),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showDeleteAccount(BuildContext context) async {
    final strings = context.read<AppState>().strings;
    final passwordController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(strings.get('delete_account')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(strings.get('delete_account_confirm')),
              const SizedBox(height: 12),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: strings.get('password'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(strings.get('cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(strings.get('delete_account')),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !context.mounted) return;

    final ok = await context.read<AuthService>().deleteAccount(
          password: passwordController.text,
        );
    if (!context.mounted) return;
    if (ok) {
      // Wipe every local trace of the account on this device.
      final prefs = await SharedPreferences.getInstance();
      await LocalDataWipe.wipe(prefs);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.get('account_deleted'))),
        );
        Navigator.pushNamedAndRemoveUntil(context, '/', (_) => false);
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.read<AuthService>().error ?? strings.errorGeneric,
          ),
        ),
      );
    }
  }
}

/// Premium theme preview card (v2.18.0): a navy-teal gradient
/// miniature with gold accents. Tapping it selects the premium
/// theme (accent + dark mode, handled by the caller). Pure
/// gradient/shadow rendering — smooth on Android and iOS — and
/// every text slot flexes so large font sizes cannot overflow.
class _PremiumThemeCard extends StatelessWidget {
  const _PremiumThemeCard({
    required this.selected,
    required this.isBangla,
    required this.onTap,
  });

  final bool selected;
  final bool isBangla;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = isBangla ? 'প্রিমিয়াম থিম' : 'Premium theme';
    final subtitle = isBangla
        ? 'গভীর নীল-সবুজ ভিত্তি, উষ্ণ সোনালি অ্যাকসেন্ট, গভীর ছায়া'
        : 'Deep navy-teal base, warm gold accents, deeper shadows';
    final sample = isBangla ? '752 লালমনি এক্সপ্রেস' : '752 Lalmoni Express';
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: AppColors.premiumHeroGradient,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected
                    ? AppColors.premiumGold
                    : AppColors.premiumGold.withValues(alpha: 0.35),
                width: selected ? 2 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.navy900.withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.workspace_premium,
                            size: 20,
                            color: AppColors.premiumGold,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              title,
                              softWrap: true,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (selected) ...[
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.check_circle,
                              size: 20,
                              color: AppColors.premiumGold,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        softWrap: true,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color:
                                AppColors.premiumGold.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.train,
                              size: 15,
                              color: AppColors.premiumGold,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                sample,
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFFEF3C7),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Google Drive backup card (v2.12.2): shows the signed-in Google
/// account and last backup time, offers explicit sign-in/out, and
/// surfaces the real error when backup/restore fails.
class _DriveBackupCard extends StatefulWidget {
  const _DriveBackupCard();

  @override
  State<_DriveBackupCard> createState() => _DriveBackupCardState();
}

class _DriveBackupCardState extends State<_DriveBackupCard> {
  final DriveBackupService _drive = DriveBackupService();
  String? _email;
  DateTime? _lastBackup;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final email = await _drive.currentEmail();
    final last = await _drive.lastBackupAt();
    if (!mounted) return;
    setState(() {
      _email = email;
      _lastBackup = last;
    });
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 6)),
    );
  }

  String _errorText(AppStrings strings, DriveResult r) {
    if (r.noBackup) return strings.get('drive_no_backup');
    if (r.error == 'cancelled') return strings.get('drive_signin_cancelled');
    return strings.get('drive_error', {'error': r.error ?? ''});
  }

  Future<void> _signIn() async {
    setState(() => _busy = true);
    final r = await _drive.signInDetailed();
    if (!mounted) return;
    setState(() => _busy = false);
    final strings = context.read<AppState>().strings;
    if (r.ok) {
      _show(strings.get('drive_account', {'email': r.email ?? ''}));
    } else {
      _show(_errorText(strings, r));
    }
    await _refresh();
  }

  Future<void> _signOut() async {
    await _drive.signOut();
    await _refresh();
  }

  Future<void> _backup() async {
    setState(() => _busy = true);
    final r = await _drive.backupNow();
    if (!mounted) return;
    setState(() => _busy = false);
    final strings = context.read<AppState>().strings;
    _show(r.ok ? strings.get('drive_backup_done') : _errorText(strings, r));
    await _refresh();
  }

  Future<void> _restore() async {
    setState(() => _busy = true);
    final r = await _drive.restoreNow();
    if (!mounted) return;
    setState(() => _busy = false);
    final strings = context.read<AppState>().strings;
    _show(r.ok
        ? strings.get('backup_import_done', {'count': '${r.count ?? 0}'})
        : _errorText(strings, r));
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final lastText = _lastBackup == null
        ? null
        : strings.get('drive_last_backup', {
            'when':
                '${_lastBackup!.day}/${_lastBackup!.month}/${_lastBackup!.year}',
          });
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.account_circle),
            title: Text(_email == null
                ? strings.get('drive_not_signed_in')
                : strings.get('drive_account', {'email': _email!})),
            subtitle: lastText == null ? null : Text(lastText),
            trailing: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(
                    onPressed: _email == null ? _signIn : _signOut,
                    child: Text(_email == null
                        ? strings.get('drive_signin')
                        : strings.get('drive_signout')),
                  ),
          ),
          ListTile(
            leading: const Icon(Icons.cloud_upload),
            title: Text(strings.get('drive_backup')),
            subtitle: Text(strings.get('drive_backup_sub')),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : _backup,
          ),
          ListTile(
            leading: const Icon(Icons.cloud_download),
            title: Text(strings.get('drive_restore')),
            subtitle: Text(strings.get('drive_restore_sub')),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : _restore,
          ),
        ],
      ),
    );
  }
}

/// Favourite-train alerts toggle (v2.15.0).
class _FavAlertsTile extends StatefulWidget {
  const _FavAlertsTile();

  @override
  State<_FavAlertsTile> createState() => _FavAlertsTileState();
}

class _FavAlertsTileState extends State<_FavAlertsTile> {
  bool? _enabled;

  @override
  void initState() {
    super.initState();
    context.read<FavouriteAlertsService>().isEnabled().then((v) {
      if (mounted) setState(() => _enabled = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(strings.get('fav_alerts')),
      subtitle: Text(strings.get('fav_alerts_note')),
      value: _enabled ?? false,
      onChanged: _enabled == null
          ? null
          : (v) async {
              setState(() => _enabled = v);
              await context
                  .read<FavouriteAlertsService>()
                  .setEnabled(v, strings);
            },
    );
  }
}
