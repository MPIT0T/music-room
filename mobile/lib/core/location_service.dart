import 'package:geolocator/geolocator.dart';

class LocationFailure implements Exception {
  const LocationFailure(this.message);

  final String message;

  @override
  String toString() => 'LocationFailure($message)';
}

/// Current position of the device. The screen only ever sees a [LocationFailure].
class LocationService {
  Future<Position> current() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const LocationFailure('Turn on location services on your device');
      }
      if (permission == LocationPermission.denied) {
        throw const LocationFailure('Location permission denied');
      }
      if (permission == LocationPermission.deniedForever) {
        throw const LocationFailure(
          'Location permission blocked: allow it in the app settings',
        );
      }
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } on LocationFailure {
      rethrow;
    } catch (_) {
      throw const LocationFailure('Could not get your position, try again');
    }
  }

  /// Value of the `X-Location` header: "lat,lng" in decimal degrees.
  Future<String> header() async {
    final p = await current();
    return '${p.latitude.toStringAsFixed(6)},${p.longitude.toStringAsFixed(6)}';
  }
}
