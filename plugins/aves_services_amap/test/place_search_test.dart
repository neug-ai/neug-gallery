import 'package:aves_map/aves_map.dart';
import 'package:aves_services_platform/aves_services_platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.aves/amap_services');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('city-qualified query searches the city without the current map center', () async {
    Map<Object?, Object?>? arguments;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isConfigured') return true;
      arguments = call.arguments as Map<Object?, Object?>;
      return <Map<Object?, Object?>>[];
    });
    final service = PlatformMobileServices();
    await service.init();
    await service.searchPlaces(
      query: '春生饭店，泉州市',
      near: const Wgs84Coordinate(30.2741, 120.1551),
      languageTag: 'zh-CN',
      privacyAccepted: true,
    );
    expect(arguments?['query'], '春生饭店');
    expect(arguments?['city'], '泉州市');
    expect(arguments?.containsKey('latitudeWgs84'), false);
  });

  test('AMap authentication error reaches the picker', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isConfigured') return true;
      throw PlatformException(code: 'AMAP_POI_ERROR', details: 1008);
    });
    final service = PlatformMobileServices();
    await service.init();
    await expectLater(
      service.searchPlaces(query: '春生饭店', near: null, languageTag: 'zh-CN', privacyAccepted: true),
      throwsA(isA<PlatformException>().having((error) => error.details, 'details', 1008)),
    );
  });
}
