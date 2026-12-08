import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/journey_share_helpers.dart';
import '../services/journey_share_service.dart';
import 'journey_share_card.dart';

/// "Share journey card" button (v2.0.9 feature A). Opens a dialog
/// where the user picks from/to stops, a class fare (or no fare)
/// and the journey date, previews the premium card, and shares it
/// as a PNG. Falls back to a text share, then the clipboard, when
/// image sharing is unavailable — the button is never dead.
class JourneyShareButton extends StatelessWidget {
  const JourneyShareButton({
    super.key,
    required this.detail,
    required this.journeyDate,
  });

  final TrainDetail detail;
  final DateTime journeyDate;

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final enabled = detail.stops.length >= 2;
    return FilledButton.icon(
      onPressed: enabled
          ? () => showDialog<void>(
                context: context,
                builder: (_) => _JourneyShareDialog(
                  detail: detail,
                  journeyDate: journeyDate,
                ),
              )
          : null,
      icon: const Icon(Icons.share),
      label: Text(
        strings.get('share_journey_card'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _JourneyShareDialog extends StatefulWidget {
  const _JourneyShareDialog({
    required this.detail,
    required this.journeyDate,
  });

  final TrainDetail detail;
  final DateTime journeyDate;

  @override
  State<_JourneyShareDialog> createState() => _JourneyShareDialogState();
}

class _JourneyShareDialogState extends State<_JourneyShareDialog> {
  final GlobalKey _cardKey = GlobalKey();
  late final List<TrainStop> _stops;
  late int _fromIndex;
  late int _toIndex;

  /// Index into the current leg's fares, or -1 for "no fare on card".
  int _fareIndex = -1;
  late DateTime _date;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _stops = sortedStops(widget.detail);
    _fromIndex = 0;
    _toIndex = _stops.length - 1;
    _date = DateTime(
      widget.journeyDate.year,
      widget.journeyDate.month,
      widget.journeyDate.day,
    );
    _resetFareSelection();
  }

  List<Fare> get _legFares => faresForLeg(
        widget.detail,
        _stops[_fromIndex],
        _stops[_toIndex],
      );

  void _resetFareSelection() {
    _fareIndex = _legFares.isEmpty ? -1 : 0;
  }

  JourneyShareData _buildData() {
    final fares = _legFares;
    final fare = (_fareIndex >= 0 && _fareIndex < fares.length)
        ? fares[_fareIndex]
        : null;
    return JourneyShareData.fromStops(
      detail: widget.detail,
      fromStop: _stops[_fromIndex],
      toStop: _stops[_toIndex],
      journeyDate: _date,
      fare: fare,
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final appState = context.read<AppState>();
    final strings = appState.strings;
    final language = appState.language;
    final data = _buildData();
    final text = strings.get('share_card_text', {
      'name': data.trainNameFor(language),
      'number': data.trainNumber,
      'from': data.fromStation.nameFor(language),
      'to': data.toStation.nameFor(language),
      'date': formatDateShort(data.journeyDate, language),
    });
    const service = JourneyShareService();
    final outcome = await service.shareJourneyCard(
      boundaryKey: _cardKey,
      fileName:
          'amader-train-${safeFileSlug(data.trainNumber)}-journey.png',
      text: text,
      subject: strings.get('share_journey_card'),
    );
    if (!mounted) return;
    if (outcome == JourneyShareOutcome.failed) {
      // Image path failed: fall back to text, then the clipboard.
      final textOutcome = await service.shareText(
        text: text,
        subject: strings.get('share_journey_card'),
      );
      if (!mounted) return;
      if (textOutcome == JourneyShareOutcome.failed) {
        await Clipboard.setData(ClipboardData(text: text));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.get('share_copied'))),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.get('share_card_failed'))),
        );
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final language = appState.language;
    final fares = _legFares;
    final data = _buildData();

    return AlertDialog(
      title: Text(strings.get('share_card_title')),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _stopDropdown(
                label: strings.get('from_station'),
                value: _fromIndex,
                indexes: [
                  for (var i = 0; i < _stops.length - 1; i++) i,
                ],
                language: language,
                onChanged: (index) {
                  if (index == null) return;
                  setState(() {
                    _fromIndex = index;
                    if (_toIndex <= _fromIndex) {
                      _toIndex = _fromIndex + 1;
                    }
                    _resetFareSelection();
                  });
                },
              ),
              const SizedBox(height: 12),
              _stopDropdown(
                label: strings.get('to_station'),
                value: _toIndex,
                indexes: [
                  for (var i = _fromIndex + 1; i < _stops.length; i++) i,
                ],
                language: language,
                onChanged: (index) {
                  if (index == null) return;
                  setState(() {
                    _toIndex = index;
                    _resetFareSelection();
                  });
                },
              ),
              const SizedBox(height: 12),
              if (fares.isEmpty)
                Text(
                  strings.get('share_no_fare_for_leg'),
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                InputDecorator(
                  decoration: InputDecoration(
                    labelText: strings.get('share_class_fare'),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: _fareIndex,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        DropdownMenuItem<int>(
                          value: -1,
                          child: Text(
                            strings.get('share_no_fare_option'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        for (var i = 0; i < fares.length; i++)
                          DropdownMenuItem<int>(
                            value: i,
                            child: Text(
                              '${fareClassLabel(fares[i].travelClass, strings)}'
                              ' — ${strings.get('taka')}'
                              '${formatFareBdt(fares[i].fareBdt)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (index) {
                        if (index == null) return;
                        setState(() => _fareIndex = index);
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${strings.get('diary_date')}: '
                      '${formatDateShort(_date, language)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    onPressed: _sharing ? null : _pickDate,
                    icon: const Icon(Icons.calendar_month),
                    tooltip: strings.get('diary_date'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 340,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: RepaintBoundary(
                      key: _cardKey,
                      child: JourneyShareCard(
                        data: data,
                        strings: strings,
                        language: language,
                        clockFormat: appState.clockFormat,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sharing ? null : () => Navigator.of(context).pop(),
          child: Text(strings.get('cancel')),
        ),
        FilledButton.icon(
          onPressed: _sharing ? null : _share,
          icon: _sharing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.share),
          label: Text(
            _sharing
                ? strings.get('share_card_generating')
                : strings.get('share_card_share'),
          ),
        ),
      ],
    );
  }

  Widget _stopDropdown({
    required String label,
    required int value,
    required List<int> indexes,
    required String language,
    required ValueChanged<int?> onChanged,
  }) {
    return InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: value,
          isExpanded: true,
          isDense: true,
          items: [
            for (final i in indexes)
              DropdownMenuItem<int>(
                value: i,
                child: Text(
                  _stops[i].station.nameFor(language),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}
