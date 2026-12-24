import 'dart:async';
import 'dart:convert';

import 'package:aves/locale/aves_locale.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/location.dart';
import 'package:aves/model/metadata/address.dart';
import 'package:aves/model/metadata/catalog.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/location/photon_location_service.dart';
import 'package:aves_map/aves_map.dart';
import 'package:aves_services/aves_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../common.dart';
import '../fake/db.dart';
import '../fake/media_fetch_service.dart';
import '../fake/media_store_service.dart';

class _FakeMobileServices extends Fake implements MobileServices {
  int reverseGeocodeCallCount = 0;
  Completer<List<MapAddress>>? reverseGeocodeCompleter;
  List<MapAddress> reverseGeocodeResults = const [
    MapAddress(
      addressLine: '浙江省杭州市西湖区',
      countryName: '中国',
      province: '浙江省',
      city: '杭州市',
      district: '西湖区',
    ),
  ];

  @override
  bool get supportsReverseGeocoding => true;

  @override
  Future<List<MapAddress>> reverseGeocode({
    required Wgs84Coordinate coordinate,
    required String languageTag,
    required bool privacyAccepted,
  }) async {
    reverseGeocodeCallCount++;
    final completer = reverseGeocodeCompleter;
    if (completer != null) return completer.future;
    return reverseGeocodeResults;
  }
}

