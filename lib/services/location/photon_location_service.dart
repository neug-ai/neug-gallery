import 'dart:collection';
import 'dart:convert';

import 'package:aves_map/aves_map.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class PhotonLocationService {
  static final Uri defaultEndpoint = Uri.https('photon.komoot.io', '/');
  static const int _cacheCapacity = 64;

  final http.Client _client;
  final bool _ownsClient;
  final Uri endpoint;
  final String userAgent;
  final Duration requestTimeout;
  final LinkedHashMap<String, List<PlaceResult>> _placeCache = LinkedHashMap();
  final LinkedHashMap<String, List<MapAddress>> _addressCache = LinkedHashMap();

  new({
    http.Client? client,
    required this.userAgent,
    this.requestTimeout = const Duration(seconds: 8),
    Uri? endpoint,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       endpoint = endpoint ?? defaultEndpoint;

  Future<List<PlaceResult>> searchPlaces({
    required String query,
    required String languageTag,
    required bool privacyAccepted,
  }) async {
    final normalizedQuery = query.trim();
    if (!privacyAccepted || normalizedQuery.length < 2) return const [];

    final languageCode = _supportedLanguageCode(languageTag);
    final cacheKey = '${normalizedQuery.toLowerCase()}:${languageCode ?? 'default'}';
    final cached = _takeCached(_placeCache, cacheKey);
    if (cached != null) return cached;

    try {
      final queryParameters = {
        'q': normalizedQuery,
        'limit': '8',
      };
      if (languageCode != null) queryParameters['lang'] = languageCode;
      final uri = endpoint.resolve('api/').replace(queryParameters: queryParameters);
      final response = await _get(uri, languageTag);
      if (response.statusCode != 200) {
        debugPrint('$runtimeType search returned HTTP ${response.statusCode}: ${response.body}');
        return const [];
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return const [];
      final features = decoded['features'];
      if (features is! List) return const [];
      final places = features.map(_asStringObjectMap).map(_parsePlace).whereType<PlaceResult>().toList(growable: false);
      if (places.isNotEmpty) _remember(_placeCache, cacheKey, places);
      return places;
    } catch (error) {
      debugPrint('$runtimeType failed to search places for query=$normalizedQuery: $error');
      return const [];
    }
  }

  Future<List<MapAddress>> reverseGeocode({
    required Wgs84Coordinate coordinate,
    required String languageTag,
    required bool privacyAccepted,
  }) async {
    if (!privacyAccepted) return const [];

    final languageCode = _supportedLanguageCode(languageTag);
    final cacheKey = '${coordinate.latitude.toStringAsFixed(5)},${coordinate.longitude.toStringAsFixed(5)}:${languageCode ?? 'default'}';
    final cached = _takeCached(_addressCache, cacheKey);
    if (cached != null) return cached;

    try {
      final queryParameters = {
        'lat': coordinate.latitude.toString(),
        'lon': coordinate.longitude.toString(),
      };
      if (languageCode != null) queryParameters['lang'] = languageCode;
      final uri = endpoint.resolve('reverse').replace(queryParameters: queryParameters);
      final response = await _get(uri, languageTag);
      if (response.statusCode != 200) {
        debugPrint('$runtimeType reverse geocoding returned HTTP ${response.statusCode}: ${response.body}');
        return const [];
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return const [];
      final features = decoded['features'];
      if (features is! List || features.isEmpty) return const [];
      final address = _parseAddress(_asStringObjectMap(features.first));
      if (address.addressLine == null) return const [];
      final addresses = [address];
      _remember(_addressCache, cacheKey, addresses);
      return addresses;
    } catch (error) {
      debugPrint('$runtimeType failed to reverse geocode $coordinate: $error');
      return const [];
    }
  }

  Future<http.Response> _get(Uri uri, String languageTag) {
    return _client
        .get(
          uri,
          headers: {
            'Accept': 'application/json',
            'Accept-Language': languageTag,
            'User-Agent': userAgent,
          },
        )
        .timeout(requestTimeout);
  }

  PlaceResult? _parsePlace(Map<String, Object?> feature) {
    final geometry = _asStringObjectMap(feature['geometry']);
    final coordinates = geometry['coordinates'];
    if (coordinates is! List || coordinates.length < 2) return null;
    final longitude = _asDouble(coordinates[0]);
    final latitude = _asDouble(coordinates[1]);
    if (latitude == null || longitude == null) return null;

    final properties = _asStringObjectMap(feature['properties']);
    final address = _addressLine(properties);
    final name = _firstValue(properties, const ['name', 'street', 'city', 'district', 'state', 'country']) ?? address;
    if (name == null || name.isEmpty) return null;

    return PlaceResult(
      id: '${properties['osm_type'] ?? 'place'}:${properties['osm_id'] ?? feature['id'] ?? '$latitude,$longitude'}',
      name: name,
      address: address ?? name,
      coordinate: Wgs84Coordinate(latitude, longitude),
      province: _firstValue(properties, const ['state', 'province']),
      city: _firstValue(properties, const ['city', 'town', 'village', 'locality']),
      district: _firstValue(properties, const ['district', 'county', 'suburb']),
    );
  }

  MapAddress _parseAddress(Map<String, Object?> feature) {
    final properties = _asStringObjectMap(feature['properties']);
    return MapAddress(
      addressLine: _addressLine(properties),
      countryCode: _stringValue(properties['countrycode'])?.toLowerCase(),
      countryName: _stringValue(properties['country']),
      province: _firstValue(properties, const ['state', 'province']),
      city: _firstValue(properties, const ['city', 'town', 'village']),
      district: _firstValue(properties, const ['district', 'county', 'suburb']),
      township: _firstValue(properties, const ['locality', 'suburb']),
      street: _stringValue(properties['street']),
      streetNumber: _stringValue(properties['housenumber']),
    );
  }

  String? _addressLine(Map<String, Object?> properties) {
    final parts = <String>[];
    void add(Object? value) {
      final part = _stringValue(value);
      if (part != null && !parts.contains(part)) parts.add(part);
    }

    add(properties['name']);
    final street = _stringValue(properties['street']);
    final houseNumber = _stringValue(properties['housenumber']);
    if (street != null && houseNumber != null) {
      add('$houseNumber $street');
    } else {
      add(street);
    }
    add(properties['locality']);
    add(properties['district']);
    add(properties['city']);
    add(properties['county']);
    add(properties['state']);
    add(properties['country']);
    return parts.isEmpty ? null : parts.join(', ');
  }

  Map<String, Object?> _asStringObjectMap(Object? value) {
    if (value is! Map) return const {};
    return value.map((key, value) => MapEntry(key.toString(), value));
  }

  double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  String? _stringValue(Object? value) {
    final string = value?.toString().trim();
    return string == null || string.isEmpty ? null : string;
  }

  String? _firstValue(Map<String, Object?> values, List<String> keys) {
    for (final key in keys) {
      final value = _stringValue(values[key]);
      if (value != null) return value;
    }
    return null;
  }

  String? _supportedLanguageCode(String languageTag) {
    final languageCode = languageTag.split(RegExp('[-_]')).first.toLowerCase();
    return const {'de', 'en', 'fr'}.contains(languageCode) ? languageCode : null;
  }

  List<T>? _takeCached<T>(LinkedHashMap<String, List<T>> cache, String key) {
    final value = cache.remove(key);
    if (value != null) cache[key] = value;
    return value;
  }

  void _remember<T>(LinkedHashMap<String, List<T>> cache, String key, List<T> value) {
    cache[key] = value;
    if (cache.length > _cacheCapacity) cache.remove(cache.keys.first);
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
