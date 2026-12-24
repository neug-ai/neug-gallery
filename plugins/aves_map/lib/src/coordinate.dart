import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// The canonical coordinate stored by Aves and written to media metadata.
@immutable
class const Wgs84Coordinate(
  final double latitude,
  final double longitude,
) extends Equatable {
  // ignore: unnecessary_type_name_in_constructor
  factory Wgs84Coordinate.fromLatLng(LatLng coordinate) => Wgs84Coordinate(
    coordinate.latitude,
    coordinate.longitude,
  );

  LatLng toLatLng() => LatLng(latitude, longitude);

  @override
  List<Object?> get props => [latitude, longitude];
}

enum CoordinateSystem { wgs84, gcj02 }

/// A provider-facing coordinate whose coordinate system is explicit.
@immutable
class const MapCoordinate({
  required final double latitude,
  required final double longitude,
  required final CoordinateSystem system,
}) extends Equatable {
  @override
  List<Object?> get props => [latitude, longitude, system];
}

abstract interface class CoordinateTransform {
  MapCoordinate fromWgs84(Wgs84Coordinate coordinate);

  Wgs84Coordinate toWgs84(MapCoordinate coordinate);
}

class const IdentityCoordinateTransform() implements CoordinateTransform {
  @override
  MapCoordinate fromWgs84(Wgs84Coordinate coordinate) => MapCoordinate(
    latitude: coordinate.latitude,
    longitude: coordinate.longitude,
    system: CoordinateSystem.wgs84,
  );

  @override
  Wgs84Coordinate toWgs84(MapCoordinate coordinate) => Wgs84Coordinate(
    coordinate.latitude,
    coordinate.longitude,
  );
}
