import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/journey.dart';
import '../models/station.dart';
import '../providers/app_state.dart';
import '../services/local_data_service.dart';
import '../services/location_service.dart';

/// Nearest-station card for the home screen.
///
/// Shows the station nearest to the user's GPS position — name,
/// distance (m when under 1 km, otherwise km) and station code — only
/// among the stations with VERIFIED coordinates. Location permission
/// is requested only when the user taps "খুঁজুন", never in the
/// background.
///
/// "পরিবর্তন" opens a searchable station picker; the picked station
/// is shown instead (labelled "ম্যানুয়াল") until the user resets it
/// with "GPS দিয়ে খুঁজুন". The manual choice is saved in
/// SharedPreferences (key `nearest_station_override`).
class NearestStationCard extends StatefulWidget {
  const NearestStationCard({super.key});

  @override
  State<NearestStationCard> createState() => _NearestStationCardState();
}

class _NearestStationCardState extends State<NearestStationCard> {
  Station? _station;
  double? _distanceKm;
  bool _manual = false;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadOverride();
  }

  Future<void> _loadOverride() async {
    final prefs = await SharedPreferences.getInstance();
    final slug = prefs.getString('nearest_station_override');
    if (slug == null || !mounted) return;
    final local = context.read<LocalDataService>();
    await local.ensureLoaded();
    final station = local.stationBySlug(slug);
    if (station != null && mounted) {
      setState(() {
        _station = station;
        _manual = true;
        _distanceKm = null;
      });
    }
  }

  Future<void> _findNearest() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final location = context.read<LocationService>();
    final allowed = await location.requestPermission();
    if (!mounted) return;
    if (!allowed) {
      setState(() {
        _loading = false;
        _error = 'location_permission_denied';
      });
      return;
    }
    final position = await location.currentPosition();
    if (!mounted) return;
    if (position == null) {
      setState(() {
        _loading = false;
        _error = 'location_unavailable';
      });
      return;
    }
    final local = context.read<LocalDataService>();
    await local.ensureLoaded();
    final stations = await local.searchStations();
    Station? nearest;
    double? nearestKm;
    for (final station in stations) {
      if (!station.hasCoordinates) continue;
      final km = haversineKm(
        position.latitude,
        position.longitude,
        station.lat!,
        station.lng!,
      );
      if (nearestKm == null || km < nearestKm) {
        nearestKm = km;
        nearest = station;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('nearest_station_override');
    if (!mounted) return;
    setState(() {
      _loading = false;
      _station = nearest;
      _distanceKm = nearestKm;
      _manual = false;
      _error = nearest == null ? 'nearest_station_none' : null;
    });
  }

  Future<void> _pickStation() async {
    final local = context.read<LocalDataService>();
    await local.ensureLoaded();
    final stations = await local.searchStations();
    if (!mounted) return;
    final picked = await showDialog<Station>(
      context: context,
      builder: (dialogContext) => _StationPickerDialog(
        stations:
            stations.where((s) => s.hasCoordinates).toList(),
      ),
    );
    if (picked == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('nearest_station_override', picked.slug);
    setState(() {
      _station = picked;
      _distanceKm = null;
      _manual = true;
      _error = null;
    });
  }

  String _distanceText(AppStrings strings) {
    if (_distanceKm == null) return '';
    if (_distanceKm! < 1) {
      return '${(_distanceKm! * 1000).toStringAsFixed(0)} ${strings.get('meters')}';
    }
    return '${_distanceKm!.toStringAsFixed(1)} ${strings.get('km')}';
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.near_me),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('nearest_station'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (_manual)
                  Chip(
                    label: Text(strings.get('manual')),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_station == null)
              Text(strings.get('nearest_station_prompt'))
            else
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.train),
                title: Text(_station!.nameFor(lang)),
                subtitle: Text(
                  [
                    if (_station!.code != null && _station!.code!.isNotEmpty)
                      '${strings.get('station_code')}: ${_station!.code}',
                    if (_distanceKm != null) _distanceText(strings),
                  ].join('  ·  '),
                ),
                trailing: TextButton(
                  onPressed: _pickStation,
                  child: Text(strings.get('change')),
                ),
                onTap: () => Navigator.pushNamed(
                  context,
                  '/station-board',
                  arguments: _station!.slug,
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 4),
              Text(
                strings.get(_error!),
                style: TextStyle(color: Colors.red.shade700),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _loading ? null : _findNearest,
                    icon: const Icon(Icons.my_location),
                    label: Text(
                      _manual
                          ? strings.get('find_by_gps')
                          : strings.get('find_nearest'),
                    ),
                  ),
                ),
                if (_station != null && !_manual) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _pickStation,
                    child: Text(strings.get('change')),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Searchable station picker dialog (verified-coordinate stations
/// only, so the distance shown is always real).
class _StationPickerDialog extends StatefulWidget {
  const _StationPickerDialog({required this.stations});

  final List<Station> stations;

  @override
  State<_StationPickerDialog> createState() => _StationPickerDialogState();
}

class _StationPickerDialogState extends State<_StationPickerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final query = _query.trim().toLowerCase();
    final filtered = query.isEmpty
        ? widget.stations
        : widget.stations.where((s) {
            return s.nameEn.toLowerCase().contains(query) ||
                s.nameBn.contains(_query.trim()) ||
                (s.code ?? '').toLowerCase().contains(query);
          }).toList();

    return AlertDialog(
      title: Text(strings.get('nearest_station')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              decoration: InputDecoration(
                hintText: strings.get('search'),
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final station = filtered[index];
                  return ListTile(
                    title: Text(station.nameFor(lang)),
                    subtitle: station.code != null
                        ? Text(station.code!)
                        : null,
                    onTap: () => Navigator.pop(context, station),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.get('close')),
        ),
      ],
    );
  }
}
