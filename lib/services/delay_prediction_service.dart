import '../models/journey.dart';
import 'api_service.dart';

/// Delay prediction — "সাধারণত কত মিনিট দেরি হয়" (how late is
/// this train usually?).
///
/// Computed ONLY from real passenger delay observations (the same
/// user-reported estimates behind the delay-history chart): the
/// median delay and the sample count. A prediction is shown only
/// when at least [DelayPrediction.minSamples] observations exist;
/// below that the UI says there are not enough reports yet. The
/// median is never exposed for display when the sample is too
/// small, and the result is always labelled historical — it is
/// NOT a live status and must never be worded as one.

/// Where the observations behind a prediction came from.
enum DelayPredictionSource { server, local, none }

/// One train's delay prediction (pure value, unit-tested).
class DelayPrediction {
  const DelayPrediction({
    required this.sampleCount,
    required this.sufficient,
    this.medianMinutes,
    this.source = DelayPredictionSource.none,
  });

  /// Minimum observations before any prediction is shown.
  static const int minSamples = 5;

  /// Number of real observations the prediction is based on.
  final int sampleCount;

  /// True when [sampleCount] reaches [minSamples].
  final bool sufficient;

  /// Median delay in minutes (positive = late, negative = early).
  /// Null unless [sufficient] — an under-sampled median must never
  /// reach the UI as a prediction.
  final double? medianMinutes;

  final DelayPredictionSource source;

  /// Median rounded to whole minutes, for display. Null unless
  /// [sufficient].
  int? get roundedMedianMinutes => medianMinutes?.round();

  /// l10n key for the prediction line.
  String get summaryKey {
    final rounded = roundedMedianMinutes;
    if (!sufficient || rounded == null) {
      return 'delay_prediction_insufficient';
    }
    if (rounded > 0) return 'delay_prediction_late';
    if (rounded < 0) return 'delay_prediction_early';
    return 'delay_prediction_on_time';
  }
}

/// Median of [values] (average of the two middle values for an
/// even count), or null for an empty list. Pure, unit-tested.
double? medianOf(List<int> values) {
  if (values.isEmpty) return null;
  final sorted = [...values]..sort();
  final middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[middle].toDouble();
  return (sorted[middle - 1] + sorted[middle]) / 2;
}

/// Builds a prediction from real [observations]. Pure, unit-tested.
DelayPrediction predictFromObservations(
  List<DelayObservation> observations, {
  DelayPredictionSource source = DelayPredictionSource.local,
  int minSamples = DelayPrediction.minSamples,
}) {
  final count = observations.length;
  final sufficient = count >= minSamples;
  return DelayPrediction(
    sampleCount: count,
    sufficient: sufficient,
    medianMinutes: sufficient
        ? medianOf(observations.map((o) => o.delayMinutes).toList())
        : null,
    source: count == 0 ? DelayPredictionSource.none : source,
  );
}

/// Picks which observation list a prediction uses: the server's
/// cross-passenger observations when the fetch returned any,
/// otherwise this device's local observations. Pure, unit-tested.
({List<DelayObservation> observations, DelayPredictionSource source})
    chooseObservations({
  required List<DelayObservation> server,
  required List<DelayObservation> local,
}) {
  if (server.isNotEmpty) {
    return (observations: server, source: DelayPredictionSource.server);
  }
  return (observations: local, source: DelayPredictionSource.local);
}

/// Fetches server observations and computes predictions, falling
/// back to local observations when the server is unreachable.
class DelayPredictionService {
  DelayPredictionService({ApiService? api}) : _apiOverride = api;

  final ApiService? _apiOverride;
  ApiService? _api;

  Future<ApiService> _resolveApi() async {
    final override = _apiOverride;
    if (override != null) return override;
    return _api ??= await ApiService.create();
  }

  /// Prediction from local observations only (synchronous, for
  /// first paint before any server fetch completes).
  DelayPrediction localPrediction(List<DelayObservation> local) =>
      predictFromObservations(local, source: DelayPredictionSource.local);

  /// Prediction preferring server observations, falling back to
  /// [localObservations] when the fetch fails or returns nothing.
  /// The returned sample count always matches the list actually
  /// used, so the UI's "based on N reports" stays truthful.
  Future<DelayPrediction> predictionFor({
    required String trainSlug,
    required List<DelayObservation> localObservations,
  }) async {
    List<DelayObservation> server = const [];
    try {
      final api = await _resolveApi();
      server = await api.getDelayObservations(trainSlug);
    } catch (_) {
      server = const [];
    }
    final chosen = chooseObservations(
      server: server,
      local: localObservations,
    );
    return predictFromObservations(
      chosen.observations,
      source: chosen.source,
    );
  }
}
