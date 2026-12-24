import 'dart:collection';

import 'package:aves_map/aves_map.dart';
import 'package:aves_services/aves_services.dart';
import 'package:aves_services_platform/src/coordinate_transform.dart';
import 'package:aves_services_platform/src/map.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';

export 'src/coordinate_transform.dart';

class PlatformMobileServices extends MobileServices {
  static const _servicesChannel = MethodChannel('app.aves/amap_services');
  static const _cacheCapacity = 64;

  final CoordinateTransform _coordinateTransform = const AmapCoordinateTransform();
  final LinkedHashMap<String, List<MapAddress>> _addressCache = LinkedHashMap();
  final LinkedHashMap<String, List<PlaceResult>> _placeCache = LinkedHashMap();
  bool _isConfigured = false;

  @override
  Future<void> init() async {
    try {
      _isConfigured = await _servicesChannel.invokeMethod<bool>('isConfigured') ?? false;
    } on MissingPluginException {
      _isConfigured = false;
    }
    debugPrint('AMap is configured=$_isConfigured');
  }

  @override
  bool get isServiceAvailable => _isConfigured;

  @override
  bool get supportsReverseGeocoding => _isConfigured;

  @override
  bool get supportsPlaceSearch => _isConfigured;

  @override
  bool get supportsCurrentLocation => _isConfigured;

  @override
  Future<List<MapAddress>> reverseGeocode({
    required Wgs84Coordinate coordinate,
    required String languageTag,
    required bool privacyAccepted,
  }) async {
    if (!supportsReverseGeocoding || !privacyAccepted) return const [];

    final cacheKey = '${coordinate.latitude.toStringAsFixed(5)},${coordinate.longitude.toStringAsFixed(5)}:$languageTag';
    final cached = _addressCache.remove(cacheKey);
    if (cached != null) {
      _addressCache[cacheKey] = cached;
      return cached;
    }

    try {
      final raw = await _servicesChannel.invokeMapMethod<String, Object?>('reverseGeocode', {
        'latitudeWgs84': coordinate.latitude,
        'longitudeWgs84': coordinate.longitude,
        'languageTag': languageTag,
        'privacyAccepted': privacyAccepted,
      });
      if (raw == null) return const [];
      final address = MapAddress(
        addressLine: raw['addressLine'] as String?,
        countryCode: raw['countryCode'] as String?,
        countryName: raw['countryName'] as String?,
        province: raw['province'] as String?,
        city: raw['city'] as String?,
        district: raw['district'] as String?,
        township: raw['township'] as String?,
        street: raw['street'] as String?,
        streetNumber: raw['streetNumber'] as String?,
      );
      final addresses = [address];
      _remember(_addressCache, cacheKey, addresses);
      return addresses;
    } on PlatformException catch (error) {
      debugPrint('$runtimeType failed to reverse geocode $coordinate: $error');
      return const [];
    }
  }

  @override
  Future<List<PlaceResult>> searchPlaces({
    required String query,
    required Wgs84Coordinate? near,
    required String languageTag,
    required bool privacyAccepted,
  }) async {
    final normalizedQuery = query.trim();
    if (!supportsPlaceSearch || !privacyAccepted || normalizedQuery.length < 2) return const [];
    final cityMatch = RegExp(r'^(.*?)[,，]\s*([^,，]+市)\s*$').firstMatch(normalizedQuery);
    final keyword = cityMatch?.group(1)?.trim() ?? normalizedQuery;
    final city = cityMatch?.group(2)?.trim();
    if (keyword.length < 2) return const [];

    final nearKey = near == null || city != null ? '' : ':${near.latitude.toStringAsFixed(2)},${near.longitude.toStringAsFixed(2)}';
    final cacheKey = '${normalizedQuery.toLowerCase()}:$languageTag$nearKey';
    final cached = _placeCache.remove(cacheKey);
    if (cached != null) {
      _placeCache[cacheKey] = cached;
      return cached;
    }

    try {
      final raw = await _servicesChannel.invokeListMethod<Map<Object?, Object?>>('searchPlaces', {
        'query': keyword,
        'city': ?city,
        if (near != null && city == null) 'latitudeWgs84': near.latitude,
        if (near != null && city == null) 'longitudeWgs84': near.longitude,
        'languageTag': languageTag,
        'privacyAccepted': privacyAccepted,
      });
      final places = raw
          .orEmpty()
          .map((values) {
            final mapCoordinate = MapCoordinate(
              latitude: (values['latitudeGcj02'] as num).toDouble(),
              longitude: (values['longitudeGcj02'] as num).toDouble(),
              system: CoordinateSystem.gcj02,
            );
            return PlaceResult(
              id: values['id'] as String? ?? '',
              name: values['name'] as String? ?? '',
              address: values['address'] as String? ?? '',
              coordinate: _coordinateTransform.toWgs84(mapCoordinate),
              province: values['province'] as String?,
              city: values['city'] as String?,
              district: values['district'] as String?,
            );
          })
          .where((place) => place.name.isNotEmpty)
          .toList(growable: false);
      if (places.isNotEmpty) _remember(_placeCache, cacheKey, places);
      return places;
    } on PlatformException catch (error) {
      debugPrint('$runtimeType failed to search places for query=$normalizedQuery: $error');
      rethrow;
    }
  }

  @override
  Future<Wgs84Coordinate?> getCurrentLocation({
    required bool privacyAccepted,
  }) async {
    if (!supportsCurrentLocation || !privacyAccepted) return null;

    try {
      final raw = await _servicesChannel.invokeMapMethod<String, Object?>('getCurrentLocation', {
        'privacyAccepted': privacyAccepted,
      });
      if (raw == null) return null;

      final latitude = (raw['latitude'] as num?)?.toDouble();
      final longitude = (raw['longitude'] as num?)?.toDouble();
      if (latitude == null || longitude == null) return null;

      if (raw['coordinateSystem'] == 'GCJ02') {
        return _coordinateTransform.toWgs84(
          MapCoordinate(
            latitude: latitude,
            longitude: longitude,
            system: CoordinateSystem.gcj02,
          ),
        );
      }
      return Wgs84Coordinate(latitude, longitude);
    } on PlatformException catch (error) {
      debugPrint('$runtimeType failed to get current location: $error');
      return null;
    }
  }

  void _remember<T>(LinkedHashMap<String, List<T>> cache, String key, List<T> value) {
    cache[key] = value;
    if (cache.length > _cacheCapacity) cache.remove(cache.keys.first);
  }

  @override
  EntryMapStyle? get defaultMapStyle => EntryMapStyles.amapNormal;

  @override
  List<EntryMapStyle> get mapStyles => isServiceAvailable ? const [EntryMapStyles.amapNormal] : const [];

  @override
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
  }) {
    return EntryAmapMap<T>(
      controller: controller,
      clusterListenable: clusterListenable,
      boundsNotifier: boundsNotifier,
      decoratorBuilder: decoratorBuilder,
      buttonPanelBuilder: buttonPanelBuilder,
      markerClusterBuilder: markerClusterBuilder,
      markerWidgetBuilder: markerWidgetBuilder,
      markerImageReadyChecker: markerImageReadyChecker,
      dotLocationNotifier: dotLocationNotifier,
      tracksNotifier: tracksNotifier,
      privacyAccepted: privacyAccepted,
      onUserZoomChange: onUserZoomChange,
      onMapTap: onMapTap,
      onMarkerTap: onMarkerTap,
    );
  }
}

extension<T> on List<T>? {
  List<T> orEmpty() => this ?? const [];
}
