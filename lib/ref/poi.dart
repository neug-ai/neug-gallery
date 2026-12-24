import 'package:latlong2/latlong.dart';

class PointsOfInterest {
  // WGS84 coordinate used as the initial center when adding a location in the
  // China gallery. Provider-specific conversion happens below the app layer.
  static const hangzhou = LatLng(30.2741, 120.1551);

  static const pointNemo = LatLng(-48.876667, -123.393333);

  static const wonders = [
    LatLng(29.979167, 31.134167),
    LatLng(36.451000, 28.223615),
    LatLng(32.5355, 44.4275),
    LatLng(31.213889, 29.885556),
    LatLng(37.0379, 27.4241),
    LatLng(37.637861, 21.63),
    LatLng(37.949722, 27.363889),
  ];
}
