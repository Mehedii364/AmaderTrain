import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../models/station.dart';
import '../models/train.dart';
import '../l10n/app_strings.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/history_service.dart';
import '../services/local_data_service.dart';
import '../services/station_zone.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/train_card.dart';

enum _SearchMode { trains, stations }

/// Search trains by name/number (Bangla + English) with optional from/to
/// station filters, or search stations.
///
/// Voice search (ভয়েসে ট্রেন খোঁজা): the microphone button listens
/// in Bangla (bn-BD, falling back to bn-IN then the device default)
/// and fills the query. When speech recognition is unavailable or
/// permission is denied, a clear fallback message is shown — the
/// feature is optional and crash-safe.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.autoVoice = false});

  /// When true (opened from the home microphone), voice listening
  /// starts automatically.
  final bool autoVoice;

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

  /// Zone filter for station results; null shows every station.
  StationZone? _zoneFilter;

  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _speechReady = false;
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoVoice) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_startVoiceSearch());
      });
    }
  }

  @override
  void dispose() {
    unawaited(_speech.stop());
    _queryController.dispose();
    _fromController.dispose();
    _toController.dispose();
    super.dispose();
  }

  void _showVoiceMessage(String key) {
    if (!mounted) return;
    final strings = context.read<AppState>().strings;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.get(key))),
    );
  }

  Future<void> _startVoiceSearch() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    try {
      if (!_speechReady) {
        _speechReady = await _speech.initialize(
          onStatus: (status) {
            if ((status == 'done' || status == 'notListening') &&
                mounted) {
              setState(() => _listening = false);
            }
          },
          onError: (_) {
            if (mounted) setState(() => _listening = false);
          },
        );
      }
      if (!_speechReady) {
        _showVoiceMessage('voice_unavailable');
        return;
      }
      if (!await _speech.hasPermission) {
        _showVoiceMessage('voice_denied');
        return;
      }
      // Prefer Bangla (Bangladesh), then Bangla (India), then default.
      String? localeId;
      final locales = await _speech.locales();
      for (final preferred in const ['bn_BD', 'bn_IN', 'bn']) {
        for (final locale in locales) {
          if (locale.localeId == preferred ||
              locale.localeId.startsWith('${preferred}_')) {
            localeId = locale.localeId;
            break;
          }
        }
        if (localeId != null) break;
      }
      if (!mounted) return;
      setState(() => _listening = true);
      await _speech.listen(
        localeId: localeId,
        listenOptions: stt.SpeechListenOptions(
          listenMode: stt.ListenMode.search,
          partialResults: true,
        ),
        onResult: (result) {
          if (!mounted) return;
          _queryController.text = result.recognizedWords;
          _queryController.selection = TextSelection.fromPosition(
            TextPosition(offset: _queryController.text.length),
          );
          if (result.finalResult) {
            setState(() => _listening = false);
            _runSearch();
          }
        },
      );
    } catch (_) {
      if (mounted) setState(() => _listening = false);
      _showVoiceMessage('voice_unavailable');
    }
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
              query: query,
              from: from.isEmpty ? null : from,
              to: to.isEmpty ? null : to,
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
                      onSelected: (_) {
                        setState(() => _mode = _SearchMode.stations);
                        // Show the full station list (zone-filtered)
                        // without waiting for a manual search tap.
                        if (_stationResults == null) _runSearch();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _queryController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _runSearch(),
                  decoration: InputDecoration(
                    hintText: _listening
                        ? strings.get('voice_listening')
                        : strings.get('search_hint'),
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _listening ? Icons.mic : Icons.mic_none_outlined,
                        color: _listening
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                      tooltip: strings.get('voice_search'),
                      onPressed: () => unawaited(_startVoiceSearch()),
                    ),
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
                      IconButton.filledTonal(
                        icon: const Icon(Icons.swap_horiz),
                        tooltip: strings.get('swap_stations'),
                        onPressed: () {
                          final from = _fromController.text;
                          _fromController.text = _toController.text;
                          _toController.text = from;
                          _fromController.selection =
                              TextSelection.fromPosition(
                            TextPosition(
                              offset: _fromController.text.length,
                            ),
                          );
                          _toController.selection =
                              TextSelection.fromPosition(
                            TextPosition(offset: _toController.text.length),
                          );
                        },
                      ),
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
                if (_mode == _SearchMode.stations) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text(strings.get('zone_all')),
                        selected: _zoneFilter == null,
                        onSelected: (_) =>
                            setState(() => _zoneFilter = null),
                      ),
                      ChoiceChip(
                        label: Text(strings.get('zone_east')),
                        selected: _zoneFilter == StationZone.east,
                        onSelected: (_) =>
                            setState(() => _zoneFilter = StationZone.east),
                      ),
                      ChoiceChip(
                        label: Text(strings.get('zone_west')),
                        selected: _zoneFilter == StationZone.west,
                        onSelected: (_) =>
                            setState(() => _zoneFilter = StationZone.west),
                      ),
                      ChoiceChip(
                        label: Text(strings.get('zone_unknown')),
                        selected: _zoneFilter == StationZone.unknown,
                        onSelected: (_) =>
                            setState(() => _zoneFilter = StationZone.unknown),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      strings.get('zone_basis_note'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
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
        final local = context.read<LocalDataService>();
        final all = snapshot.data ?? [];
        final stations = _zoneFilter == null
            ? all
            : all.where((s) => local.zoneOf(s) == _zoneFilter).toList();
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
            final district = local.districtOf(station, lang);
            final zone = local.zoneOf(station);
            final subtitleParts = [
              if (station.code != null)
                strings.get('station_code', {'code': station.code!}),
              if (district != null && district.isNotEmpty)
                '${strings.get('district')}: $district',
              if (zone != StationZone.unknown)
                strings.get(
                  zone == StationZone.east ? 'zone_east' : 'zone_west',
                ),
            ];
            return Card(
              child: ListTile(
                leading: const Icon(Icons.location_on),
                title: Text(station.nameFor(lang)),
                subtitle: subtitleParts.isEmpty
                    ? null
                    : Text(subtitleParts.join('  ·  ')),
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

  String _errorMessage(Object? error, AppStrings strings) =>
      localizedApiError(strings, error);
}
