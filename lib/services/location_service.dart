import 'package:geolocator/geolocator.dart';

/// Thin wrapper around geolocator.
///
/// Location permission is requested ONLY when the user taps share (see
/// ShareLocationScreen). There is no background location tracking in
/// Phase 1.
class LocationService {
  /// Non-prompting permission check (for features that should not
  /// ask aggressively, e.g. prayer times). True only when location
  /// permission is already granted.
  Future<bool> hasPermission() async {
    final permission = await Geolocator.checkPermission();
    return permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
  }

  /// Checks/requests location permission. Returns true only when the app
  /// may use location while in use (or always).
  Future<bool> requestPermission() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
  }

  /// Returns the current position, or null when location services are off
  /// or the position cannot be determined.
  Future<Position?> currentPosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return null;
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } on Exception {
      return null;
    }
  }
}
