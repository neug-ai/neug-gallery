import 'package:aves_map/aves_map.dart';
import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';

abstract class MobileServices {
  Future<void> init();

  bool get isServiceAvailable;

  bool get supportsReverseGeocoding;

  bool get supportsPlaceSearch;

  bool get supportsCurrentLocation;

  Future<List<MapAddress>> reverseGeocode({
    required Wgs84Coordinate coordinate,
    required String languageTag,
    required bool privacyAccepted,
  });

  Future<List<PlaceResult>> searchPlaces({
    required String query,
    required Wgs84Coordinate? near,
    required String languageTag,
    required bool privacyAccepted,
  });

  /// Gets one device location fix, expressed in the app's canonical WGS84
  /// coordinate system. This must only be called after an explicit user action.
  Future<Wgs84Coordinate?> getCurrentLocation({
    required bool privacyAccepted,
  });

  EntryMapStyle? get defaultMapStyle;

  List<EntryMapStyle> get mapStyles;

  Widget buildMap<T>({
    required AvesMapController controller,
    required Listenable clusterListenable,
    required ValueNotifier<ZoomedBounds> boundsNotifier,
    required EntryMapStyle style,
    required TransitionBuilder decoratorBuilder,
    required WidgetBuilder buttonPanelBuilder,
    required MarkerClusterBuilder<T> markerClusterBuilder,
    required MarkerWidgetBuilder<T> markerWidgetBuilder,
    required MarkerImageReadyChecker<T> markerImageReadyChecker,
    required ValueNotifier<LatLng?>? dotLocationNotifier,
    required ValueNotifier<List<GeoTrack>> tracksNotifier,
    required ValueNotifier<double>? overlayOpacityNotifier,
    required MapOverlay? overlayEntry,
    required bool privacyAccepted,
    required UserZoomChangeCallback? onUserZoomChange,
    required MapTapCallback? onMapTap,
    required MarkerTapCallback<T>? onMarkerTap,
    required MarkerLongPressCallback<T>? onMarkerLongPress,
  });
}
