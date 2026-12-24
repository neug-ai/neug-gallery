import 'dart:convert';

import 'package:flutter_driver/flutter_driver.dart';
import 'package:test/test.dart';

void main() {
  test('照片描述全文索引支持中文分词、增删改和数据库重开', () async {
    final driver = await FlutterDriver.connect();
    try {
      expect(jsonDecode(await driver.requestData('fts')), {
        'tags': ['Beach holiday'],
        'existing': ['photo:1'],
        'inserted': ['photo:1', 'photo:2'],
        'updated': ['photo:2'],
        'reopened': ['photo:1'],
        'retained': ['photo:2'],
        'deleted': [],
      });
    } finally {
      await driver.close();
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
