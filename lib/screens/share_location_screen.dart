import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../l10n/app_strings.dart';
import '../models/points.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/history_service.dart';
import '../services/live_report_store.dart';
import '../services/passenger_gps_logic.dart';
import '../services/passenger_gps_service.dart';
import '../services/points_service.dart';
import '../widgets/error_view.dart';
import '../widgets/live_badge.dart';
import '../widgets/passenger_gps_badge.dart';

/// "আমি ট্রেনে আছি" — passenger GPS sharing session (Phase গ).
///
/// The session itself lives in [PassengerGpsService] (app-level),
/// so sharing continues while the user browses the live map or
/// train pages — it no longer dies with this screen. The rules:
///
/// * A consent sheet (what is shared, for how long, no history,
///   stop any time) is shown before EVERY session start. No
///   consent, no sharing. Location permission is requested only
///   after the agree tap.
/// * While sharing, a big red "শেয়ার বন্ধ করুন" button is on this
///   screen AND on the live map. Sharing also stops by itself
///   when the train reaches its destination.
/// * Sharing is anonymous: other passengers see the train's
///   position and speed, never who is sharing. No location
///   history is kept.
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
  bool _searching = false;
  bool _detecting = false;
  bool _starting = false;
  String? _error;
  bool _wasSharing = false;
  bool _autoStopBannerDismissed = false;
  PassengerGpsService? _session;

  @override
  void initState() {
    super.initState();
    final slug = widget.initialTrainSlug;
    if (slug != null && slug.isNotEmpty) {
      _loadTrain(slug);
    }
    try {
      _session = context.read<PassengerGpsService>();
    } on ProviderNotFoundException {
      _session = null;
    }
    _wasSharing = _session?.isSharing ?? false;
    _session?.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    _session?.removeListener(_onSessionChanged);
    _searchController.dispose();
    super.dispose();
  }

  /// Tells the user when sharing stopped by itself at the
  /// destination (manual stops show their own confirmation).
  void _onSessionChanged() {
    final session = _session;
    if (session == null) return;
    final sharing = session.isSharing;
    if (_wasSharing &&
        !sharing &&
        session.lastStopReason == PassengerGpsStopReason.destination &&
        mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.read<AppState>().strings.get('sharing_stopped_destination'),
          ),
        ),
      );
    }
    if (sharing) _autoStopBannerDismissed = false;
    _wasSharing = sharing;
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

  Future<void> _searchTrains() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final page = await context.read<ApiService>().searchTrains(q: query);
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

  /// "আমি কোন ট্রেনে আছি" — estimates the train from GPS +
  /// timetable and asks the passenger to confirm. Detection
  /// only fills the picker; sharing still needs the consent
  /// sheet and the share tap.
  Future<void> _detectTrain() async {
    final session = _session;
    if (session == null || _detecting) return;
    final strings = context.read<AppState>().strings;
    setState(() {
      _detecting = true;
      _error = null;
    });
    final candidates = await session.detectMyTrain();
    if (!mounted) return;
    setState(() => _detecting = false);
    if (candidates.isEmpty) {
      setState(() => _error = strings.get('detect_train_none'));
      return;
    }
    final picked = await _showCandidateSheet(candidates, strings);
    if (picked == null || !mounted) return;
    setState(() => _selectedTrain = picked);
  }

  Future<TrainSummary?> _showCandidateSheet(
    List<TrainCandidate> candidates,
    AppStrings strings,
  ) {
    final appState = context.read<AppState>();
    final lang = appState.language;
    return showModalBottomSheet<TrainSummary>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.get('detect_train_title'),
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const EstimatedBadge(),
                  const SizedBox(width: 8),
                  Expanded(child: Text(strings.get('detect_train_estimate_note'))),
                ],
              ),
              const SizedBox(height: 12),
              for (final candidate in candidates)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.train),
                    title: Text(
                      '${candidate.train.nameFor(lang)} '
                      '(${candidate.train.trainNumber})',
                    ),
                    subtitle: Text(
                      strings.get('detect_train_distance', {
                        'm': appState.formatNumber(
                          candidate.distanceToRouteM.round(),
                        ),
                      }),
                    ),
                    trailing: FilledButton(
                      onPressed: () =>
                          Navigator.pop(sheetContext, candidate.train),
                      child: Text(strings.get('detect_train_confirm')),
                    ),
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: Text(strings.get('cancel')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Consent sheet, shown before every session start. Returns
  /// true only on an explicit agree tap.
  Future<bool> _showConsentSheet(AppStrings strings) async {
    final agreed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.get('gps_consent_title'),
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(strings.get('gps_consent_detail')),
              const SizedBox(height: 16),
              _consentRow(Icons.location_on, strings.get('gps_consent_what')),
              _consentRow(Icons.route, strings.get('gps_consent_validation')),
              _consentRow(Icons.timer, strings.get('gps_consent_duration')),
              _consentRow(
                Icons.notifications_active,
                strings.get('gps_consent_background'),
              ),
              _consentRow(
                Icons.visibility_off,
                strings.get('gps_consent_no_history'),
              ),
              _consentRow(Icons.stop_circle, strings.get('gps_consent_stop')),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(sheetContext, true),
                  icon: const Icon(Icons.share_location),
                  label: Text(strings.get('gps_consent_agree')),
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(sheetContext, false),
                  child: Text(strings.get('cancel')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return agreed ?? false;
  }

  Widget _consentRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: const Color(0xFF1E8E3E)),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }

  Future<void> _startSharing() async {
    final train = _selectedTrain;
    if (train == null || _starting) return;
    final strings = context.read<AppState>().strings;
    final session = _session;
    if (session == null) {
      setState(() => _error = strings.get('share_failed'));
      return;
    }
    // Consent first — every session, no exceptions.
    final agreed = await _showConsentSheet(strings);
    if (!agreed || !mounted) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    final result = await session.startSession(train, strings: strings);
    if (!mounted) return;
    setState(() => _starting = false);
    if (result.ok) {
      // Points + trip history for the share (once per session).
      await context.read<PointsService>().award(
            PointType.shareLive,
            refId:
                'share:${train.slug}:${DateTime.now().year}-${DateTime.now().month}-${DateTime.now().day}',
          );
      if (!mounted) return;
      await context.read<HistoryService>().recordTrip(
            trainSlug: train.slug,
            trainNumber: train.trainNumber,
            trainNameEn: train.nameEn,
            trainNameBn: train.nameBn,
            sharedLive: true,
          );
      return;
    }
    final String message;
    if (result.apiError != null) {
      message = localizedApiError(strings, result.apiError!);
    } else if (result.errorKey == 'sharing_other_train') {
      message = strings.get('sharing_other_train', {
        'train': session.train?.nameFor(
              context.read<AppState>().language,
            ) ??
            '',
      });
    } else {
      message = strings.get(result.errorKey ?? 'share_failed');
    }
    setState(() => _error = message);
  }

  Future<void> _stopSharing() async {
    await _session?.stopSession();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.read<AppState>().strings.get('sharing_stopped_manual'),
        ),
      ),
    );
  }

  Widget _sessionCard(
    PassengerGpsService session,
    AppStrings strings,
    String lang,
  ) {
    final train = session.train!;
    final appState = context.read<AppState>();
    LiveReportStore? store;
    try {
      store = context.watch<LiveReportStore>();
    } on ProviderNotFoundException {
      store = null;
    }
    final tier = store?.tierFor(train.slug) ?? ReliabilityTier.singleReport;
    final sharerCount = store?.sharerCountFor(train.slug) ?? 1;
    final delay = session.delayMinutes;
    final nextStop = session.ownNextStop;
    return Card(
      color: Colors.green.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ReliabilityBadge(tier: tier),
                const SizedBox(width: 8),
                SharerCountText(
                  count: sharerCount,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              strings.get('sharing_session_active'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            const SizedBox(height: 4),
            Text('${train.nameFor(lang)} (${train.trainNumber})'),
            const SizedBox(height: 4),
            Text(
              strings.get('gps_last_update', {
                'age': gpsAgeLabel(
                  strings,
                  appState.formatNumber,
                  session.lastPublishedAt,
                  DateTime.now(),
                ),
              }),
            ),
            if (session.isOffline) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.cloud_off, size: 18, color: Color(0xFFEF6C00)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.get('sharing_offline'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              if (session.hasQueuedFix) ...[
                const SizedBox(height: 2),
                Text(
                  strings.get('sharing_queued'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
            if (session.lastRejectReason != null &&
                session.lastRejectReason != GpsRejectReason.routeUnknown) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber,
                    size: 18,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _rejectReasonText(session.lastRejectReason!, strings),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (session.lastRejectReason == GpsRejectReason.routeUnknown) ...[
              const SizedBox(height: 4),
              Text(
                strings.get('gps_route_unknown'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (nextStop != null) ...[
              const SizedBox(height: 4),
              Text(
                '${strings.get('next_stop')}: '
                '${nextStop.station.nameFor(lang)}'
                '${session.ownKmToNextStop != null ? ' • ${appState.formatNumber(session.ownKmToNextStop!.round())} ${strings.get('km')}' : ''}',
              ),
            ],
            if (delay != null) ...[
              const SizedBox(height: 4),
              Text(
                '${_delayText(delay, strings, appState.formatNumber)} '
                '(${strings.get('eta_uncertainty', {
                  'n': appState.formatNumber(session.etaUncertainty),
                })})',
              ),
            ],
            if (session.lastSpeedKmh != null) ...[
              const SizedBox(height: 4),
              Text(
                '${strings.get('speed')}: '
                '${appState.formatNumber(session.lastSpeedKmh!.round())} '
                '${strings.get('kmh')}',
              ),
            ],
            if (session.lastAccuracyM != null) ...[
              const SizedBox(height: 4),
              Text(
                strings.get('gps_accuracy', {
                  'value': appState.formatNumber(
                    session.lastAccuracyM!.round(),
                  ),
                }),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 4),
            Text(
              strings.get('sharing_auto_stop_note', {
                'n': appState.formatNumber(
                  AppConfig.passengerGpsInterval.inSeconds,
                ),
              }),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('sharing_background_note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('sharing_anonymous_note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFC62828),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: _stopSharing,
                icon: const Icon(Icons.stop),
                label: Text(
                  strings.get('stop_sharing'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _rejectReasonText(GpsRejectReason reason, AppStrings strings) =>
      switch (reason) {
        GpsRejectReason.offRoute =>
          '${strings.get('gps_route_mismatch')} ${strings.get('gps_route_mismatch_hint')}',
        GpsRejectReason.teleport ||
        GpsRejectReason.wrongDirection =>
          strings.get('gps_position_jump'),
        GpsRejectReason.implausibleSpeed =>
          strings.get('gps_speed_implausible'),
        GpsRejectReason.routeUnknown => strings.get('gps_route_unknown'),
      };

  String _delayText(
    int delay,
    AppStrings strings,
    String Function(int) formatNumber,
  ) {
    if (delay > 0) {
      return strings.get('delay_from_gps', {'n': formatNumber(delay)});
    }
    if (delay < 0) {
      return strings.get('early_from_gps', {'n': formatNumber(-delay)});
    }
    return strings.get('on_time_from_gps');
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    // Watch so the session card refreshes on every publish;
    // tolerate a missing provider (widget tests).
    PassengerGpsService? session;
    try {
      session = context.watch<PassengerGpsService>();
    } on ProviderNotFoundException {
      session = _session;
    }
    final sharingOther = session != null &&
        session.isSharing &&
        _selectedTrain != null &&
        session.train!.slug != _selectedTrain!.slug;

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
          if (session != null && session.isSharing) ...[
            const SizedBox(height: 16),
            _sessionCard(session, strings, lang),
          ],
          if (session != null &&
              session.autoStoppedAtDestination &&
              !_autoStopBannerDismissed) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF2E7D32)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.check_circle,
                      size: 20, color: Color(0xFF2E7D32)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.get('gps_auto_stopped_banner'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: strings.get('close'),
                    onPressed: () =>
                        setState(() => _autoStopBannerDismissed = true),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (!(session?.isSharing ?? false))
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _detecting ? null : _detectTrain,
                icon: _detecting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location),
                label: Text(strings.get('detect_train_button')),
              ),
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
            if (sharingOther)
              Text(
                strings.get('sharing_other_train', {
                  'train': session!.train!.nameFor(lang),
                }),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else if (!(session?.isSharing ?? false))
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _starting ? null : _startSharing,
                  icon: _starting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.share_location),
                  label: Text(strings.get('im_inside_train')),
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
