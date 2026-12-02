import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/lost_found.dart';
import 'anonymous_id.dart';

/// Lost & Found posts (user claims — labelled unverified).
///
/// Posts live on-device in v1; the server contract is in
/// docs/live-api.md. Reporters never put phone numbers in a post —
/// the form warns about this and contact happens through the in-app
/// chat instead.
class LostFoundService extends ChangeNotifier {
  LostFoundService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _postsKey = 'lost_found_posts';

  final List<LostFoundPost> _posts = [];
  String _deviceId = '';

  String get deviceId => _deviceId;

  Future<void> load() async {
    _deviceId = await AnonymousId.get(_prefs);
    final raw = _prefs?.getString(_postsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _posts
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(
                LostFoundPost.fromJson,
              ),
        );
    } catch (_) {
      _posts.clear();
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _postsKey,
      jsonEncode(_posts.map((p) => p.toJson()).toList()),
    );
  }

  Future<LostFoundPost> addPost({
    required String trainSlug,
    required String trainNumber,
    String? stationSlug,
    String? stationNameEn,
    String? stationNameBn,
    required String itemName,
    String? description,
    required DateTime lostDate,
    required LostFoundStatus status,
  }) async {
    final post = LostFoundPost(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      trainSlug: trainSlug,
      trainNumber: trainNumber,
      stationSlug: stationSlug,
      stationNameEn: stationNameEn,
      stationNameBn: stationNameBn,
      itemName: itemName.trim(),
      description: description?.trim(),
      lostDate: lostDate,
      status: status,
      reporterDeviceId: _deviceId,
      createdAt: DateTime.now(),
    );
    _posts.insert(0, post);
    await _persist();
    notifyListeners();
    return post;
  }

  /// Visible posts (not returned, not older than 30 days), newest first.
  List<LostFoundPost> visiblePosts({String? trainSlug, DateTime? now}) {
    final at = now ?? DateTime.now();
    return _posts
        .where(
          (p) =>
              p.isVisibleAt(at) &&
              (trainSlug == null || p.trainSlug == trainSlug),
        )
        .toList();
  }

  bool isMine(LostFoundPost post) => post.reporterDeviceId == _deviceId;

  Future<void> markReturned(String postId) async {
    final index = _posts.indexWhere((p) => p.id == postId);
    if (index < 0) return;
    if (_posts[index].reporterDeviceId != _deviceId) return;
    _posts[index] =
        _posts[index].copyWith(status: LostFoundStatus.returned);
    await _persist();
    notifyListeners();
  }

  Future<void> removePost(String postId) async {
    final index = _posts.indexWhere((p) => p.id == postId);
    if (index < 0) return;
    if (_posts[index].reporterDeviceId != _deviceId) return;
    _posts.removeAt(index);
    await _persist();
    notifyListeners();
  }

  /// Admin moderation: removes any post (server re-checks the
  /// moderateLostFound permission — see docs/live-api.md §9).
  Future<void> adminRemovePost(String postId) async {
    _posts.removeWhere((p) => p.id == postId);
    await _persist();
    notifyListeners();
  }

  /// All posts (admin moderation queue, including returned ones).
  List<LostFoundPost> get allPosts =>
      List<LostFoundPost>.unmodifiable(_posts);
}
