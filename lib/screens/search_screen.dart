import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/station.dart';
import '../models/train.dart';
import '../l10n/app_strings.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/history_service.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/train_card.dart';

enum _SearchMode { trains, stations }

/// Search trains by name/number (Bangla + English) with optional from/to
/// station filters, or search stations.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _queryController = TextEditingController();
  final _fromController = TextEditingController();
  final _toController = TextEditingController();
  _SearchMode _mode = _SearchMode.trains;
  Future<List<TrainSummary>>? _trainResults;
  Future<List<Station>>? _stationResults;

  @override
  void dispose() {
    _queryController.dispose();
    _fromController.dispose();
    _toController.dispose();
    super.dispose();
  }

  void _runSearch() {
    final api = context.read<ApiService>();
    final query = _queryController.text.trim();
    final from = _fromController.text.trim();
    final to = _toController.text.trim();
    // Record the search so it appears in History.
    if (query.isNotEmpty || from.isNotEmpty || to.isNotEmpty) {
      unawaited(
        context.read<HistoryService>().recordSearch(
              query: query.isEmpty ? null : query,
              fromStation: from.isEmpty ? null : from,
              toStation: to.isEmpty ? null : to,
            ),
      );
    }
    setState(() {
      if (_mode == _SearchMode.trains) {
        _stationResults = null;
        _trainResults = api
            .searchTrains(
              q: query.isEmpty ? null : query,
              from: _fromController.text.trim().isEmpty
                  ? null
                  : _fromController.text.trim(),
              to: _toController.text.trim().isEmpty
                  ? null
                  : _toController.text.trim(),
            )
            .then((page) => page.items);
      } else {
        _trainResults = null;
        _stationResults = api
            .searchStations(q: query.isEmpty ? null : query)
            .then((page) => page.items);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('search_trains'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    ChoiceChip(
                      label: Text(strings.get('trains')),
                      selected: _mode == _SearchMode.trains,
                      onSelected: (_) =>
                          setState(() => _mode = _SearchMode.trains),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text(strings.get('stations')),
                      selected: _mode == _SearchMode.stations,
                      onSelected: (_) =>
                          setState(() => _mode = _SearchMode.stations),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _queryController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _runSearch(),
                  decoration: InputDecoration(
                    hintText: strings.get('search_hint'),
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (_mode == _SearchMode.trains) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _fromController,
                          decoration: InputDecoration(
                            hintText: strings.get('from_station'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _toController,
                          decoration: InputDecoration(
                            hintText: strings.get('to_station'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _runSearch,
                    icon: const Icon(Icons.search),
                    label: Text(strings.get('search')),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _buildResults(context, strings, lang)),
        ],
      ),
    );
  }

  Widget _buildResults(BuildContext context, AppStrings strings, String lang) {
    if (_mode == _SearchMode.trains) {
      final future = _trainResults;
      if (future == null) {
        return EmptyState(
          icon: Icons.train,
          title: strings.get('search_trains'),
          message: strings.get('home_search_prompt'),
        );
      }
      return FutureBuilder<List<TrainSummary>>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorView(
              message: _errorMessage(snapshot.error, strings),
              onRetry: _runSearch,
            );
          }
          final trains = snapshot.data ?? [];
          if (trains.isEmpty) {
            return EmptyState(
              icon: Icons.search_off,
              title: strings.get('no_results'),
              message: strings.get('no_results_detail'),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            itemCount: trains.length,
            itemBuilder: (context, index) => TrainCard(
              train: trains[index],
              onTap: () => Navigator.pushNamed(
                context,
                '/train',
                arguments: trains[index].slug,
              ),
            ),
          );
        },
      );
    }

    final future = _stationResults;
    if (future == null) {
      return EmptyState(
        icon: Icons.location_on,
        title: strings.get('search_stations'),
        message: strings.get('home_search_prompt'),
      );
    }
    return FutureBuilder<List<Station>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ErrorView(
            message: _errorMessage(snapshot.error, strings),
            onRetry: _runSearch,
          );
        }
        final stations = snapshot.data ?? [];
        if (stations.isEmpty) {
          return EmptyState(
            icon: Icons.search_off,
            title: strings.get('no_stations'),
            message: strings.get('no_results_detail'),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          itemCount: stations.length,
          itemBuilder: (context, index) {
            final station = stations[index];
            return Card(
              child: ListTile(
                leading: const Icon(Icons.location_on),
                title: Text(station.nameFor(lang)),
                subtitle: station.code != null
                    ? Text(station.code!)
                    : null,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pushNamed(
                  context,
                  '/station-board',
                  arguments: station.slug,
                ),
              ),
            );
          },
        );
      },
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
