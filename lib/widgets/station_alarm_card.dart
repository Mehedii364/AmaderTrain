import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/station.dart';
import '../providers/app_state.dart';
import '../services/station_alarm_service.dart';

/// GPS station-alarm card (feature B, v2.0.9).
///
/// Lets the user pick a destination station from [stations] (for
/// example a train's stops on the journey screen, or all stations in
/// settings), choose a 2 km / 5 km alert radius, and start/stop
/// monitoring. While monitoring it shows the live straight-line
/// distance and the honest background behaviour note.
///
/// Stations without verified coordinates are listed but clearly
/// marked, and the start button stays disabled for them — the alarm
/// never guesses a position.
class StationAlarmCard extends StatefulWidget {
  const StationAlarmCard({
    super.key,
    required this.stations,
    this.trainSlug,
  });

  /// Stations the user can choose as destination.
  final List<Station> stations;

  /// Optional train this alarm belongs to (notification tap opens
  /// this train).
  final String? trainSlug;

  @override
  State<StationAlarmCard> createState() => _StationAlarmCardState();
}

class _StationAlarmCardState extends State<StationAlarmCard> {
  String? _selectedSlug;
  double _radiusKm = 2;

  @override
  void initState() {
    super.initState();
    final config = context.read<StationAlarmService>().config;
    if (config != null) {
      _selectedSlug = config.stationSlug;
      _radiusKm = config.radiusKm;
    } else if (widget.stations.isNotEmpty) {
      // Prefer the first station that can actually be alarmed.
      final usable = widget.stations.where((s) => s.hasCoordinates);
      _selectedSlug =
          (usable.isNotEmpty ? usable.first : widget.stations.first).slug;
    }
  }

  Station? get _selectedStation {
    for (final station in widget.stations) {
      if (station.slug == _selectedSlug) return station;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final service = context.watch<StationAlarmService>();
    final theme = Theme.of(context);

    final selected = _selectedStation;
    final monitoring = service.isMonitoring;
    final effectiveRadius = service.config?.radiusKm ?? _radiusKm;
    final canStart =
        selected != null && selected.hasCoordinates && !monitoring;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  monitoring
                      ? Icons.notifications_active
                      : Icons.alarm,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('station_alarm_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('station_alarm_subtitle'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (widget.stations.isEmpty)
              Text(strings.get('station_alarm_no_stations'))
            else ...[
              DropdownButtonFormField<String>(
                value: selected?.slug,
                decoration: InputDecoration(
                  labelText: strings.get('station_alarm_destination'),
                  border: const OutlineInputBorder(),
                ),
                items: widget.stations
                    .map(
                      (station) => DropdownMenuItem<String>(
                        value: station.slug,
                        child: Text(
                          station.hasCoordinates
                              ? station.nameFor(lang)
                              : '${station.nameFor(lang)} · '
                                  '${strings.get('station_alarm_no_coordinates_short')}',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: monitoring
                    ? null
                    : (value) => setState(() => _selectedSlug = value),
              ),
              const SizedBox(height: 12),
              Text(
                strings.get('station_alarm_radius'),
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [2.0, 5.0].map((km) {
                  return ChoiceChip(
                    label: Text(
                      '${km.toStringAsFixed(0)} ${strings.get('km')}',
                    ),
                    selected: effectiveRadius == km,
                    onSelected: (_) async {
                      setState(() => _radiusKm = km);
                      if (monitoring) {
                        await service.updateRadius(km);
                      }
                    },
                  );
                }).toList(),
              ),
              if (selected != null && !selected.hasCoordinates) ...[
                const SizedBox(height: 12),
                _InfoBox(
                  icon: Icons.location_off,
                  text: strings.get('station_alarm_no_coordinates'),
                ),
              ],
              const SizedBox(height: 12),
              _statusArea(context, service),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (monitoring)
                    FilledButton.tonalIcon(
                      onPressed: () => service.stop(),
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: Text(strings.get('station_alarm_stop')),
                    )
                  else
                    FilledButton.icon(
                      onPressed: canStart
                          ? () => service.start(
                                // canStart is true only when selected
                                // is non-null with verified coordinates.
                                station: selected!,
                                radiusKm: _radiusKm,
                                trainSlug: widget.trainSlug,
                              )
                          : null,
                      icon: const Icon(Icons.play_arrow),
                      label: Text(strings.get('station_alarm_start')),
                    ),
                  if (service.status == StationAlarmStatus.triggered) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: service.dismissTriggered,
                      child: Text(strings.get('station_alarm_dismiss')),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                strings.get('station_alarm_background_note'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusArea(
    BuildContext context,
    StationAlarmService service,
  ) {
    final appState = context.read<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final theme = Theme.of(context);
    final config = service.config;

    switch (service.status) {
      case StationAlarmStatus.monitoring:
        final distance = service.currentDistanceKm;
        final stationName = config?.nameFor(lang) ?? '';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _InfoBox(
              icon: Icons.my_location,
              text: distance == null
                  ? strings.get('station_alarm_waiting_gps')
                  : strings.get('station_alarm_distance', {
                      'station': stationName,
                      'distance': formatStationDistance(distance, strings),
                    }),
            ),
            if (!service.notificationPermissionGranted) ...[
              const SizedBox(height: 8),
              _InfoBox(
                icon: Icons.notifications_off,
                text: strings.get('station_alarm_notif_off'),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: service.openAppSettings,
                child: Text(strings.get('open_settings')),
              ),
            ],
          ],
        );
      case StationAlarmStatus.triggered:
        return _InfoBox(
          icon: Icons.notifications_active,
          text: strings.get('station_alarm_triggered', {
            'station': config?.nameFor(lang) ?? '',
          }),
          highlighted: true,
        );
      case StationAlarmStatus.permissionDenied:
        return _InfoBox(
          icon: Icons.location_off,
          text: strings.get('station_alarm_permission_denied'),
        );
      case StationAlarmStatus.permissionDeniedForever:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _InfoBox(
              icon: Icons.location_off,
              text: strings.get('station_alarm_permission_denied_forever'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: service.openAppSettings,
              child: Text(strings.get('open_settings')),
            ),
          ],
        );
      case StationAlarmStatus.locationServiceOff:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _InfoBox(
              icon: Icons.gps_off,
              text: strings.get('station_alarm_location_off'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: service.openLocationSettings,
              child: Text(strings.get('open_location_settings')),
            ),
          ],
        );
      case StationAlarmStatus.missingCoordinates:
        return _InfoBox(
          icon: Icons.location_off,
          text: strings.get('station_alarm_no_coordinates'),
        );
      case StationAlarmStatus.error:
        return _InfoBox(
          icon: Icons.error_outline,
          text: strings.get('station_alarm_error'),
        );
      case StationAlarmStatus.idle:
        if (config != null) {
          return Text(
            strings.get('station_alarm_last_destination', {
              'station': config.nameFor(lang),
              'distance':
                  '${config.radiusKm.toStringAsFixed(0)} ${strings.get('km')}',
            }),
            style: theme.textTheme.bodySmall,
          );
        }
        return Text(
          strings.get('station_alarm_select_destination'),
          style: theme.textTheme.bodySmall,
        );
    }
  }
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({
    required this.icon,
    required this.text,
    this.highlighted = false,
  });

  final IconData icon;
  final String text;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlighted
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
