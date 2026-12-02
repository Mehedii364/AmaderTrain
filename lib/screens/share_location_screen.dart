import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/error_view.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../l10n/app_strings.dart';
import '../models/live_report.dart';
import '../models/points.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/history_service.dart';
import '../services/location_service.dart';
import '../services/points_service.dart';
import '../widgets/live_badge.dart';

/// One-tap "I'm inside this train" sharing.
///
/// ANONYMOUS in the 2-in-1 build (docs/live-api.md): no login is
/// required — sharing is an opt-in, anonymous GPS report. Location
/// permission is requested only when the user taps share, never
/// silently. Sharing sends one position per tap plus a refresh while
/// this screen is open (at most every 30 seconds) and stops when the
/// user leaves the screen. No background location tracking. Reports
/// expire 10 minutes after they are reported.
class ShareLocationScreen extends StatefulWidget {
  const ShareLocationScreen({super.key, this.initialTrainSlug});

  final String? initialTrainSlug;

  @override
  State<ShareLocationScreen> createState() => _ShareLocationScreenState();
}

class _ShareLocationScreenState extends State<ShareLocationScreen> {
  final _searchController = TextEditingController();
  List<TrainSummary> _searchResults = [];
  TrainSummary? _selectedTrain;
  SharedReport? _activeReport;
  bool _searching = false;
  bool _sharing = false;
  String? _error;
  Timer? _countdownTimer;
  Timer? _refreshTimer;
  int? _secondsRemaining;
  double? _gpsAccuracyM;

  @override
  void initState() {
    super.initState();
    final slug = widget.initialTrainSlug;
    if (slug != null && slug.isNotEmpty) {
      _loadTrain(slug);
    }
  }

