import 'dart:async';
import 'dart:convert';

import 'package:aves/services/location/photon_location_service.dart';
import 'package:aves_map/aves_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('PhotonLocationService', () {
    test('parses overseas search results as WGS84 coordinates', () async {
      late http.Request capturedRequest;
      final client = MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'type': 'FeatureCollection',
            'features': [
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'Point',
                  'coordinates': [139.767125, 35.681236],
                },
                'properties': {
                  'osm_type': 'N',
                  'osm_id': 2,
                  'name': 'Tokyo Station',
                  'city': 'Tokyo',
                  'state': 'Tokyo',
                  'country': 'Japan',
                  'countrycode': 'JP',
                },
              },
            ],
          }),
          200,
        );
      });
      final service = PhotonLocationService(
        client: client,
        userAgent: 'app.aves.china/test',
      );

      final places = await service.searchPlaces(
        query: 'Tokyo Station',
        languageTag: 'en-US',
        privacyAccepted: true,
      );

      expect(capturedRequest.url.path, '/api/');
      expect(capturedRequest.url.queryParameters['q'], 'Tokyo Station');
      expect(capturedRequest.url.queryParameters['lang'], 'en');
      expect(capturedRequest.headers['User-Agent'], 'app.aves.china/test');
      expect(places, hasLength(1));
      expect(places.single.name, 'Tokyo Station');
      expect(places.single.coordinate, const Wgs84Coordinate(35.681236, 139.767125));
      expect(places.single.city, 'Tokyo');
      service.dispose();
    });

    test('parses and caches reverse geocoding results', () async {
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        return http.Response(
          jsonEncode({
            'type': 'FeatureCollection',
            'features': [
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'Point',
                  'coordinates': [-122.4783, 37.8199],
                },
                'properties': {
                  'name': 'Golden Gate Bridge',
                  'street': 'Golden Gate Bridge',
                  'city': 'San Francisco',
                  'state': 'California',
                  'country': 'United States',
                  'countrycode': 'US',
                },
              },
            ],
          }),
          200,
        );
      });
      final service = PhotonLocationService(
        client: client,
        userAgent: 'app.aves.china/test',
      );
      const coordinate = Wgs84Coordinate(37.8199, -122.4783);

      final first = await service.reverseGeocode(
        coordinate: coordinate,
        languageTag: 'en',
        privacyAccepted: true,
      );
      final second = await service.reverseGeocode(
        coordinate: coordinate,
        languageTag: 'en',
        privacyAccepted: true,
      );

      expect(requestCount, 1);
      expect(second, first);
      expect(first.single.city, 'San Francisco');
      expect(first.single.countryCode, 'us');
      expect(first.single.street, 'Golden Gate Bridge');
      service.dispose();
    });

    test('uses Photon default language for unsupported app locales', () async {
      late http.Request capturedRequest;
      final client = MockClient((request) async {
        capturedRequest = request;
        return http.Response(jsonEncode({'type': 'FeatureCollection', 'features': const []}), 200);
      });
      final service = PhotonLocationService(
        client: client,
        userAgent: 'app.aves.china/test',
      );

      await service.searchPlaces(
        query: 'Sydney',
        languageTag: 'zh-CN',
        privacyAccepted: true,
      );

      expect(capturedRequest.url.queryParameters, isNot(contains('lang')));
      service.dispose();
    });

    test('search is not queued behind an earlier reverse lookup', () async {
      final reverseCompleter = Completer<http.Response>();
      final client = MockClient((request) async {
        if (request.url.path == '/reverse') return reverseCompleter.future;
        return http.Response(jsonEncode({'type': 'FeatureCollection', 'features': const []}), 200);
      });
      final service = PhotonLocationService(
        client: client,
        userAgent: 'app.aves.china/test',
        requestTimeout: const Duration(milliseconds: 50),
      );

      final reverseFuture = service.reverseGeocode(
        coordinate: const Wgs84Coordinate(30.2741, 120.1551),
        languageTag: 'zh-CN',
        privacyAccepted: true,
      );
      final places = await service.searchPlaces(
        query: 'Sydney',
        languageTag: 'en',
        privacyAccepted: true,
      );

      expect(places, isEmpty);
      expect(await reverseFuture, isEmpty);
      service.dispose();
    });

    test('does not call the network before privacy terms are accepted', () async {
      final client = MockClient((request) async => throw StateError('unexpected request'));
      final service = PhotonLocationService(
        client: client,
        userAgent: 'app.aves.china/test',
      );

      final places = await service.searchPlaces(
        query: 'Sydney Opera House',
        languageTag: 'en',
        privacyAccepted: false,
      );

      expect(places, isEmpty);
      service.dispose();
    });
  });
}
