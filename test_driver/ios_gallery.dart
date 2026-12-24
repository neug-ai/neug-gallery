import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:aves/main_china.dart' as gallery;
import 'package:aves/model/db/neug_store.dart';
import 'package:aves/model/explore/photo_labels.dart';
import 'package:aves/model/explore/photo_search_repository.dart';
import 'package:aves/model/face/face_index.dart';
import 'package:aves/services/ios_photos.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_driver/driver_extension.dart';

Future<void> main() async {
  enableFlutterDriverExtension(handler: (_) => checkGallery());
  await gallery.main();
  if (Platform.isIOS && const bool.fromEnvironment('GALLERY_TEST_LIBRARY') && !(await DeviceInfoPlugin().iosInfo).isPhysicalDevice) {
    final uri = (await Service.getInfo()).serverUri;
    if (uri != null) await File('${Directory.systemTemp.path}/gallery.vm').writeAsString(uri.toString());
  }
}

// Use only on a dedicated simulator. No API key or cloud service is needed.
Future<String> checkGallery() async {
  if (!Platform.isIOS || (await DeviceInfoPlugin().iosInfo).isPhysicalDevice || !const bool.fromEnvironment('GALLERY_TEST_LIBRARY')) {
    throw StateError('请使用独立测试模拟器并传入 GALLERY_TEST_LIBRARY=true');
  }
  final photos = await IosLibrary.list();
  final source = IosLibrary()..replace(photos);
  try {
    await faceIndex.scan(source);
    final albums = faceIndex.albums;
    if (faceIndex.errors > 0) throw StateError('人脸扫描失败，照片 ${photos.length}，错误 ${faceIndex.errors}');
    final pairs = [
      for (final photo in photos)
        if (albums.where((a) => a.photos.contains(photo)).length >= 2) photo,
    ];
    if (pairs.isEmpty) throw StateError('需要至少一张清晰的双人合影。读取 ${photos.length} 张，识别 ${albums.length} 组。');
    final pair = pairs.first;
    final people = albums.where((album) => album.photos.contains(pair)).take(2).toList();
    await faceIndex.rename(people.first.id, '测试甲');
    await faceIndex.rename(people.last.id, '测试乙');
    final repository = NeugPhotoSearchRepository(source, resolvePersonPlaces: false);
    const labels = PhotoLabelsStore();
    await labels.save(pair, const PhotoLabels(['合影'], '海边有一座红色灯塔'));
    await neugStore.close();
    await neugStore.init();
    final hits = await labels.searchCaptions('灯塔', () => photos);
    final matching = await repository.searchPhotos(people: ['测试甲', '测试乙'], tag: '合影');
    final together = await repository.searchPhotos(people: ['测试甲', '测试乙']);
    final expected = people.first.photos.toSet().intersection(people.last.photos.toSet()).map((photo) => photo.id).toSet();
    final actual = together.groups.expand((group) => group.photos).map((photo) => photo.id).toSet();
    final noMatch = await repository.searchPhotos(people: ['测试甲', '不存在的测试人物']);
    final names = await repository.namedPeople();
    final count = faceIndex.albums.length;
    await faceIndex.scan(source);
    final excluded = IosLibrary()..replace(photos.where((item) => item.uri != pair.uri).toList());
    final limited = await NeugPhotoSearchRepository(excluded, resolvePersonPlaces: false).searchPhotos(people: ['测试甲', '测试乙'], tag: '合影');
    excluded.eventBus.destroy();
    return jsonEncode({
      'photos': photos.length,
      'people': count,
      'total': expected.length,
      'exactIntersection': actual.length == expected.length && actual.containsAll(expected),
      'emptyIntersection': noMatch.groups.isEmpty,
      'errors': faceIndex.errors,
      'sameCount': faceIndex.albums.length == count,
      'bothNames': names.contains('测试甲') && names.contains('测试乙'),
      'matches': matching.groups.expand((g) => g.photos).any((match) => match.id == pair.id),
      'hidden': limited.groups.isEmpty,
      'fts': hits.any((hit) => hit.photo.uri == pair.uri),
      'cover': await File(people.first.coverPath!).exists(),
    });
  } finally {
    source.eventBus.destroy();
  }
}