void main() {
  late _FakeMobileServices fakeMobileServices;
  final testLocale = AvesLocale(
    languageTag: 'zh-CN',
    calendar: ACalendar.gregorian,
    forceWesternArabicNumerals: false,
  );

  setUpAll(() async {
    await setUpAllServices();
    fakeMobileServices = _FakeMobileServices();
    getIt.registerSingleton<MobileServices>(fakeMobileServices);
  });

  setUp(() async {
    await setUpServices();
    settings.hasAcceptedTerms = true;
    fakeMobileServices.reverseGeocodeCallCount = 0;
    fakeMobileServices.reverseGeocodeCompleter = null;
    fakeMobileServices.reverseGeocodeResults = const [
      MapAddress(
        addressLine: '浙江省杭州市西湖区',
        countryName: '中国',
        province: '浙江省',
        city: '杭州市',
        district: '西湖区',
      ),
    ];
    (localMediaDb as FakeAvesDb).resetAddressTracking();
    (mediaFetchService as FakeMediaFetchService).entries = {};
  });

  tearDownAll(tearDownAllServices);

  test('successful address persistence prevents repeated lookup and write', () async {
    final entry = FakeMediaStoreService.newImage('/storage/emulated/0/DCIM/Camera', 'image');
    entry.catalogMetadata = CatalogMetadata(
      id: entry.id,
      latitude: 30.2741,
      longitude: 120.1551,
    );

    final first = entry.findAddressLine(geocoderLocale: testLocale);
    final concurrent = entry.findAddressLine(geocoderLocale: testLocale);
    expect(await Future.wait([first, concurrent]), everyElement('浙江省杭州市西湖区'));

    expect(await entry.findAddressLine(geocoderLocale: testLocale), '浙江省杭州市西湖区');
    expect(fakeMobileServices.reverseGeocodeCallCount, 1);

    final db = localMediaDb as FakeAvesDb;
    expect(db.updateAddressCallCount, 1);
    expect(db.lastUpdatedAddress?.addressLine, '浙江省杭州市西湖区');
  });

  test('address refresh invalidates the value derived from old coordinates', () async {
    final entry = FakeMediaStoreService.newImage('/storage/emulated/0/DCIM/Camera', 'image');
    entry.catalogMetadata = CatalogMetadata(
      id: entry.id,
      latitude: 30.2741,
      longitude: 120.1551,
    );
    await entry.findAddressLine(geocoderLocale: testLocale);
    expect(entry.addressDetails?.addressLine, isNotNull);

    (mediaFetchService as FakeMediaFetchService).entries = {entry};
    await entry.refresh(
      background: false,
      persist: false,
      dataTypes: {EntryDataType.address},
    );

    expect(entry.addressDetails, isNull);
  });

  test('falls back to Photon when AMap has no overseas address', () async {
    // The Android SDK can report a successful reverse-geocode operation while
    // returning an address object whose fields are all empty overseas.
    fakeMobileServices.reverseGeocodeResults = const [MapAddress()];
    var photonRequestCount = 0;
    final photonService = PhotonLocationService(
      client: MockClient((request) async {
        photonRequestCount++;
        return http.Response(
          jsonEncode({
            'type': 'FeatureCollection',
            'features': [
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'Point',
                  'coordinates': [151.2545994, -33.9195302],
                },
                'properties': {
                  'name': 'Brook Street',
                  'district': 'Coogee',
                  'city': 'Sydney',
                  'state': 'New South Wales',
                  'country': 'Australia',
                  'countrycode': 'AU',
                },
              },
            ],
          }),
          200,
        );
      }),
      userAgent: 'app.aves.china/test',
    );
    final entry = FakeMediaStoreService.newImage('/storage/emulated/0/DCIM/Camera', 'sydney');
    entry.catalogMetadata = CatalogMetadata(
      id: entry.id,
      latitude: -33.9196529,
      longitude: 151.254951,
    );

    final first = await entry.findAddressLine(
      geocoderLocale: testLocale,
      usePhotonFallback: true,
      photonService: photonService,
    );
    final cached = await entry.findAddressLine(
      geocoderLocale: testLocale,
      usePhotonFallback: true,
      photonService: photonService,
    );

    expect(first, contains('Brook Street'));
    expect(cached, first);
    expect(fakeMobileServices.reverseGeocodeCallCount, 1);
    expect(photonRequestCount, 1);
    expect((localMediaDb as FakeAvesDb).updateAddressCallCount, 1);
    expect(entry.addressDetails?.countryCode, 'AU');
    expect(entry.addressDetails?.locality, 'Sydney');
    expect(entry.addressDetails?.adminArea, 'New South Wales');
    photonService.dispose();
  });

  test('restored database address avoids network lookup and another write', () async {
    final entry = FakeMediaStoreService.newImage('/storage/emulated/0/DCIM/Camera', 'cached');
    entry
      ..catalogMetadata = CatalogMetadata(
        id: entry.id,
        latitude: -33.9196529,
        longitude: 151.254951,
      )
      ..addressDetails = AddressDetails.fromMap({
        'id': entry.id,
        'addressLine': 'Brook Street, Coogee, Sydney, Australia',
        'countryCode': 'AU',
        'countryName': 'Australia',
        'adminArea': 'Sydney',
        'locality': 'Coogee',
      });

    expect(
      await entry.findAddressLine(
        geocoderLocale: testLocale,
        usePhotonFallback: true,
      ),
      'Brook Street, Coogee, Sydney, Australia',
    );
    expect(fakeMobileServices.reverseGeocodeCallCount, 0);
    expect((localMediaDb as FakeAvesDb).updateAddressCallCount, 0);
  });

  test('GPS change during a cache write cannot leave the old address in the database', () async {
    final db = localMediaDb as FakeAvesDb;
    final writeStarted = Completer<void>();
    final releaseFirstWrite = Completer<void>();
    AddressDetails? storedAddress;
    db.onUpdateAddress = (id, address) async {
      storedAddress = address;
      if (db.updateAddressCallCount == 1) {
        writeStarted.complete();
        await releaseFirstWrite.future;
      }
    };

    final entry = FakeMediaStoreService.newImage('/storage/emulated/0/DCIM/Camera', 'moving');
    entry.catalogMetadata = CatalogMetadata(
      id: entry.id,
      latitude: 30.2741,
      longitude: 120.1551,
    );

    final lookup = entry.findAddressLine(geocoderLocale: testLocale);
    await writeStarted.future;
    entry
      ..addressDetails = null
      ..catalogMetadata = CatalogMetadata(
        id: entry.id,
        latitude: -33.9196529,
        longitude: 151.254951,
      );
    releaseFirstWrite.complete();

    expect(await lookup, isNull);
    expect(storedAddress, isNull);
    expect(entry.addressDetails, isNull);
    expect(db.updateAddressCallCount, 2);
  });

  test('late result from an invalidated address request is not persisted', () async {
    final entry = FakeMediaStoreService.newImage('/storage/emulated/0/DCIM/Camera', 'image');
    entry.catalogMetadata = CatalogMetadata(
      id: entry.id,
      latitude: 30.2741,
      longitude: 120.1551,
    );
    final completer = Completer<List<MapAddress>>();
    fakeMobileServices.reverseGeocodeCompleter = completer;

    final lookup = entry.findAddressLine(geocoderLocale: testLocale);
    entry.addressDetails = null;
    completer.complete(const [MapAddress(addressLine: '旧地址')]);

    expect(await lookup, isNull);
    expect(entry.addressDetails, isNull);
    expect((localMediaDb as FakeAvesDb).updateAddressCallCount, 0);
  });
}
