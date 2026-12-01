import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/favourites_service.dart';

/// Favourites — saved trains + stations.
class FavouritesScreen extends StatelessWidget {
  const FavouritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final favourites = context.watch<FavouritesService>();
    final api = context.read<ApiService>();

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('favourites'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            strings.get('favourite_trains'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (favourites.trainSlugs.isEmpty)
            Text(strings.get('no_favourites'))
          else
            FutureBuilder(
              future: api.searchTrains(page: 1, perPage: 100),
              builder: (context, snapshot) {
                final trains = (snapshot.data?.items ?? [])
                    .where((t) => favourites.isTrainFavourite(t.slug))
                    .toList();
                if (trains.isEmpty) {
                  return Text(strings.get('no_favourites'));
                }
                return Column(
                  children: trains
                      .map(
                        (train) => Card(
                          child: ListTile(
                            leading: const Icon(Icons.train),
                            title: Text(train.nameFor(lang)),
                            subtitle: Text(train.trainNumber),
                            trailing: IconButton(
                              icon: const Icon(Icons.favorite),
                              color: Colors.red,
                              onPressed: () =>
                                  favourites.toggleTrain(train.slug),
                            ),
                            onTap: () => Navigator.pushNamed(
                              context,
                              '/train',
                              arguments: train.slug,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                );
              },
            ),
          const SizedBox(height: 24),
          Text(
            strings.get('favourite_stations'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (favourites.stationSlugs.isEmpty)
            Text(strings.get('no_favourites'))
          else
            FutureBuilder(
              future: api.searchStations(page: 1, perPage: 100),
              builder: (context, snapshot) {
                final stations = (snapshot.data?.items ?? [])
                    .where((s) => favourites.isStationFavourite(s.slug))
                    .toList();
                if (stations.isEmpty) {
                  return Text(strings.get('no_favourites'));
                }
                return Column(
                  children: stations
                      .map(
                        (station) => Card(
                          child: ListTile(
                            leading: const Icon(Icons.train),
                            title: Text(station.nameFor(lang)),
                            trailing: IconButton(
                              icon: const Icon(Icons.favorite),
                              color: Colors.red,
                              onPressed: () =>
                                  favourites.toggleStation(station.slug),
                            ),
                            onTap: () => Navigator.pushNamed(
                              context,
                              '/station',
                              arguments: station.slug,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                );
              },
            ),
          const SizedBox(height: 16),
          Text(
            strings.get('no_favourites_detail'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
