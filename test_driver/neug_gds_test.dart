import 'dart:convert';

import 'package:flutter_driver/flutter_driver.dart';
import 'package:test/test.dart';

void main() {
  test('内置 GDS 在首次打开和重开数据库后均可查询', () async {
    final driver = await FlutterDriver.connect();
    try {
      final result = jsonDecode(await driver.requestData('gds')) as Map<String, dynamic>;
      const expected = {
        'bfs': [
          ['0', '0'],
          ['1', '1'],
          ['2', '1'],
          ['3', '2'],
          ['4', '-1'],
        ],
        'wcc': [
          ['0', '0'],
          ['1', '0'],
          ['2', '0'],
          ['3', '0'],
          ['4', '4'],
        ],
      };
      expect(result['first'], expected);
      expect(result['reopened'], expected);
      expect(result['rejectedExternal'], isTrue);
    } finally {
      await driver.close();
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
