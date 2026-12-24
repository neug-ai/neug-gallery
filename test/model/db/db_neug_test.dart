import 'dart:io';

import 'package:aves/model/db/db_neug.dart';
import 'package:aves/model/db/neug_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SqflitePlugin.registerWith();

  test('media cache supports concurrent long-text operations, reopen, and clear', () async {
    final directory = await Directory.systemTemp.createTemp('aves-media-db-');
    const channel = MethodChannel('com.tekartik.sqflite');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // Mock only the Android directory lookup; database operations use the real
    // NeuG library.
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getDatabasesPath') return directory.path;
      throw UnsupportedError(call.method);
    });
    try {
      final database = NeugLocalMediaDb();
      await database.init();
      final message = '照片😀和很长的业务日志' * 100;
      await Future.wait([
        database.addDebugLog(message),
        database.addDebugLog('第二条'),
        database.loadAllDebugLog(),
      ]);
      expect(await database.loadAllDebugLog(), [message, '第二条']);

      await neugStore.close();
      final reopened = NeugLocalMediaDb();
      await reopened.init();
      await reopened.addDebugLog('重开后追加');
      expect(await reopened.loadAllDebugLog(), [message, '第二条', '重开后追加']);

      await Future.wait([reopened.clearDebugLog(), reopened.loadAllDebugLog()]);
      expect(await reopened.loadAllDebugLog(), isEmpty);
    } finally {
      await neugStore.close();
      messenger.setMockMethodCallHandler(channel, null);
      await directory.delete(recursive: true);
    }
  });
}
