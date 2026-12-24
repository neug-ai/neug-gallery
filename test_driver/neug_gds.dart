import 'dart:convert';
import 'dart:io';

import 'package:aves/model/db/neug_store.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_driver/driver_extension.dart';
import 'package:neug/neug.dart';

void main() {
  enableFlutterDriverExtension(handler: (_) => checkGds());
  runApp(const SizedBox.shrink());
}

Future<String> checkGds() async {
  final directory = await Directory.systemTemp.createTemp('aves-gds-');
  final store = NeugStore(directory: '${directory.path}/db');

  Future<Map<String, Object?>> readGraph() async => {
    'bfs': await store.query(
      "CALL bfs('sample', {source: '0', directed: true, concurrency: 2}) "
      'YIELD node, distance RETURN node.id AS id, distance ORDER BY id',
    ),
    'wcc': await store.query(
      "CALL wcc('sample', {concurrency: 2}) "
      'YIELD node, comp RETURN node.id AS id, comp ORDER BY id',
    ),
  };

  try {
    await store.init();
    await store.query('CREATE REL TABLE knows(FROM Person TO Person)');
    for (var id = 0; id < 5; id++) {
      await store.query(r'CREATE (:Person {id: $id})', params: {'id': id});
    }
    for (final (from, to) in [(0, 1), (0, 2), (1, 3), (2, 3)]) {
      await store.query(r'MATCH (a:Person {id: $a}), (b:Person {id: $b}) CREATE (a)-[:knows]->(b)', params: {'a': from, 'b': to});
    }
    await store.query("CALL project_graph('sample', ['Person'], {'[Person, knows, Person]': ''})");
    final first = await readGraph();
    await store.query('LOAD GDS');
    await store.query('LOAD gds');

    var rejectedExternal = false;
    try {
      await store.query('LOAD missing_test_extension');
    } on NeugException catch (error) {
      rejectedExternal = error.message.contains('unavailable in lite mode');
    }
    await store.close();
    await store.init();
    return jsonEncode({'first': first, 'reopened': await readGraph(), 'rejectedExternal': rejectedExternal});
  } finally {
    await store.close();
    await directory.delete(recursive: true);
  }
}
