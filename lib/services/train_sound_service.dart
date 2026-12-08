import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Train sound layer (v2.18.0): the sounds of a real journey —
/// loco horn, level-crossing bell, station chime, guard's whistle,
/// door close, wheel clack that follows speed, bridge rumble,
/// curve squeal, station ambience, and Bangla TTS announcements.
///
/// All audio is synthesized with ffmpeg (no recordings, nothing
/// copyrighted) and bundled offline in assets/audio/train/. The
/// Bangla announcements are an AI voice (device TTS) and are
/// labelled as such in the UI.
///
/// Driven by events from the 3D ride (crossing approach, bridge
/// entry, station arrival/departure) and by speed updates, so the
/// sound follows the timetable-estimated journey — the same
/// estimate the visuals use, never a GPS claim.
class TrainSoundService {
  TrainSoundService({SharedPreferences? prefs}) : _prefs = prefs;

  static const _enabledKey = 'train_sound_enabled';
  static const _volumeKey = 'train_sound_volume';

  SharedPreferences? _prefs;

  final AudioPlayer _wheel = AudioPlayer();
  final AudioPlayer _bridge = AudioPlayer();
  final AudioPlayer _bell = AudioPlayer();
  final AudioPlayer _squeal = AudioPlayer();
  final AudioPlayer _ambience = AudioPlayer();
  final AudioPlayer _oneshot = AudioPlayer();
  final AudioPlayer _oneshot2 = AudioPlayer();
  final FlutterTts _tts = FlutterTts();

  bool _enabled = true;
  double _volume = 0.8;
  bool _started = false;
  bool _ttsReady = false;
  bool _bellOn = false;

  bool get enabled => _enabled;
  double get volume => _volume;

  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
    _enabled = _prefs?.getBool(_enabledKey) ?? true;
    _volume = (_prefs?.getDouble(_volumeKey) ?? 0.8).clamp(0.0, 1.0);
    if (_enabled) await _startLoops();
  }

  Future<void> _startLoops() async {
    if (_started) return;
    _started = true;
    for (final p in [_wheel, _bridge, _bell, _squeal, _ambience]) {
      await p.setReleaseMode(ReleaseMode.loop);
      await p.setVolume(0);
    }
    try {
      await _wheel.play(AssetSource('audio/train/wheel_clack.ogg'));
      await _bridge.play(AssetSource('audio/train/bridge_rumble.ogg'));
      await _bell.play(AssetSource('audio/train/crossing_bell.ogg'));
      await _squeal.play(AssetSource('audio/train/curve_squeal.ogg'));
      await _ambience.play(AssetSource('audio/train/hawker_ambience.ogg'));
    } catch (_) {
      // Missing audio must never break the ride.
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
    await _prefs?.setBool(_enabledKey, on);
    if (on) {
      await _startLoops();
    } else {
      _bellOn = false;
      for (final p in [
        _wheel,
        _bridge,
        _bell,
        _squeal,
        _ambience,
        _oneshot,
        _oneshot2,
      ]) {
        await p.setVolume(0);
        await p.stop();
      }
      _started = false;
      try {
        await _tts.stop();
      } catch (_) {}
    }
  }

  Future<void> setVolume(double v) async {
    _volume = v.clamp(0.0, 1.0);
    await _prefs?.setDouble(_volumeKey, _volume);
  }

  Future<void> dispose() async {
    for (final p in [
      _wheel,
      _bridge,
      _bell,
      _squeal,
      _ambience,
      _oneshot,
      _oneshot2,
    ]) {
      await p.dispose();
    }
  }

  double _v(double base) => (base * _volume).clamp(0.0, 1.0);

  Future<void> _playOnce(AudioPlayer player, String asset,
      {double volume = 1}) async {
    if (!_enabled) return;
    try {
      await player.stop();
      await player.setVolume(_v(volume));
      await player.play(AssetSource(asset));
    } catch (_) {}
  }

  Future<void> horn() => _playOnce(_oneshot, 'audio/train/horn.ogg');

  Future<void> guardWhistle() =>
      _playOnce(_oneshot, 'audio/train/guard_whistle.ogg', volume: 0.9);

  Future<void> doorClose() =>
      _playOnce(_oneshot2, 'audio/train/door_close.ogg', volume: 0.8);

  /// Short brake squeal burst (curve squeal asset at low volume).
  Future<void> brakeSqueal() =>
      _playOnce(_oneshot2, 'audio/train/curve_squeal.ogg', volume: 0.3);

  /// Approaching a level crossing: bell starts, horn follows.
  Future<void> crossingApproach() async {
    if (!_enabled) return;
    _bellOn = true;
    await _bell.setVolume(_v(0.75));
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await horn();
  }

  /// Crossing passed: bell stops.
  Future<void> crossingPassed() async {
    _bellOn = false;
    await _bell.setVolume(0);
  }

  /// Station departure: guard's whistle, door close, then horn.
  Future<void> departure() async {
    if (!_enabled) return;
    await _playOnce(_oneshot, 'audio/train/guard_whistle.ogg', volume: 0.9);
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    await _playOnce(_oneshot2, 'audio/train/door_close.ogg', volume: 0.8);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await horn();
  }

  /// Station arrival: chime, then the Bangla announcement (AI voice).
  Future<void> arrival(String stationBn) async {
    if (!_enabled) return;
    await _playOnce(_oneshot, 'audio/train/station_chime.ogg', volume: 0.85);
    if (!_ttsReady) return;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      await _tts.speak('ট্রেনটি এখন $stationBn স্টেশনে পৌঁছেছে।');
    } catch (_) {}
  }

  /// "Next station" announcement (AI voice), spoken after departure.
  Future<void> announceNext(String stationBn) async {
    if (!_enabled || !_ttsReady) return;
    try {
      await _tts.speak('পরবর্তী স্টেশন $stationBn।');
    } catch (_) {}
  }

  /// Continuous state from the ride frame loop (throttled by the
  /// caller). Wheel tempo and volume follow real estimated speed;
  /// bridge rumble and curve squeal layer on top; station ambience
  /// plays while dwelling.
  void update({
    required double speedKmh,
    required bool onBridge,
    required bool onCurve,
    required bool dwelling,
  }) {
    if (!_enabled || !_started) return;
    final moving = speedKmh > 2;
    final sf = (speedKmh / 100).clamp(0.0, 1.2);
    unawaited(
        _wheel.setVolume(_v(moving ? (0.3 + 0.6 * sf).clamp(0.0, 0.9) : 0)));
    unawaited(_wheel.setPlaybackRate((0.6 + speedKmh / 50).clamp(0.6, 2.2)));
    unawaited(_bridge.setVolume(_v(onBridge && moving ? 0.85 : 0)));
    unawaited(_squeal.setVolume(_v(onCurve && speedKmh > 20 ? 0.35 : 0)));
    unawaited(_ambience.setVolume(_v(dwelling ? 0.5 : 0)));
    if (_bellOn) unawaited(_bell.setVolume(_v(0.75)));
  }
}
