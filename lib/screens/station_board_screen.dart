import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';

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
        Text(
          board.station.nameFor(lang),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        if (generated != null) ...[
          const SizedBox(height: 4),
          Text(
            strings.get('last_updated',
                {'date': DateFormat.yMd().add_Hm().format(generated)}),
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
      child: ListTile(
        leading: const Icon(Icons.train),
        title: Text('${train.nameFor(lang)} (${train.trainNumber})'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (times.isNotEmpty) Text(times),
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
    );
  }

  String _errorMessage(Object? error, AppStrings strings) {
    if (error is ApiException) {
      if (error.code == 'NETWORK_ERROR') return strings.errorNetwork;
      return error.message;
    }
    return strings.errorGeneric;
  }
}
