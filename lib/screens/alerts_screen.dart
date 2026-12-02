import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/station_alert.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/alert_service.dart';
import '../services/api_service.dart';

/// Station alerts — all four types:
/// 1. Distance — 10 km / 5 km before arrival, or a custom distance.
/// 2. Arrival — when the train reaches the station.
/// 3. Departure — when the train leaves the station.
/// 4. Pre-departure reminder — N minutes before the train departs the
///    chosen station (before the journey starts).
///
/// Distance alerts need verified station coordinates — the bundled
/// dataset has none, so the distance option is disabled with an
/// explanation when the chosen station has no coordinates.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key, this.trainSlug});

  final String? trainSlug;

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final service = context.watch<AlertService>();

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('station_alerts')),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: strings.get('station_alerts')),
            Tab(
              text:
                  '${strings.get('alert_inbox')} (${service.unreadCount})',
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddAlert(context),
        icon: const Icon(Icons.add_alert),
        label: Text(strings.get('set_alert')),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _alertsList(context, service),
          _inboxList(context, service),
        ],
      ),
    );
  }

  Widget _alertsList(BuildContext context, AlertService service) {
    final strings = context.read<AppState>().strings;
    final alerts = service.alerts;
    if (alerts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.notifications_off, size: 48),
              const SizedBox(height: 12),
              Text(strings.get('no_alerts')),
              const SizedBox(height: 4),
              Text(strings.get('no_alerts_detail')),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: alerts.length,
      itemBuilder: (context, index) {
        final alert = alerts[index];
        return Card(
          child: ListTile(
            leading: Icon(
              alert.hasFired
                  ? Icons.notifications_active
                  : Icons.notifications,
            ),
            title: Text(
              '${alert.trainNumber} · ${alert.stationNameFor(context.read<AppState>().language)}',
            ),
            subtitle: Text(_triggerLabel(alert, context)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Switch(
                  value: alert.enabled,
                  onChanged: (value) =>
                      service.setEnabled(alert.id, value),
                ),
                IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () => service.removeAlert(alert.id),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _inboxList(BuildContext context, AlertService service) {
    final strings = context.read<AppState>().strings;
    final events = service.events;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: service.markAllRead,
                child: Text(strings.get('mark_all_read')),
              ),
              TextButton(
                onPressed: service.clearInbox,
                child: Text(strings.get('clear')),
              ),
            ],
          ),
        ),
        Expanded(
          child: events.isEmpty
              ? Center(child: Text(strings.get('no_alerts_received')))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: events.length,
                  itemBuilder: (context, index) {
                    final event = events[index];
                    return Card(
                      color: event.read ? null : Theme.of(context)
                          .colorScheme
                          .primaryContainer,
                      child: ListTile(
                        leading: const Icon(Icons.notifications),
                        title: Text(_eventText(event, context)),
                        subtitle: Text(
                          '${event.trainNumber} · ${event.stationNameFor(context.read<AppState>().language)}',
                        ),
                        trailing: Text(
                          context.read<AppState>().formatTimeOfDay(
                                event.firedAt,
                              ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  String _triggerLabel(StationAlert alert, BuildContext context) {
    final strings = context.read<AppState>().strings;
    return switch (alert.trigger) {
      AlertTrigger.onArrival => strings.get('alert_on_arrival'),
      AlertTrigger.onDeparture => strings.get('alert_on_departure'),
      AlertTrigger.distanceBefore => strings.get('alert_distance', {
          'distance': '${alert.distanceKm?.toStringAsFixed(0) ?? '?'} '
              '${strings.get('km')}',
        }),
      AlertTrigger.preDeparture => strings.get('alert_minutes_before', {
          'n': '${alert.minutesBefore ?? 30}',
        }),
    };
  }

  String _eventText(AlertEvent event, BuildContext context) {
    final appState = context.read<AppState>();
    final strings = appState.strings;
    return switch (event.trigger) {
      AlertTrigger.onArrival => strings.get('alert_fired_arrival', {
          'station': event.stationNameFor(appState.language),
        }),
      AlertTrigger.onDeparture => strings.get('alert_fired_departure', {
          'station': event.stationNameFor(appState.language),
        }),
      AlertTrigger.distanceBefore => strings.get('alert_fired_distance', {
          'station': event.stationNameFor(appState.language),
          'distance': '${event.distanceKm?.toStringAsFixed(0) ?? '?'} '
              '${strings.get('km')}',
        }),
      AlertTrigger.preDeparture => strings.get('alert_fired_pre_departure', {
          'station': event.stationNameFor(appState.language),
          'minutes': strings.get('minutes_short', {'n': appState.formatNumber(event.minutesBefore ?? 30)}),
        }),
    };
  }

  Future<void> _showAddAlert(BuildContext context) async {
    final appState = context.read<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final service = context.read<AlertService>();
    final api = context.read<ApiService>();

    String? trainSlug = widget.trainSlug;
    TrainDetail? detail;
    String? stationSlug;
    var trigger = AlertTrigger.onArrival;
    double distanceKm = 10;
    int minutesBefore = 30;
    final customDistanceController = TextEditingController();
    final customMinutesController = TextEditingController();

    Future<void> loadDetail() async {
      if (trainSlug == null) return;
      detail = await api.getTrainDetail(trainSlug!);
      if (detail!.stops.isNotEmpty) {
        stationSlug = detail!.stops.first.station.slug;
      }
    }

    await loadDetail();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final stops = detail?.stops ?? [];
            final selectedStop = stops
                .where((s) => s.station.slug == stationSlug)
                .firstOrNull;
            final distanceUsable =
                AlertService.canUseDistance(selectedStop);
            return AlertDialog(
              title: Text(strings.get('set_alert')),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FutureBuilder(
                      future: api.searchTrains(page: 1, perPage: 100),
                      builder: (context, snapshot) {
                        final trains = snapshot.data?.items ?? [];
                        return DropdownButtonFormField<String>(
                          value: trainSlug,
                          decoration: InputDecoration(
                            labelText: strings.get('train'),
                            border: const OutlineInputBorder(),
                          ),
                          items: trains
                              .map(
                                (t) => DropdownMenuItem<String>(
                                  value: t.slug,
                                  child: Text(
                                    '${t.nameFor(lang)} (${t.trainNumber})',
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) async {
                            trainSlug = value;
                            await loadDetail();
                            setDialogState(() {
                              trigger = AlertTrigger.onArrival;
                            });
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    if (stops.isNotEmpty)
                      DropdownButtonFormField<String>(
                        value: stationSlug,
                        decoration: InputDecoration(
                          labelText: strings.get('stations'),
                          border: const OutlineInputBorder(),
                        ),
                        items: stops
                            .map(
                              (s) => DropdownMenuItem<String>(
                                value: s.station.slug,
                                child: Text(s.station.nameFor(lang)),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setDialogState(
                          () => stationSlug = value,
                        ),
                      ),
                    const SizedBox(height: 12),
                    ...AlertTrigger.values.map(
                      (option) {
                        final disabled = option ==
                                AlertTrigger.distanceBefore &&
                            !distanceUsable;
                        return RadioListTile<AlertTrigger>(
                          value: option,
                          groupValue: trigger,
                          title: Text(_triggerOptionLabel(option, strings)),
                          subtitle: disabled
                              ? Text(
                                  strings.get('alert_distance_unavailable'),
                                )
                              : null,
                          onChanged: disabled
                              ? null
                              : (value) => setDialogState(
                                    () => trigger = value!,
                                  ),
                        );
                      },
                    ),
                    if (trigger == AlertTrigger.distanceBefore) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [10.0, 5.0].map((km) {
                          return ChoiceChip(
                            label: Text('$km ${strings.get('km')}'),
                            selected: distanceKm == km,
                            onSelected: (_) => setDialogState(
                              () => distanceKm = km,
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: customDistanceController,
                        keyboardType:
                            const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: strings.get('custom_distance'),
                          border: const OutlineInputBorder(),
                          suffixText: strings.get('km'),
                        ),
                        onChanged: (value) {
                          final parsed = double.tryParse(value);
                          if (parsed != null && parsed > 0) {
                            setDialogState(() => distanceKm = parsed);
                          }
                        },
                      ),
                    ],
                    if (trigger == AlertTrigger.preDeparture) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [15, 30, 60].map((minutes) {
                          return ChoiceChip(
                            label: Text(
                              strings.get('alert_minutes_before', {
                                'n': '$minutes',
                              }),
                            ),
                            selected: minutesBefore == minutes,
                            onSelected: (_) => setDialogState(
                              () => minutesBefore = minutes,
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: customMinutesController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: strings.get('custom_minutes'),
                          border: const OutlineInputBorder(),
                          suffixText: strings.get('minutes_short', {'n': ''}),
                        ),
                        onChanged: (value) {
                          final parsed = int.tryParse(value);
                          if (parsed != null && parsed > 0) {
                            setDialogState(() => minutesBefore = parsed);
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(strings.get('cancel')),
                ),
                FilledButton(
                  onPressed: () async {
                    if (trainSlug == null ||
                        stationSlug == null ||
                        detail == null) {
                      return;
                    }
                    final train = detail!.train;
                    final stop = detail!.stops.firstWhere(
                      (s) => s.station.slug == stationSlug,
                    );
                    await service.addAlert(
                      StationAlert(
                        id: AlertService.newId(),
                        trainSlug: trainSlug!,
                        trainNumber: train.trainNumber,
                        trainNameEn: train.nameEn,
                        trainNameBn: train.nameBn,
                        stationSlug: stationSlug!,
                        stationNameEn: stop.station.nameEn,
                        stationNameBn: stop.station.nameBn,
                        trigger: trigger,
                        distanceKm: trigger == AlertTrigger.distanceBefore
                            ? distanceKm
                            : null,
                        minutesBefore: trigger == AlertTrigger.preDeparture
                            ? minutesBefore
                            : null,
                        createdAt: DateTime.now(),
                      ),
                    );
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        SnackBar(
                          content: Text(strings.get('alert_created')),
                        ),
                      );
                    }
                  },
                  child: Text(strings.get('set_alert')),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _triggerOptionLabel(AlertTrigger trigger, dynamic strings) {
    return switch (trigger) {
      AlertTrigger.onArrival => strings.get('alert_on_arrival'),
      AlertTrigger.onDeparture => strings.get('alert_on_departure'),
      AlertTrigger.distanceBefore => strings.get('alert_distance', {
          'distance': '10 / 5 ${strings.get('km')}',
        }),
      AlertTrigger.preDeparture => strings.get('alert_pre_departure'),
    };
  }
}
