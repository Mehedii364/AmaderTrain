import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Trip budget — "যাত্রার বাজেট হিসাব".
///
/// Combines the ticket fare (bundled dataset, shown with its date),
/// an adjustable food estimate, and a station transport estimate
/// (from the station-guide ranges). Everything except the ticket
/// fare is an estimate and labelled as such. Budgets are saved per
/// trip on-device.
///
/// Pure math is unit-tested.

class TripBudget {
  const TripBudget({
    required this.id,
    required this.trainSlug,
    required this.trainLabel,
    required this.dateIso,
    required this.travelClass,
    required this.farePerPerson,
    required this.passengers,
    required this.foodPerPerson,
    required this.transportTotal,
    this.fareUpdatedAt,
  });

  final String id;
  final String trainSlug;
  final String trainLabel;

  /// Journey date (yyyy-MM-dd).
  final String dateIso;
  final String travelClass;

  /// Ticket fare per person (BDT, from the bundled fare dataset).
  final double farePerPerson;
  final int passengers;

  /// Estimated food cost per person (BDT, user-adjustable).
  final double foodPerPerson;

  /// Estimated station transport total (BDT, whole group).
  final double transportTotal;

  /// Fare dataset date label, when known.
  final String? fareUpdatedAt;

  double get ticketTotal => farePerPerson * passengers;
  double get foodTotal => foodPerPerson * passengers;
  double get total => ticketTotal + foodTotal + transportTotal;

  Map<String, dynamic> toJson() => {
        'id': id,
        'train_slug': trainSlug,
        'train_label': trainLabel,
        'date': dateIso,
        'travel_class': travelClass,
        'fare_per_person': farePerPerson,
        'passengers': passengers,
        'food_per_person': foodPerPerson,
        'transport_total': transportTotal,
        'fare_updated_at': fareUpdatedAt,
      };

  factory TripBudget.fromJson(Map<String, dynamic> json) => TripBudget(
        id: json['id'] as String? ?? '',
        trainSlug: json['train_slug'] as String? ?? '',
        trainLabel: json['train_label'] as String? ?? '',
        dateIso: json['date'] as String? ?? '',
        travelClass: json['travel_class'] as String? ?? '',
        farePerPerson: (json['fare_per_person'] as num?)?.toDouble() ?? 0,
        passengers: (json['passengers'] as num?)?.toInt() ?? 1,
        foodPerPerson: (json['food_per_person'] as num?)?.toDouble() ?? 0,
        transportTotal: (json['transport_total'] as num?)?.toDouble() ?? 0,
        fareUpdatedAt: json['fare_updated_at'] as String?,
      );
}

/// Pure budget total (unit-tested): ticket + food scale with
/// passengers; transport is a group total. Negative inputs clamp
/// to zero; passengers clamp to at least 1.
double computeBudgetTotal({
  required double farePerPerson,
  required int passengers,
  required double foodPerPerson,
  required double transportTotal,
}) {
  final people = passengers < 1 ? 1 : passengers;
  double nonNeg(double v) => v < 0 ? 0 : v;
  return nonNeg(farePerPerson) * people +
      nonNeg(foodPerPerson) * people +
      nonNeg(transportTotal);
}

/// Midpoint of a station-guide fare range, used as the default
/// transport estimate. Null when no range exists.
double? transportEstimateFromRange(int? minBdt, int? maxBdt) {
  if (minBdt == null || maxBdt == null) return null;
  return (minBdt + maxBdt) / 2;
}

class TripBudgetService extends ChangeNotifier {
  TripBudgetService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;
  static const String _key = 'trip_budgets';

  final List<TripBudget> _budgets = [];

  List<TripBudget> get budgets => List<TripBudget>.unmodifiable(_budgets);

  List<TripBudget> budgetsForTrain(String trainSlug) =>
      _budgets.where((b) => b.trainSlug == trainSlug).toList();

  Future<void> load() async {
    final raw = _prefs?.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _budgets
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(TripBudget.fromJson),
        );
    } catch (_) {
      _budgets.clear();
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _key,
      jsonEncode(_budgets.map((b) => b.toJson()).toList()),
    );
  }

  Future<void> save(TripBudget budget) async {
    _budgets.removeWhere((b) => b.id == budget.id);
    _budgets.insert(0, budget);
    await _persist();
    notifyListeners();
  }

  Future<void> delete(String id) async {
    _budgets.removeWhere((b) => b.id == id);
    await _persist();
    notifyListeners();
  }
}
