import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/journey.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/delay_prediction_service.dart';

/// Delay prediction card — "usually about X min late (based on N
/// passenger reports)".
///
/// The prediction is the median of real delay observations and is
/// shown only with at least [DelayPrediction.minSamples] reports;
/// otherwise the card says there are not enough reports yet. It is
/// labelled historical throughout and never presented as a live
/// status. Local observations render immediately; server
/// observations (cross-passenger) replace them when the fetch
/// succeeds, and the sample count always matches the data shown.
class DelayPredictionCard extends StatefulWidget {
  const DelayPredictionCard({
    super.key,
    required this.trainSlug,
    required this.observations,
    this.tryServerFetch = true,
  });

  final String trainSlug;

  /// This device's delay observations for the train.
  final List<DelayObservation> observations;

  /// When true, server observations are fetched and preferred.
  final bool tryServerFetch;

  @override
  State<DelayPredictionCard> createState() => _DelayPredictionCardState();
}

class _DelayPredictionCardState extends State<DelayPredictionCard> {
  late DelayPrediction _prediction;

  @override
  void initState() {
    super.initState();
    _prediction = predictFromObservations(
      widget.observations,
      source: DelayPredictionSource.local,
    );
    if (widget.tryServerFetch) {
      _fetchServerPrediction();
    }
  }

  @override
  void didUpdateWidget(DelayPredictionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep the local-based prediction fresh when new local
    // observations arrive, unless server data already won.
    if (_prediction.source != DelayPredictionSource.server &&
        widget.observations.length != oldWidget.observations.length) {
      _prediction = predictFromObservations(
        widget.observations,
        source: DelayPredictionSource.local,
      );
    }
  }

  Future<void> _fetchServerPrediction() async {
    try {
      final api = context.read<ApiService>();
      final service = DelayPredictionService(api: api);
      final prediction = await service.predictionFor(
        trainSlug: widget.trainSlug,
        localObservations: widget.observations,
      );
      if (!mounted) return;
      setState(() => _prediction = prediction);
    } catch (_) {
      // Keep the local-based prediction.
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final prediction = _prediction;
    final rounded = prediction.roundedMedianMinutes;

    final String summary;
    if (prediction.sufficient && rounded != null) {
      summary = strings.get(prediction.summaryKey, {
        'minutes': appState.formatNumber(rounded.abs()),
        'count': appState.formatNumber(prediction.sampleCount),
      });
    } else {
      summary = strings.get('delay_prediction_insufficient', {
        'count': appState.formatNumber(prediction.sampleCount),
        'min': appState.formatNumber(DelayPrediction.minSamples),
      });
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.history_toggle_off, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('delay_prediction_title'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              summary,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('delay_prediction_note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
