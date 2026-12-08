import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/live_report.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/live_trains_service.dart';
import '../services/local_data_service.dart';

/// Home live-stats card: "লাইভ এখন", "সময়মতো", "বিলম্বিত".
///
/// All three numbers are COMPUTED from real data — never hard-coded:
/// - লাইভ এখন: trains with an active passenger GPS report.
/// - সময়মতো / বিলম্বিত: among those live trains, the ones whose
///   delay could be computed (live speed + stop distances in the
///   timetable). Delay is unknown for estimate-only trains, so they
///   count in neither column; the note under the card says so.
/// When no live report exists, all three are 0 with a short note.
class LiveStatsCard extends StatefulWidget {
  const LiveStatsCard({super.key});

  @override
  State<LiveStatsCard> createState() => _LiveStatsCardState();
}

class _LiveStatsCardState extends State<LiveStatsCard> {
  List<LiveTrainRow> _rows = [];
  bool _loading = true;
  bool _liveFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final local = context.read<LocalDataService>();
    final api = context.read<ApiService>();
    try {
      final running = await local.trainsRunningNow();
      List<LiveReport> reports = [];
      try {
        reports = await api.getAllLive();
      } on ApiException {
        _liveFailed = true;
      }
      if (!mounted) return;
      setState(() {
        _rows = buildLiveTrainRows(
          running: running,
          reports: reports,
          now: DateTime.now(),
          geometry: local.trackGeometry,
        );
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final live = _rows.where((r) => r.isLive).toList();
    final onTime = live.where((r) => r.isOnTime).length;
    final late = live.where((r) => r.isLate).length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings.get('live_stats_title'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh, size: 20),
                  tooltip: strings.get('refresh'),
                  onPressed: () {
                    setState(() {
                      _loading = true;
                      _liveFailed = false;
                    });
                    _load();
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else
              Row(
                children: [
                  Expanded(
                    child: _stat(
                      context,
                      strings.get('live_now'),
                      '${live.length}',
                      Colors.red.shade700,
                    ),
                  ),
                  Expanded(
                    child: _stat(
                      context,
                      strings.get('on_time'),
                      '$onTime',
                      Colors.green.shade700,
                    ),
                  ),
                  Expanded(
                    child: _stat(
                      context,
                      strings.get('delayed'),
                      '$late',
                      Colors.orange.shade800,
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            Text(
              _liveFailed
                  ? strings.get('live_stats_offline_note')
                  : live.isEmpty
                      ? strings.get('live_stats_empty_note')
                      : strings.get('live_stats_note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(
    BuildContext context,
    String label,
    String value,
    Color color,
  ) {
    return Column(
      children: [
        Text(
          value,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
              ),
        ),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