  Future<void> _loadTrain(String slug) async {
    try {
      final detail = await context.read<ApiService>().getTrainDetail(slug);
      if (!mounted) return;
      setState(() => _selectedTrain = detail.train);
    } on ApiException {
      // Leave the picker empty; the user can search instead.
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _refreshTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _searchTrains() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final page =
          await context.read<ApiService>().searchTrains(q: query);
      if (!mounted) return;
      setState(() => _searchResults = page.items);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = localizedApiError(
            context.read<AppState>().strings, e));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _startTimers() {
    _countdownTimer?.cancel();
    _refreshTimer?.cancel();
    _updateCountdown();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _updateCountdown();
    });
    _refreshTimer = Timer.periodic(AppConfig.shareRefreshInterval, (_) {
      _refreshShare();
    });
  }

  void _updateCountdown() {
    final report = _activeReport;
    if (report == null) return;
    final remaining = report.secondsRemainingAt(DateTime.now());
    if (!mounted) return;
    setState(() => _secondsRemaining = remaining);
    if (remaining == 0) {
      _stopSharing();
    }
  }

  Future<void> _refreshShare() async {
    final train = _selectedTrain;
    if (train == null || _activeReport == null) return;
    final position =
        await context.read<LocationService>().currentPosition();
    if (position == null || !mounted) return;
    try {
      final report = await context.read<ApiService>().shareLocation(
            slug: train.slug,
            lat: position.latitude,
            lng: position.longitude,
            speedKmh: position.speed >= 0 ? position.speed * 3.6 : null,
          );
      if (!mounted) return;
      setState(() => _activeReport = report);
    } on ApiException {
      // Keep the previous report; it expires on its own after 10 minutes.
    }
  }

  Future<void> _share() async {
    final train = _selectedTrain;
    if (train == null) return;
    final strings = context.read<AppState>().strings;
    setState(() {
      _sharing = true;
      _error = null;
    });
    try {
      // GPS consent: explicit, every first time. Sharing is optional
      // and anonymous — other users see only the train's position.
      final prefs = await SharedPreferences.getInstance();
      final consented = prefs.getBool('gps_consent') ?? false;
      if (!consented) {
        final agreed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(strings.get('gps_consent_title')),
            content: Text(strings.get('gps_consent_detail')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(strings.get('cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(strings.get('gps_consent_agree')),
              ),
            ],
          ),
        );
        if (agreed != true) {
          if (mounted) setState(() => _sharing = false);
          return;
        }
        await prefs.setBool('gps_consent', true);
      }
      // Permission is requested only now, when the user taps share.
      final granted =
          await context.read<LocationService>().requestPermission();
      if (!granted) {
        if (!mounted) return;
        setState(() => _error = strings.get('location_permission_needed'));
        return;
      }
      final position =
          await context.read<LocationService>().currentPosition();
      if (position == null) {
        if (!mounted) return;
        setState(() => _error = strings.get('location_unavailable'));
        return;
      }
      final report = await context.read<ApiService>().shareLocation(
            slug: train.slug,
            lat: position.latitude,
            lng: position.longitude,
            speedKmh: position.speed >= 0 ? position.speed * 3.6 : null,
          );
      if (!mounted) return;
      setState(() {
        _activeReport = report;
        _gpsAccuracyM = position.accuracy;
      });
      _startTimers();
      // Points + trip history for the share.
      await context.read<PointsService>().award(
            PointType.shareLive,
            refId:
                'share:${train.slug}:${DateTime.now().year}-${DateTime.now().month}-${DateTime.now().day}',
          );
      await context.read<HistoryService>().recordTrip(
            trainSlug: train.slug,
            trainNumber: train.trainNumber,
            trainNameEn: train.nameEn,
            trainNameBn: train.nameBn,
            sharedLive: true,
          );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = localizedApiError(
            context.read<AppState>().strings, e));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _stopSharing() {
    _countdownTimer?.cancel();
    _refreshTimer?.cancel();
    if (mounted) {
      setState(() {
        _activeReport = null;
        _secondsRemaining = null;
      });
    }
  }

  String _formatRemaining(AppStrings strings, int seconds) {
    final minutes = seconds ~/ 60;
    final secs = seconds % 60;
    if (minutes > 0) {
      return strings.get('sharing_expires_in', {
        'time':
            '${strings.get('minutes_short', {'n': '$minutes'})} ${strings.get('seconds_short', {'n': '$secs'})}',
      });
    }
    return strings.get('sharing_expires_in',
        {'time': strings.get('seconds_short', {'n': '$secs'})});
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('share_location'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const LiveBadge(),
          const SizedBox(height: 8),
          Text(
            strings.get('share_anonymous'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Text(
            strings.get('pick_train'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(strings.get('pick_train_hint')),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _searchTrains(),
            decoration: InputDecoration(
              hintText: strings.get('search_hint'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                icon: const Icon(Icons.search),
                onPressed: _searchTrains,
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          if (_searching)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Center(child: CircularProgressIndicator()),
            ),
          ..._searchResults.map(
            (train) => RadioListTile<TrainSummary>(
              title: Text(
                '${train.nameFor(lang)} (${train.trainNumber})',
              ),
              value: train,
              groupValue: _selectedTrain,
              onChanged: (value) => setState(() => _selectedTrain = value),
            ),
          ),
          if (_selectedTrain != null) ...[
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                leading: const Icon(Icons.train),
                title: Text(
                  '${_selectedTrain!.nameFor(lang)} (${_selectedTrain!.trainNumber})',
                ),
                subtitle: Text(
                  _selectedTrain!.origin != null &&
                          _selectedTrain!.destination != null
                      ? '${_selectedTrain!.origin!.nameFor(lang)} → '
                          '${_selectedTrain!.destination!.nameFor(lang)}'
                      : '',
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_activeReport == null)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _sharing ? null : _share,
                  icon: _sharing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.share_location),
                  label: Text(strings.get('im_inside_train')),
                ),
              )
            else
              Card(
                color: Colors.green.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.get('sharing_active'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (_secondsRemaining != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          _formatRemaining(strings, _secondsRemaining!),
                        ),
                      ],
                      if (_gpsAccuracyM != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          strings.get('gps_accuracy', {
                            'value': _gpsAccuracyM!.toStringAsFixed(0),
                          }),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        strings.get('sharing_anonymous_note'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _stopSharing,
                          icon: const Icon(Icons.stop),
                          label: Text(strings.get('stop_sharing')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}
