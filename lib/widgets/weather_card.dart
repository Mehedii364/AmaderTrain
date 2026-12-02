import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/station.dart';
import '../providers/app_state.dart';
import '../services/weather_service.dart';

/// Destination weather card — "গন্তব্যের আবহাওয়া".
///
/// Open-Meteo reading for a station with verified coordinates.
/// Hidden gracefully when coordinates are missing or no reading is
/// available. Cached readings are labelled with their fetch time.
class WeatherCard extends StatefulWidget {
  const WeatherCard({super.key, required this.station});

  final Station station;

  @override
  State<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends State<WeatherCard> {
  Future<WeatherReading?>? _future;

  @override
  void initState() {
    super.initState();
    if (widget.station.hasCoordinates) {
      _future = context.read<WeatherService>().weatherFor(
            latitude: widget.station.lat!,
            longitude: widget.station.lng!,
          );
    }
  }

  IconData _iconFor(int code) {
    if (code == 0) return Icons.wb_sunny_outlined;
    if (code == 1 || code == 2) return Icons.wb_cloudy_outlined;
    if (code == 3) return Icons.cloud_outlined;
    if (code == 45 || code == 48) return Icons.foggy;
    if (code >= 95) return Icons.thunderstorm_outlined;
    if (code >= 51) return Icons.umbrella_outlined;
    return Icons.cloud_outlined;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.station.hasCoordinates) return const SizedBox.shrink();
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final theme = Theme.of(context);

    return FutureBuilder<WeatherReading?>(
      future: _future,
      builder: (context, snapshot) {
        final reading = snapshot.data;
        if (reading == null) return const SizedBox.shrink();
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.thermostat_outlined,
                        color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.get('weather_title', {
                          'station': widget.station.nameFor(lang),
                        }),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(_iconFor(reading.weatherCode), size: 40),
                    const SizedBox(width: 12),
                    Text(
                      '${appState.formatNumber(reading.temperatureC.round())}°C',
                      style: theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(strings.get(reading.conditionKey)),
                          if (reading.rainChancePercent != null)
                            Text(
                              strings.get('weather_rain_chance', {
                                'percent': appState.formatNumber(
                                  reading.rainChancePercent!,
                                ),
                              }),
                              style: theme.textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  strings.get('weather_source', {
                    'date': appState.formatTimeOfDay(reading.fetchedAt),
                  }),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
