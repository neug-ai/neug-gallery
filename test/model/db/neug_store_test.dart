import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aves/model/db/neug_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neug/neug.dart';

void main() {
  test('preserve the existing chunk format for long UTF-8 text', () {
    final original = '${'照片😀' * 1500}${'x' * 5000}';
    final chunks = splitNeugString(original);
    expect(chunks.length, greaterThan(2));
    expect(chunks.every((chunk) => utf8.encode(chunk).length <= 200), isTrue);
    expect(chunks.join(), original);
  });

  group('use the real NeuG library through the shared Dart SDK', () {
    late Directory directory;
    late NeugStore store;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('aves-neug-');
      store = NeugStore(directory: '${directory.path}/db');
      await Future.wait([store.init(), store.init()]);
    });

    tearDown(() async {
      await store.close();
      await directory.delete(recursive: true);
    });

    Future<List<String>> tags() async => [
      for (final row in await store.query('MATCH (:Photo {uri:"photo:1"})-[:HAS_TAG]->(t:Tag) RETURN t.name ORDER BY t.name')) row.single!,
    ];

    test('create schema, write parameters, preserve string results, and reopen', () async {
      const name = "小明 O'Connor😀";
      await store.query(r'CREATE (:Person {id:$id,name:$name});', params: {'id': 7, 'name': name});
      expect(await store.nextId('Person'), 8);
      expect(await store.query('RETURN 7, true, CAST(NULL,"STRING");'), [
        ['7', 'true', null],
      ]);
      await Future.wait([store.close(), store.close()]);
      await store.init();
      expect(await store.query('MATCH (p:Person {id:7}) RETURN p.name;'), [
        [name],
      ]);
    });

    test('application helpers share a transaction and roll back async failures', () async {
      await store.query('CREATE (:Photo {uri:"photo:1"});');
      await store.transaction(() async => store.replacePhotoTags('photo:1', ['旧标签']));
      final failure = StateError('业务失败');
      await expectLater(
        store.transaction(() async {
          await store.replacePhotoTags('photo:1', ['新标签']);
          expect(await tags(), ['新标签']);
          await Future<void>.delayed(Duration.zero);
          throw failure;
        }),
        throwsA(same(failure)),
      );
      expect(await tags(), ['旧标签']);
      await store.transaction(() async => store.replacePhotoTags('photo:1', ['已提交']));
      expect(await tags(), ['已提交']);
    });

    test('external queries wait for the entire async transaction', () async {
      final entered = Completer<void>();
      final proceed = Completer<void>();
      final transaction = store.transaction(() async {
        await store.query('CREATE (:Person {id:1,name:"first"});');
        entered.complete();
        await proceed.future;
        await store.query('MATCH (p:Person {id:1}) SET p.name="second";');
      });
      await entered.future;
      final outside = store.query('MATCH (p:Person {id:1}) RETURN p.name;');
      proceed.complete();
      await transaction;
      expect(await outside, [
        ['second'],
      ]);
    });

    test('writes wait for chunked reads and reads reuse an existing transaction', () async {
      await store.transaction(() async {
        await store.query('CREATE (:Record {id:"r",payload:"first:"});');
        await store.query('CREATE (:RecordPart {id:"part",payload:"old"});');
        await store.query('MATCH (r:Record {id:"r"}),(p:RecordPart {id:"part"}) CREATE (r)-[:HAS_PART]->(p);');
      });
      final entered = Completer<void>();
      final proceed = Completer<void>();
      final reading = store.readTransaction(() async {
        final first = (await store.query('MATCH (r:Record {id:"r"}) RETURN r.payload;')).single.single!;
        entered.complete();
        await proceed.future;
        final part = (await store.query('MATCH (:Record {id:"r"})-[:HAS_PART]->(p:RecordPart) RETURN p.payload;')).single.single!;
        return '$first$part';
      });
      await entered.future;
      final writing = store.transaction(() async {
        await store.query('MATCH (r:Record {id:"r"}) SET r.payload="second:";');
        await store.query('MATCH (p:RecordPart {id:"part"}) SET p.payload="new";');
        return store.readTransaction(() async => (await store.query('MATCH (p:RecordPart {id:"part"}) RETURN p.payload;')).single.single);
      });
      proceed.complete();
      expect(await reading, 'first:old');
      expect(await writing, 'new');
      await expectLater(store.readTransaction(() async => store.query('CREATE (:Person {id:99});')), throwsA(isA<NeugException>()));
    });

    test('close waits for transaction helpers and rejects new queries', () async {
      final entered = Completer<void>();
      final proceed = Completer<void>();
      final transaction = store.transaction(() async {
        entered.complete();
        await proceed.future;
        await store.query('CREATE (:Person {id:1,name:"saved"});');
      });
      await entered.future;
      final closing = store.close();
      await expectLater(store.query('RETURN 1;'), throwsStateError);
      proceed.complete();
      await transaction;
      await closing;
      await store.init();
      expect(await store.query('MATCH (p:Person) RETURN p.name;'), [
        ['saved'],
      ]);
    });

    test('close during initialization releases the database and allows reopen', () async {
      final other = NeugStore(directory: '${directory.path}/other');
      try {
        final opening = other.init();
        final closing = other.close();
        await Future.wait([opening, closing]);
        await other.init();
        expect(await other.query('RETURN 1;'), [
          ['1'],
        ]);
      } finally {
        await other.close();
      }
    });

    test('retry opening after resolving the failure', () async {
      final file = await File('${directory.path}/blocked').writeAsString('block');
      final other = NeugStore(directory: file.path);
      try {
        await expectLater(other.init(), throwsA(isA<NeugException>()));
        await file.delete();
        await other.init();
        expect(await other.query('RETURN 1;'), [
          ['1'],
        ]);
      } finally {
        await other.close();
      }
    });

    test('retain referenced photos and clean faces and orphan tags after unlinking', () async {
      await store.transaction(() async {
        await store.query('CREATE (:Record {id:"record:1"});');
        await store.query('CREATE (:Photo {uri:"photo:1"});');
        await store.query('CREATE (:Person {id:3});');
        await store.query('CREATE (:Face {id:10,uri:"photo:1",personId:3});');
        await store.query('MATCH (r:Record {id:"record:1"}),(p:Photo {uri:"photo:1"}) CREATE (r)-[:MEDIA_PHOTO]->(p);');
        await store.query('MATCH (p:Photo {uri:"photo:1"}),(f:Face {id:10}) CREATE (p)-[:HAS_FACE]->(f);');
        await store.query('MATCH (f:Face {id:10}),(p:Person {id:3}) CREATE (f)-[:IDENTIFIES]->(p);');
        await store.replacePhotoTags('photo:1', ['海边']);
      });
      expect(await store.nextId('Face'), 11);
      expect(await store.transaction(() async => store.deletePhotoIfUnreferenced('photo:1')), isEmpty);
      final removed = await store.transaction(() async {
        await store.query('MATCH (r:Record {id:"record:1"}) DETACH DELETE r;');
        return store.deletePhotoIfUnreferenced('photo:1');
      });
      expect(removed, [10]);
      for (final label in ['Photo', 'Face', 'Person', 'Tag']) {
        expect(await store.query('MATCH (n:$label) RETURN count(n);'), [
          ['0'],
        ]);
      }
    });

    test('reject missing parameters, nested transactions, and close inside a transaction without losing the connection', () async {
      await expectLater(store.query(r'MATCH (p:Person {id:$id}) RETURN p.name;'), throwsA(isA<NeugException>()));
      await expectLater(store.transaction(() async => store.transaction(() async => 1)), throwsStateError);
      await expectLater(store.transaction(() async => store.close()), throwsStateError);
      expect(await store.query('RETURN 1;'), [
        ['1'],
      ]);
    });
  });
}
