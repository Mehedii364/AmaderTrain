import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/station.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/local_data_service.dart';
import '../services/station_zone.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';

/// Station list with spelling-tolerant search and a Bangladesh
/// Railway East/West zone filter. Tapping a station opens its
/// board.
class StationsScreen extends StatefulWidget {
  const StationsScreen({super.key});

  @override
  State<StationsScreen> createState() => _StationsScreenState();
}

class _StationsScreenState extends State<StationsScreen> {
  final _queryController = TextEditingController();
  late Future<List<Station>> _future;

  /// Selected zone filter; null shows every station.
  StationZone? _zoneFilter;

  @override
  void initState() {
    super.initState();
    _future = _load(null);
  }

  Future<List<Station>> _load(String? query) {
    return context
        .read<ApiService>()
        .searchStations(q: query)
        .then((page) => page.items);
  }

  void _reload() {
    setState(() {
      final query = _queryController.text.trim();
      _future = _load(query.isEmpty ? null : query);
    });
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('stations'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _queryController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _reload(),
                  onChanged: (_) => _reload(),
                  decoration: InputDecoration(
                    hintText: strings.get('search_stations'),
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.search),
                      onPressed: _reload,
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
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
                Text(
                  strings.get('zone_basis_note'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Station>>(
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
                final local = context.read<LocalDataService>();
                final all = snapshot.data ?? [];
                final stations = _zoneFilter == null
                    ? all
                    : all
                        .where((s) => local.zoneOf(s) == _zoneFilter)
                        .toList();
                if (stations.isEmpty) {
                  return EmptyState(
                    icon: Icons.location_off,
                    title: strings.get('no_stations'),
                    message: strings.get('no_results_detail'),
                  );
                }
                return ListView.builder(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
                      if (station.statusStringKey != null)
                        strings.get(station.statusStringKey!),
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
            ),
          ),
        ],
      ),
    );
  }

  String _errorMessage(Object? error, AppStrings strings) =>
      localizedApiError(strings, error);
}
