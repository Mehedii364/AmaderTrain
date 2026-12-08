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
  // Area ambience layers (v2.18.2): river near bridges, market
  // murmur at big/junction stations, rain mode, night crickets.
  // All synthesized offline loops, same honesty note as above.
  final AudioPlayer _river = AudioPlayer();
  final AudioPlayer _market = AudioPlayer();
  final AudioPlayer _rain = AudioPlayer();
  final AudioPlayer _crickets = AudioPlayer();
  String _ambienceKind = 'field';
  // Soundscape pack 2 (v2.18.2 expansion): dawn birds, evening
  // market, rain on coach roof, bridge echo, station ambience by
  // size. All synthesized offline loops.
  final AudioPlayer _dawn = AudioPlayer();
  final AudioPlayer _evening = AudioPlayer();
  final AudioPlayer _rainRoof = AudioPlayer();
  final AudioPlayer _bridgeEcho = AudioPlayer();
  final AudioPlayer _stationSmall = AudioPlayer();
  final AudioPlayer _stationMajor = AudioPlayer();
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
    for (final p in [_clack, _hum, _wind, _bridge, _ambience, _river, _market, _rain, _crickets, _dawn, _evening, _rainRoof, _bridgeEcho, _stationSmall, _stationMajor]) {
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
      await _river.play(AssetSource('audio/ride/river.wav'));
      await _market.play(AssetSource('audio/ride/market.wav'));
      await _rain.play(AssetSource('audio/ride/rain.wav'));
      await _crickets.play(AssetSource('audio/ride/crickets.wav'));
      await _dawn.play(AssetSource('audio/ride/dawn_birds.wav'));
      await _evening.play(AssetSource('audio/ride/evening_market.wav'));
      await _rainRoof.play(AssetSource('audio/ride/rain_roof.wav'));
      await _bridgeEcho.play(AssetSource('audio/ride/bridge_echo.wav'));
      await _stationSmall.play(AssetSource('audio/ride/station_small.wav'));
      await _stationMajor.play(AssetSource('audio/ride/station_major.wav'));
    } else {
      for (final p in [_clack, _hum, _wind, _bridge, _ambience, _oneshot, _river, _market, _rain, _crickets, _dawn, _evening, _rainRoof, _bridgeEcho, _stationSmall, _stationMajor]) {
        await p.stop();
      }
      try {
        await _tts.stop();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    for (final p in [_clack, _hum, _wind, _bridge, _ambience, _oneshot, _river, _market, _rain, _crickets, _dawn, _evening, _rainRoof, _bridgeEcho, _stationSmall, _stationMajor]) {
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

  Future<void> horn({bool long = false, String? variant}) {
    // Horn variants are generic synthesized chords labelled by
    // class family; used only when the train record names a
    // matching loco class, otherwise the standard horn plays.
    if (variant == '65xx') return _playOnce('audio/ride/horn_65xx.wav');
    if (variant == '66xx') return _playOnce('audio/ride/horn_66xx.wav');
    return _playOnce(
        long ? 'audio/ride/horn_long.wav' : 'audio/ride/horn.wav');
  }

  Future<void> crossingBell() =>
      _playOnce('audio/ride/crossing_bell.wav', volume: 0.7);

  Future<void> signalBell() =>
      _playOnce('audio/ride/signal_bell.wav', volume: 0.6);

  Future<void> doorSound() =>
      _playOnce('audio/ride/door.wav', volume: 0.6);

  /// Synthesized vendor-call tones (not a real voice recording).
  Future<void> vendorCall() =>
      _playOnce('audio/ride/vendor.wav', volume: 0.45);

  /// Area ambience from the 3D scene ('river' | 'market' |
  /// 'rain' | 'crickets' | 'station' | 'field').
  void setAmbience(String kind) {
    _ambienceKind = kind;
    if (!_enabled) return;
    _river.setVolume(kind == 'river' ? 0.55 : 0.0);
    _market.setVolume(kind == 'market' ? 0.5 : 0.0);
    _rain.setVolume(kind == 'rain' ? 0.5 : 0.0);
    _crickets.setVolume(kind == 'crickets' ? 0.4 : 0.0);
    _dawn.setVolume(kind == 'dawn' ? 0.45 : 0.0);
    _evening.setVolume(kind == 'evening' ? 0.5 : 0.0);
    _rainRoof.setVolume(kind == 'rainroof' ? 0.55 : 0.0);
    _bridgeEcho.setVolume(kind == 'bridgeecho' ? 0.6 : 0.0);
    _stationSmall.setVolume(kind == 'station_small' ? 0.45 : 0.0);
    _stationMajor.setVolume(kind == 'station_major' ? 0.55 : 0.0);
  }

  Future<void> guardWhistle() =>
      _playOnce('audio/ride/guard_whistle.wav', volume: 0.6);

  Future<void> brakeScreech() =>
      _playOnce('audio/ride/brake_screech.wav', volume: 0.5);

  Future<void> couplingClank() =>
      _playOnce('audio/ride/coupling.wav', volume: 0.6);

  /// Synthesized passing-train whoosh (doppler-style effect).
  Future<void> passingWhoosh() =>
      _playOnce('audio/ride/passing_whoosh.wav', volume: 0.55);

  /// Playful chime for kids mode (synthesized pentatonic tones).
  Future<void> kidsChime() =>
      _playOnce('audio/ride/kids_chime.wav', volume: 0.5);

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

    // Departure: guard whistle, then long horn.
    if (_wasDwelling && !dwelling) {
      guardWhistle();
      Future<void>.delayed(
          const Duration(milliseconds: 900), () => horn(long: true));
    }
    // Arrival settle: coupling clank as the train stops.
    if (!_wasDwelling && dwelling) {
      couplingClank();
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
    _ambience.setVolume(
        dwelling && _ambienceKind == 'station' ? 0.5 : 0.0);
    if (braking && moving && speedKmh < 25 &&
        now.difference(_lastBrakeAt).inSeconds > 6) {
      _lastBrakeAt = now;
      if (speedKmh > 12) {
        brakeScreech();
      } else {
        _playOnce('audio/ride/brake.wav', volume: 0.25);
      }
    }
  }
}
