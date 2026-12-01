import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/feedback.dart';

/// Feedback / report-a-problem items (on-device in v1).
class FeedbackService extends ChangeNotifier {
  FeedbackService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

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
  }) async {
    final item = FeedbackItem(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      kind: kind,
      text: text.trim(),
      createdAt: DateTime.now(),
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
