import 'dart:math' as math;

import 'package:aves_map/aves_map.dart';

/// Converts between canonical WGS84 coordinates and AMap presentation
/// coordinates. GCJ-02 values never leave the AMap package.
class const AmapCoordinateTransform() implements CoordinateTransform {
  static const _a = 6378245.0;
  static const _ee = 0.00669342162296594323;

  @override
  MapCoordinate fromWgs84(Wgs84Coordinate coordinate) {
    if (!_isInMainlandChina(coordinate.latitude, coordinate.longitude)) {
      return MapCoordinate(
        latitude: coordinate.latitude,
        longitude: coordinate.longitude,
        system: CoordinateSystem.gcj02,
      );
    }

    final converted = _forward(coordinate.latitude, coordinate.longitude);
    return MapCoordinate(
      latitude: converted.$1,
      longitude: converted.$2,
      system: CoordinateSystem.gcj02,
    );
  }

  @override
  Wgs84Coordinate toWgs84(MapCoordinate coordinate) {
    if (coordinate.system != CoordinateSystem.gcj02) {
      throw ArgumentError.value(coordinate.system, 'coordinate.system', 'AMap expects GCJ-02 input');
    }
    if (!_isInMainlandChina(coordinate.latitude, coordinate.longitude)) {
      return Wgs84Coordinate(coordinate.latitude, coordinate.longitude);
    }

    // Invert the forward transform iteratively. This is only used at the
    // provider boundary for taps/camera callbacks, never for metadata itself.
    var latitude = coordinate.latitude;
    var longitude = coordinate.longitude;
    for (var i = 0; i < 12; i++) {
      final projected = _forward(latitude, longitude);
      final latitudeError = projected.$1 - coordinate.latitude;
      final longitudeError = projected.$2 - coordinate.longitude;
      latitude -= latitudeError;
      longitude -= longitudeError;
      if (latitudeError.abs() < 1e-8 && longitudeError.abs() < 1e-8) break;
    }
    return Wgs84Coordinate(latitude, longitude);
  }

  static (double, double) _forward(double latitude, double longitude) {
    var latitudeDelta = _transformLatitude(longitude - 105, latitude - 35);
    var longitudeDelta = _transformLongitude(longitude - 105, latitude - 35);
    final latitudeRadians = latitude / 180 * math.pi;
    var magic = math.sin(latitudeRadians);
    magic = 1 - _ee * magic * magic;
    final sqrtMagic = math.sqrt(magic);
    latitudeDelta = (latitudeDelta * 180) / ((_a * (1 - _ee) / (magic * sqrtMagic)) * math.pi);
    longitudeDelta = (longitudeDelta * 180) / (_a / sqrtMagic * math.cos(latitudeRadians) * math.pi);
    return (latitude + latitudeDelta, longitude + longitudeDelta);
  }

  static double _transformLatitude(double x, double y) {
    var value = -100 + 2 * x + 3 * y + .2 * y * y + .1 * x * y + .2 * math.sqrt(x.abs());
    value += (20 * math.sin(6 * x * math.pi) + 20 * math.sin(2 * x * math.pi)) * 2 / 3;
    value += (20 * math.sin(y * math.pi) + 40 * math.sin(y / 3 * math.pi)) * 2 / 3;
    value += (160 * math.sin(y / 12 * math.pi) + 320 * math.sin(y * math.pi / 30)) * 2 / 3;
    return value;
  }

  static double _transformLongitude(double x, double y) {
    var value = 300 + x + 2 * y + .1 * x * x + .1 * x * y + .1 * math.sqrt(x.abs());
    value += (20 * math.sin(6 * x * math.pi) + 20 * math.sin(2 * x * math.pi)) * 2 / 3;
    value += (20 * math.sin(x * math.pi) + 40 * math.sin(x / 3 * math.pi)) * 2 / 3;
    value += (150 * math.sin(x / 12 * math.pi) + 300 * math.sin(x / 30 * math.pi)) * 2 / 3;
    return value;
  }

  static bool _isInMainlandChina(double latitude, double longitude) => longitude >= 72.004 && longitude <= 137.8347 && latitude >= 0.8293 && latitude <= 55.8271;
}
