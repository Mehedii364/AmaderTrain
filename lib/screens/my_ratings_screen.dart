import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/rating_service.dart';

/// My ratings — every journey rating this device gave, with the
/// option to remove one.
class MyRatingsScreen extends StatelessWidget {
  const MyRatingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final service = context.watch<RatingService>();
    final ratings = service.myRatings();

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('my_ratings'))),
      body: ratings.isEmpty
          ? Center(child: Text(strings.get('no_ratings')))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: ratings.length,
              itemBuilder: (context, index) {
                final rating = ratings[index];
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.star),
                    title: Text(rating.trainNumber),
                    subtitle: Text(
                      '${strings.get('rating_punctuality')}: ${rating.punctuality} · '
                      '${strings.get('rating_crowding')}: ${rating.crowding} · '
                      '${strings.get('rating_cleanliness')}: ${rating.cleanliness}',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete),
                      tooltip: strings.get('delete'),
                      onPressed: () =>
                          service.removeMyRating(rating.trainSlug),
                    ),
                    onTap: () => Navigator.pushNamed(
                      context,
                      '/train',
                      arguments: rating.trainSlug,
                    ),
                  ),
                );
              },
            ),
    );
  }
}
