import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../config/app_config.dart';

/// Connectivity state for the offline badge.
///
/// Checks reachability of the API host by DNS lookup every 25
/// seconds (no extra dependency). "Offline" here means the app
/// server cannot be reached — schedules, fares, stations and safety
/// lessons keep working from the bundled dataset, and live features
/// fall back to their honest no-data / cached states.
class ConnectivityService extends ChangeNotifier {
  ConnectivityService({Duration interval = const Duration(seconds: 25)})
      : _interval = interval;

  final Duration _interval;
  Timer? _timer;
  bool _isOnline = true;
  DateTime? _lastOnlineAt;
  bool _checking = false;

  bool get isOnline => _isOnline;
  DateTime? get lastOnlineAt => _lastOnlineAt;

  String get _host => Uri.parse(AppConfig.apiBaseUrl).host;

  void start() {
    unawaited(checkNow());
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) => unawaited(checkNow()));
  }

  /// One reachability check; updates listeners when the state flips.
  Future<bool> checkNow() async {
    if (_checking) return _isOnline;
    _checking = true;
    var online = false;
    try {
      final result = await InternetAddress.lookup(_host)
          .timeout(const Duration(seconds: 4));
      online = result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      online = false;
    }
    _checking = false;
    if (online) _lastOnlineAt = DateTime.now();
    if (online != _isOnline) {
      _isOnline = online;
      notifyListeners();
    }
    return _isOnline;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
