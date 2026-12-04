import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/feedback.dart';
import 'api_service.dart';

/// Feedback / report-a-problem items. Since v2.13.3 submissions
/// post to the server (POST /api/v1/feedback, with star rating);
/// when the server is unreachable the item stays on-device with
/// status 'queued' — never presented as delivered.
class FeedbackService extends ChangeNotifier {
  FeedbackService({SharedPreferences? prefs, ApiService? api})
      : _prefs = prefs,
        _api = api;

  final SharedPreferences? _prefs;
  final ApiService? _api;

  static const String _itemsKey = 'feedback_items';

  final List<FeedbackItem> _items = [];

  List<FeedbackItem> get items => List<FeedbackItem>.unmodifiable(_items);

  Future<void> load() async {
    final raw = _prefs?.getString(_itemsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _items
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(
                FeedbackItem.fromJson,
              ),
        );
    } catch (_) {
      _items.clear();
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _itemsKey,
      jsonEncode(_items.map((i) => i.toJson()).toList()),
    );
  }

  Future<FeedbackItem> submit({
    required FeedbackKind kind,
    required String text,
    int rating = 0,
  }) async {
    var status = 'queued';
    final api = _api;
    if (api != null) {
      try {
        await api.submitFeedback(
          type: kind == FeedbackKind.problem ? 'bug' : 'suggestion',
          message: text.trim(),
          rating: rating,
        );
        status = 'sent';
      } catch (_) {
        status = 'queued';
      }
    }
    final item = FeedbackItem(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      kind: kind,
      text: text.trim(),
      createdAt: DateTime.now(),
      status: status,
      rating: rating,
    );
    _items.insert(0, item);
    await _persist();
    notifyListeners();
    return item;
  }

  Future<void> clear() async {
    _items.clear();
    await _persist();
    notifyListeners();
  }
}
