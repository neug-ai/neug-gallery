import 'package:aves/model/entry/entry.dart';
import 'package:aves/services/ios_photos.dart';
import 'package:aves/services/location/photon_location_service.dart';
import 'package:aves/widgets/face/caption_search_page.dart';
import 'package:aves/widgets/face/gallery_media.dart';
import 'package:aves/widgets/ios/photo_details.dart';
import 'package:aves/widgets/ios/photo_library_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('PhotoKit 坐标、实况照片和拍摄时间能映射到共用的相册记录', () {
    final photo = IosLibrary.fromAsset({
      'id': 101,
      'origin': 1,
      'uri': 'ph://fixture',
      'sourceMimeType': 'image/jpeg',
      'latitude': 24.91,
      'longitude': 118.58,
      'sourceDateTakenMillis': 1734580000000,
      'live': true,
    });
    expect(photo.catalogMetadata?.latitude, 24.91);
    expect(photo.catalogMetadata?.longitude, 118.58);
    expect(photo.catalogMetadata?.isMotionPhoto, isTrue);
    expect(photo.bestDate?.millisecondsSinceEpoch, 1734580000000);
  });

  testWidgets('系统未返回地址时仅在允许后查询 Photon，关闭后不再发送坐标', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var apple = false;
    messenger.setMockMethodCallHandler(iosPhotos, (call) async => apple ? {'locality': 'Apple City'} : null);
    addTearDown(() => messenger.setMockMethodCallHandler(iosPhotos, null));
    final library = IosLibrary();
    addTearDown(library.eventBus.destroy);
    AvesEntry photo() => IosLibrary.fromAsset({'id': 1, 'uri': 'ph://test', 'origin': 1, 'sourceMimeType': 'image/jpeg', 'latitude': 43.62, 'longitude': -70.21});
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      expect(request.url.queryParameters['lat'], '43.62');
      expect(request.url.queryParameters['lon'], '-70.21');
      return http.Response('{"features":[{"properties":{"city":"Cape Elizabeth","state":"Maine","countrycode":"us"}}]}', 200);
    });
    addTearDown(client.close);
    await library.resolve(photo());
    expect(calls, 0);
    library.setPhoton(PhotonLocationService(userAgent: 'test', client: client));
    final resolved = photo();
    await library.resolve(resolved);
    expect(resolved.addressDetails?.locality, 'Cape Elizabeth');
    expect(resolved.addressDetails?.countryCode, 'US');
    expect(calls, 1);
    apple = true;
    final preferred = photo();
    await library.resolve(preferred);
    expect(preferred.addressDetails?.locality, 'Apple City');
    library.setPhoton(null);
    apple = false;
    final disabled = photo();
    await library.resolve(disabled);
    expect(disabled.addressDetails, isNull);
    expect(calls, 1);
  });

  testWidgets('未授权相册时也可以查看 Aves 署名和开源许可入口', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(iosPhotos, (call) async => throw PlatformException(code: 'permission'));
    addTearDown(() => messenger.setMockMethodCallHandler(iosPhotos, null));
    await tester.pumpWidget(const IosAvesApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关于 NeuG Gallery'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Thibault Deckers'), findsOneWidget);
    expect(find.textContaining('github.com/deckerst/aves'), findsOneWidget);
    expect(find.byType(AboutDialog), findsOneWidget);
  });

  testWidgets('备用地点查询必须主动开启，可随时关闭', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(iosPhotos, (call) async => []);
    addTearDown(() => messenger.setMockMethodCallHandler(iosPhotos, null));
    await tester.pumpWidget(const IosAvesApp());
    await tester.pumpAndSettle();
    for (final choice in ['取消', '允许']) {
      await tester.tap(find.byTooltip('启用备用地点查询'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('关闭备用地点查询'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('启用备用地点查询'), findsOneWidget);
  });

  testWidgets('取消位置编辑不写入，确认后仅修改选中的两张照片', (tester) async {
    final photos = [
      for (final id in [1, 2]) IosLibrary.fromAsset({'id': id, 'origin': 1, 'uri': 'ph://$id', 'sourceMimeType': 'image/jpeg'}),
    ];
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(iosPhotos, (call) async {
      calls.add(call);
      if (call.method == 'pickLocation') return {'latitude': 24.91, 'longitude': 118.58};
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(iosPhotos, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(onPressed: () => performPhotoAction(context, 'location', photos), child: const Text('编辑')),
        ),
      ),
    );
    for (final choice in ['取消', '确认']) {
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    expect(calls.map((call) => call.method), ['pickLocation', 'pickLocation', 'edit']);
    expect(calls.last.arguments['uris'], ['ph://1', 'ph://2']);
    expect(calls.last.arguments['latitude'], 24.91);
    expect(calls.last.arguments['longitude'], 118.58);
  });

  testWidgets('提交中文搜索后显示描述，点结果打开对应的系统照片', (tester) async {
    final photo = AvesEntry.fromMap({'uri': 'ph://tower/L0/001', 'origin': 1, 'sourceMimeType': 'image/jpeg'});
    AvesEntry? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: CaptionSearchPage(
          search: (term) async => [if (term == '灯塔') (photo: photo, caption: '海边有一座红色灯塔。')],
          thumbnail: (_, _) => const SizedBox(),
          openPhoto: (_, _, item) => opened = item,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '灯塔');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('海边有一座红色灯塔。'));
    expect(opened?.uri, photo.uri);
  });

  testWidgets('批量复制地点时按原坐标写入，不用地名重新定位', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    MethodCall? edit;
    messenger.setMockMethodCallHandler(iosPhotos, (call) async {
      if (call.method == 'list') {
        return [
          for (final id in [1, 2, 3])
            {
              'id': id,
              'origin': 1,
              'uri': 'ph://$id',
              'sourceMimeType': 'image/jpeg',
              if (id == 3) ...{'latitude': 24.916817, 'longitude': 118.582144},
            },
        ];
      }
      if (call.method == 'edit') edit = call;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(iosPhotos, null));
    await tester.pumpWidget(const IosAvesApp());
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(PhotoKitImage).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PhotoKitImage).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('调整地点'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从其他照片复制地点'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PhotoKitImage).last);
    await tester.pumpAndSettle();
    expect(edit, isNull);
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(edit!.arguments['uris'], ['ph://1', 'ph://2']);
    expect(edit!.arguments['latitude'], 24.916817);
    expect(edit!.arguments['longitude'], 118.582144);
  });

  testWidgets('Aves 只展示系统允许读取的照片，撤销授权后清空页面', (tester) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    const channel = MethodChannel('aves/ios/photos');
    final messenger = tester.binding.defaultBinaryMessenger;
    var allowed = true;
    var visible = true;
    final previewRequests = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'list') {
        if (!allowed) throw PlatformException(code: 'permission');
        return [
          if (visible) {'id': 1, 'origin': 1, 'uri': 'ph://example/L0/001', 'sourceMimeType': 'image/jpeg', 'title': '相册中的照片.jpg'},
        ];
      }
      if (call.method == 'image') {
        previewRequests.add((call.arguments as Map)['uri'] as String);
        return null;
      }
      throw UnsupportedError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const IosAvesApp());
    await tester.pumpAndSettle();
    expect(find.text('NeuG Gallery'), findsOneWidget);
    expect(previewRequests, ['ph://example/L0/001']);
    await tester.tap(find.byTooltip('搜索照片描述'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    visible = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('系统相册中还没有可供 NeuG Gallery 访问的照片。'), findsOneWidget);
    allowed = false;
    await tester.tap(find.byTooltip('刷新系统相册'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请在 iOS 设置中允许'), findsOneWidget);
  });
}
