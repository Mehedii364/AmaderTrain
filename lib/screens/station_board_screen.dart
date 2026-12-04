import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/coach_formation.dart';
import '../models/station_guide.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../services/api_service.dart';
import '../widgets/coach_strip.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/platform_diagram.dart';
import '../widgets/station_facilities_card.dart';
import '../widgets/live_widgets.dart';
import '../widgets/station_guide_card.dart';

/// Station board: trains due at a station in the next hour.
///
/// Platform is shown as "Platform unknown" unless the official source
/// gives it — never a guessed number.
class StationBoardScreen extends StatefulWidget {
  const StationBoardScreen({super.key, required this.slug});

  final String slug;

  @override
  State<StationBoardScreen> createState() => _StationBoardScreenState();
}

class _StationBoardScreenState extends State<StationBoardScreen> {
  late Future<StationBoard> _future;

  @override
  void initState() {
    super.initState();
    _future = context.read<ApiService>().getStationBoard(widget.slug);
  }

  void _reload() {
    setState(() {
      _future = context.read<ApiService>().getStationBoard(widget.slug);
    });
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('station_board'))),
      body: FutureBuilder<StationBoard>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorView(
              message: _errorMessage(snapshot.error, strings),
              onRetry: _reload,
            );
          }
          final board = snapshot.data;
          if (board == null) {
            return EmptyState(
              icon: Icons.location_off,
              title: strings.get('no_results'),
              message: strings.get('no_results_detail'),
            );
          }
          return _buildBoard(context, board, strings, lang);
        },
      ),
    );
  }

  Widget _buildBoard(
    BuildContext context,
    StationBoard board,
    AppStrings strings,
    String lang,
  ) {
    final generated = board.generatedAt != null
        ? DateTime.tryParse(board.generatedAt!)
        : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        PhotoHeader(
          imageAsset: BrPhotos.forStation(board.station.slug),
          title: board.station.nameFor(lang),
          caption: strings.get('photo_symbolic_caption'),
          height: 170,
        ),
        const SizedBox(height: 12),
        if (board.station.statusStringKey != null) ...[
          const SizedBox(height: 4),
          Text(
            strings.get(board.station.statusStringKey!),
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: Colors.orange.shade800),
          ),
        ],
        if (generated != null) ...[
          const SizedBox(height: 4),
          Text(
            strings.get('last_updated',
                {'date': DateFormat.yMd(context.read<AppState>().language == 'bn' ? 'bn' : 'en_US').add_Hm().format(generated)}),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Colors.grey.shade700),
          ),
        ],
        if (board.note != null && board.note!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(board.note!),
        ],
        const SizedBox(height: 16),
        // Station guide: onward travel with estimated fares
        // (curated for major stations; generic elsewhere).
        StationGuideCard(
          guide: guideForStation(
            slug: board.station.slug,
            nameEn: board.station.nameEn,
          ),
        ),
        const SizedBox(height: 16),
        // Verified station facilities (sources cited in-card;
        // unknown categories stay "verification pending").
        StationFacilitiesCard(slug: board.station.slug),
        const SizedBox(height: 16),
        if (board.trainsDue.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.schedule_rounded,
                      color: AppColors.green700),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.get('station_today_summary', {
                        'count': context
                            .read<AppState>()
                            .formatNumber(board.trainsDue.length),
                        'first': board.trainsDue.first.departureTime ??
                            board.trainsDue.first.arrivalTime ??
                            '—',
                        'last': board.trainsDue.last.departureTime ??
                            board.trainsDue.last.arrivalTime ??
                            '—',
                      }),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          strings.get('trains_due'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (board.trainsDue.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 32),
            child: EmptyState(
              icon: Icons.train,
              title: strings.get('no_trains_due'),
              message: strings.get('no_trains_due_detail'),
            ),
          )
        else
          ...board.trainsDue.map((entry) => _entryTile(entry, strings, lang)),
      ],
    );
  }

  Widget _entryTile(BoardEntry entry, AppStrings strings, String lang) {
    final train = entry.train;
    final times = [
      if (entry.arrivalTime != null)
        '${strings.get('arrival')}: ${entry.arrivalTime}',
      if (entry.departureTime != null)
        '${strings.get('departure')}: ${entry.departureTime}',
    ].join('  ·  ');

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.train),
            title: Text('${train.nameFor(lang)} (${train.trainNumber})'),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (times.isNotEmpty)
                  Text(times)
                else
                  Text(strings.get('stop_time_unverified')),
                Text(
                  '${strings.get('platform')}: '
                  '${entry.platform ?? strings.platformUnknown}',
                ),
              ],
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pushNamed(
              context,
              '/train',
              arguments: train.slug,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.view_week_outlined, size: 18),
                label: Text(strings.get('platform_where_coach')),
                onPressed: () => _showCoachSheet(entry, strings, lang),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "বগি কোথায় দাঁড়াবে" — coach strip + platform diagram sheet
  /// for one train at this station (typical formation, labelled).
  void _showCoachSheet(BoardEntry entry, AppStrings strings, String lang) {
    final formation = formationForTrainType(entry.train.trainType);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        int? selected;
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${entry.train.nameFor(lang)} '
                      '(${entry.train.trainNumber})',
                      style: Theme.of(sheetContext).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    CoachPositionCard(
                      formation: formation,
                      strings: strings,
                      selectedIndex: selected,
                      onSelect: (index) =>
                          setSheetState(() => selected = index),
                    ),
                    const SizedBox(height: 12),
                    PlatformPositionCard(
                      formation: formation,
                      strings: strings,
                      selectedIndex: selected,
                      onSelect: (index) =>
                          setSheetState(() => selected = index),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _errorMessage(Object? error, AppStrings strings) =>
      localizedApiError(strings, error);
}
