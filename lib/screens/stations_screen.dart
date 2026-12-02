import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/station.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';

/// Station list with search. Tapping a station opens its board.
class StationsScreen extends StatefulWidget {
  const StationsScreen({super.key});

  @override
  State<StationsScreen> createState() => _StationsScreenState();
}

class _StationsScreenState extends State<StationsScreen> {
  final _queryController = TextEditingController();
  late Future<List<Station>> _future;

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
            child: TextField(
              controller: _queryController,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _reload(),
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
                final stations = snapshot.data ?? [];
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
                    final subtitleParts = [
                      if (station.code != null) station.code!,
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

  String _errorMessage(Object? error, AppStrings strings) {
    if (error is ApiException) {
      if (error.code == 'NETWORK_ERROR') return strings.errorNetwork;
      return error.message;
    }
    return strings.errorGeneric;
  }
}
