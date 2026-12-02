import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/station.dart';
import '../providers/app_state.dart';
import '../services/home_widget_service.dart';
import '../services/local_data_service.dart';

/// Settings card for the Android home-screen "Next train" widget.
///
/// Lets the user pick the widget station (search over the bundled
/// station list), previews the next scheduled train the widget will
/// show, and offers a manual widget refresh. The small print states
/// plainly that the widget shows scheduled timetable times, not live
/// status — Android refreshes widgets at most every 30 minutes and
/// may delay that further, so the widget always carries its
/// "updated" stamp.
class HomeWidgetSettingsCard extends StatefulWidget {
  const HomeWidgetSettingsCard({super.key});

  @override
  State<HomeWidgetSettingsCard> createState() =>
      _HomeWidgetSettingsCardState();
}

class _HomeWidgetSettingsCardState extends State<HomeWidgetSettingsCard> {
  late final HomeWidgetService _service;
  Station? _station;
  NextTrainInfo? _next;
  bool _loading = true;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _service = HomeWidgetService(context.read<LocalDataService>());
    _load();
  }

  Future<void> _load() async {
    final local = context.read<LocalDataService>();
    await local.ensureLoaded();
    final slug = await _service.stationSlug();
    final station = slug == null ? null : local.stationBySlug(slug);
    final next = await _service.previewNext();
    if (!mounted) return;
    setState(() {
      _station = station;
      _next = next;
      _loading = false;
    });
  }

  Future<void> _pickStation() async {
    final local = context.read<LocalDataService>();
    final appState = context.read<AppState>();
    final picked = await showModalBottomSheet<Station>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _StationPickerSheet(
        local: local,
        language: appState.language,
      ),
    );
    if (picked == null || !mounted) return;
    await _service.setStation(picked);
    await _load();
  }

  Future<void> _refreshWidget() async {
    setState(() => _refreshing = true);
    await _service.refresh();
    await _load();
    if (!mounted) return;
    setState(() => _refreshing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.read<AppState>().strings.get('widget_updated_snack'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final language = appState.language;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.widgets_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('widget_card_title'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(strings.get('widget_card_intro')),
            const SizedBox(height: 12),
            if (_loading)
              const LinearProgressIndicator()
            else ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.location_on_outlined),
                title: Text(
                  _station == null
                      ? strings.get('widget_no_station')
                      : _station!.nameFor(language),
                ),
                subtitle: Text(strings.get('widget_station_label')),
                trailing: TextButton(
                  onPressed: _pickStation,
                  child: Text(
                    _station == null
                        ? strings.get('widget_pick_station_action')
                        : strings.get('widget_change_station'),
                  ),
                ),
              ),
              if (_next != null) ...[
                const Divider(),
                Text(
                  strings.get('widget_next_preview'),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  '${_next!.trainNumber} · '
                  '${_next!.trainNameFor(language)}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  appState.formatTimeOfDay(_next!.dueAt),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ] else if (_station != null) ...[
                const Divider(),
                Text(strings.get('widget_no_train')),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _refreshing ? null : _refreshWidget,
                icon: _refreshing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
                label: Text(strings.get('widget_update_action')),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              strings.get('widget_schedule_note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('widget_how_to_add'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _StationPickerSheet extends StatefulWidget {
  const _StationPickerSheet({required this.local, required this.language});

  final LocalDataService local;
  final String language;

  @override
  State<_StationPickerSheet> createState() => _StationPickerSheetState();
}

class _StationPickerSheetState extends State<_StationPickerSheet> {
  List<Station> _results = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  Future<void> _search(String query) async {
    final results = await widget.local.searchStations(q: query);
    if (!mounted) return;
    setState(() {
      _results = results;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.read<AppState>().strings;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: strings.get('widget_search_station_hint'),
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: _search,
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.builder(
                        itemCount: _results.length,
                        itemBuilder: (context, index) {
                          final station = _results[index];
                          return ListTile(
                            leading: const Icon(Icons.train_outlined),
                            title: Text(station.nameFor(widget.language)),
                            subtitle: station.code == null
                                ? null
                                : Text(station.code!),
                            onTap: () => Navigator.of(context).pop(station),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
