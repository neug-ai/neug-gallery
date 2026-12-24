import 'dart:convert';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';
import 'package:test/test.dart';

void main() {
  test('iOS 系统相册、人脸索引、同框筛选和描述重开', () async {
    final driver = await FlutterDriver.connect();
    try {
      final result = jsonDecode(await driver.requestData('gallery')) as Map;
      stdout.writeln(result);
      expect(result['people'], greaterThanOrEqualTo(2));
      expect(result['errors'], 0);
      for (final key in ['sameCount', 'exactIntersection', 'emptyIntersection', 'bothNames', 'matches', 'hidden', 'fts', 'cover']) {
        expect(result[key], isTrue, reason: key);
      }
      await driver.runUnsynchronized(() async {
        await driver.tap(find.text('图集'), timeout: const Duration(seconds: 12));
        await driver.waitFor(find.text('测试甲'));
        await driver.tap(find.text('探索'));
        await driver.tap(find.byValueKey('open-photo-filter'), timeout: const Duration(seconds: 15));
        await driver.waitFor(find.text('查找照片'));
        await driver.tap(find.byValueKey('filter-people'));
        await driver.enterText('测试甲，测试乙');
        await driver.tap(find.text('查找照片'));
        await driver.waitFor(find.text('找到 ${result['total']} 张照片'), timeout: const Duration(seconds: 15));
      }, timeout: const Duration(seconds: 30));
    } finally {
      await driver.close();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
