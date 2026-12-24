import 'dart:convert';
import 'dart:io';

import 'package:aves/model/db/neug_store.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_driver/driver_extension.dart';

void main() {
  enableFlutterDriverExtension(handler: (_) => checkFts());
  runApp(const SizedBox.shrink());
}

Future<String> checkFts() async {
  final directory = await Directory.systemTemp.createTemp('aves-fts-');
  final store = NeugStore(directory: '${directory.path}/db');

  Future<void> addCaption(String uri, String text) async {
    await store.query(r'CREATE (:LocalPhotoCaption {uri: $uri, text: $text})', params: {'uri': uri, 'text': text});
  }

  Future<List<String>> search(String term) async {
    final rows = await store.query(
      r'MATCH (c:LocalPhotoCaption) RETURN c.uri, bm25(c.text, $term) AS score ORDER BY score ASC',
      params: {'term': term},
    );
    return [for (final row in rows) row.first!]..sort();
  }

  try {
    await store.init();
    await store.query("CREATE (:Tag {name: 'Beach holiday'})");
    await store.query('CREATE INDEX tag_fts ON Tag USING FTS (name)');
    final tags = await store.query("MATCH (t:Tag) RETURN t.name, bm25(t.name, 'BEACH') AS score ORDER BY score ASC");
    await addCaption('photo:1', '西湖边的日落');
    await store.query("CREATE INDEX caption_fts ON LocalPhotoCaption USING FTS (text) WITH (tokenizer = 'jieba', stopwords = 'jieba')");
    final existing = await search('日落');
    await addCaption('photo:2', '雪山下的日落');
    final inserted = await search('日落');
    await store.query(r'MATCH (c:LocalPhotoCaption {uri: $uri}) SET c.text = $text', params: {'uri': 'photo:1', 'text': '西湖边的日出'});
    final updated = await search('日落');
    await store.query('LOAD FTS');
    await store.query('LOAD fts');
    await store.close();
    await store.init();
    final reopened = await search('日出');
    final retained = await search('日落');
    await store.query(r'MATCH (c:LocalPhotoCaption {uri: $uri}) DELETE c', params: {'uri': 'photo:2'});
    final deleted = await search('日落');
    return jsonEncode({
      'tags': [for (final row in tags) row.first],
      'existing': existing,
      'inserted': inserted,
      'updated': updated,
      'reopened': reopened,
      'retained': retained,
      'deleted': deleted,
    });
  } finally {
    await store.close();
    await directory.delete(recursive: true);
  }
}
