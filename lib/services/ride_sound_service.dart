import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Realistic ride sound engine (v2.5.0).
///
/// All sounds are short synthesized loops bundled in
/// assets/audio/ride/ — fully offline, no network audio.
/// The engine is driven by the ride scene's real speed:
/// rail-joint clack tempo and engine pitch follow km/h,
/// wind grows with speed, bridge rumble replaces the plain
/// clack bed while crossing a river bridge, brake squeal
/// sounds while stopping, horn at departure and level
/// crossings, chime + Bangla announcement on arrival, and
/// station ambience while dwelling.
///
/// Honesty: these are synthesized approximations of train
/// sounds, not recordings of a specific locomotive.
class RideSoundService {
  RideSoundService();

  final AudioPlayer _clack = AudioPlayer();
  final AudioPlayer _hum = AudioPlayer();
  final AudioPlayer _wind = AudioPlayer();
  final AudioPlayer _bridge = AudioPlayer();
  final AudioPlayer _ambience = AudioPlayer();
  final AudioPlayer _oneshot = AudioPlayer();
  final FlutterTts _tts = FlutterTts();

  bool _enabled = false;
  bool _started = false;
  bool _ttsReady = false;
  double _lastCrossingMark = 0;
  bool _wasDwelling = false;
  bool _wasMoving = false;
  DateTime _lastUpdate = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastBrakeAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool get enabled => _enabled;

  Future<void> _prepare() async {
    if (_started) return;
    _started = true;
    for (final p in [_clack, _hum, _wind, _bridge, _ambience]) {
      await p.setReleaseMode(ReleaseMode.loop);
      await p.setVolume(0);
    }
    try {
      await _tts.setLanguage('bn-BD');
      await _tts.setSpeechRate(0.45);
      await _tts.setPitch(0.9);
      _ttsReady = true;
    } catch (_) {
      _ttsReady = false;
    }
  }

  Future<void> setEnabled(bool on) async {
    _enabled = on;
    if (on) {
      await _prepare();
      await _clack.play(AssetSource('audio/ride/clack.wav'));
      await _hum.play(AssetSource('audio/ride/hum.wav'));
      await _wind.play(AssetSource('audio/ride/wind.wav'));
      await _bridge.play(AssetSource('audio/ride/bridge.wav'));
      await _ambience.play(AssetSource('audio/ride/ambience.wav'));
    } else {
      for (final p in [_clack, _hum, _wind, _bridge, _ambience, _oneshot]) {
        await p.stop();
      }
      try {
        await _tts.stop();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    for (final p in [_clack, _hum, _wind, _bridge, _ambience, _oneshot]) {
      await p.dispose();
    }
  }

  Future<void> _playOnce(String asset, {double volume = 1}) async {
    if (!_enabled) return;
    try {
      await _oneshot.stop();
      await _oneshot.setVolume(volume);
      await _oneshot.play(AssetSource(asset));
    } catch (_) {}
  }

  Future<void> horn({bool long = false}) =>
      _playOnce(long ? 'audio/ride/horn_long.wav' : 'audio/ride/horn.wav');

  Future<void> announce(String stationBn) async {
    await _playOnce('audio/ride/chime.wav', volume: 0.8);
    if (!_enabled || !_ttsReady) return;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await _tts.speak('আমরা এখন $stationBn স্টেশনে পৌঁছেছি।');
    } catch (_) {}
  }

  /// Called from the ride frame loop (throttled internally).
  /// [speedKmh] is the scene's smoothed real speed,
  /// [visualDistance] the integrated travel distance (for
  /// level-crossing horn marks), [dwelling] true at a station,
  /// [onBridge] true on a bridge segment, [braking] true while
  /// decelerating toward a stop.
  void update({
    required double speedKmh,
    required double visualDistance,
    required bool dwelling,
    required bool onBridge,
    required bool braking,
  }) {
    if (!_enabled) return;
    final now = DateTime.now();
    if (now.difference(_lastUpdate).inMilliseconds < 250) return;
    _lastUpdate = now;

    final moving = speedKmh > 2;
    final sf = (speedKmh / 100).clamp(0.0, 1.2);

    // Departure: long horn when leaving a station.
    if (_wasDwelling && !dwelling) {
      horn(long: true);
    }
    // Arrival: brake squeal once as we roll to a stop.
    if (_wasMoving && !moving && dwelling) {
      _playOnce('audio/ride/brake.wav', volume: 0.7);
    }
    _wasDwelling = dwelling;
    _wasMoving = moving;

    // Level-crossing horn: every ~900 m of travel (matches
    // the visual crossing cadence) while moving.
    final mark = (visualDistance / 900).floorToDouble();
    if (mark > _lastCrossingMark) {
      _lastCrossingMark = mark;
      if (moving && speedKmh > 12) horn();
    }

    // Loop levels + tempo/pitch follow real speed.
    final clackVol = moving ? (0.25 + 0.65 * sf).clamp(0.0, 0.9) : 0.0;
    _clack.setVolume(onBridge ? clackVol * 0.35 : clackVol);
    _clack.setPlaybackRate((0.5 + speedKmh / 45).clamp(0.5, 2.4));
    _hum.setVolume(moving ? (0.15 + 0.4 * sf).clamp(0.0, 0.55) : 0.05);
    _hum.setPlaybackRate((0.8 + speedKmh / 130).clamp(0.8, 1.8));
    _wind.setVolume((sf * sf * 0.7).clamp(0.0, 0.8));
    _bridge.setVolume(onBridge && moving ? 0.85 : 0.0);
    _ambience.setVolume(dwelling ? 0.5 : 0.0);
    if (braking && moving && speedKmh < 25 &&
        now.difference(_lastBrakeAt).inSeconds > 6) {
      _lastBrakeAt = now;
      _playOnce('audio/ride/brake.wav', volume: 0.25);
    }
  }
}
