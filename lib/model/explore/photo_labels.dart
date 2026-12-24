import 'dart:async';
import 'dart:convert';

import 'package:aves/model/db/neug_store.dart';
import 'package:aves/model/entry/entry.dart';

const manualPhotoLabelSignature = 'manual:$localPhotoTagVersion';

String photoLabelSignature(AvesEntry photo) => '${photo.dateModifiedMillis}:${photo.sizeBytes}:$localPhotoTagVersion';

bool photoLabelsCurrent(String? signature, AvesEntry photo) => signature == manualPhotoLabelSignature || signature == photoLabelSignature(photo);

class PhotoLabels {
  final List<String> tags;
  final String description;

  const new(this.tags, this.description);

  static List<String> parseTags(String text) => text.split(RegExp(r'[,，、\n]+')).map((tag) => tag.trim()).where((tag) => tag.isNotEmpty).toSet().toList();

  static void validate(List<String> tags, String description) {
    if (utf8.encode(description).length > 200) throw const FormatException('description');
    if (tags.any((tag) => utf8.encode(tag).length > 200)) throw const FormatException('tag');
  }
}

class PhotoLabelsStore {
  const new();

  Future<List<({AvesEntry photo, String caption})>> searchCaptions(String input, FutureOr<Iterable<AvesEntry>> Function() visiblePhotos) async {
    final term = input.trim();
    if (term.isEmpty) return [];
    await neugStore.init();
    await neugStore.query("CREATE INDEX local_caption_fts IF NOT EXISTS ON LocalPhotoCaption USING FTS (text) WITH (tokenizer = 'jieba', stopwords = 'jieba')");
    // 用户输入按普通短语搜索，包括引号和 FTS 查询语法中的特殊字符。
    final rows = await neugStore.query(
      r'MATCH (c:LocalPhotoCaption) RETURN c.uri, c.signature, c.text, bm25(c.text, $term) AS score ORDER BY score ASC',
      params: {'term': '"${term.replaceAll('"', '""')}"'},
    );
    final visible = {for (final photo in await visiblePhotos()) photo.uri: photo};
    return [
      for (final row in rows)
        if (visible[row[0]] case final AvesEntry photo)
          if (photoLabelsCurrent(row[1], photo) && row[2] != null) (photo: photo, caption: row[2]!),
    ];
  }

  Future<PhotoLabels> load(AvesEntry photo) async {
    await neugStore.init();
    return neugStore.readTransaction(() async {
      final params = {'uri': photo.uri};
      final tagState = await neugStore.query('MATCH (s:LocalTagScan {uri: \$uri}) RETURN s.signature', params: params);
      final tags = tagState.isNotEmpty && photoLabelsCurrent(tagState.single.single, photo)
          ? [for (final row in await neugStore.query('MATCH (p:Photo {uri: \$uri})-[:HAS_TAG]->(t:Tag) RETURN t.name', params: params)) row.single!]
          : const <String>[];
      final caption = await neugStore.query('MATCH (c:LocalPhotoCaption {uri: \$uri}) RETURN c.signature, c.text', params: params);
      final description = caption.isNotEmpty && photoLabelsCurrent(caption.single[0], photo) ? caption.single[1] ?? '' : '';
      return PhotoLabels(tags, description);
    });
  }

  Future<void> save(AvesEntry photo, PhotoLabels labels) async {
    PhotoLabels.validate(labels.tags, labels.description);
    await neugStore.init();
    final params = {'uri': photo.uri};
    await neugStore.transaction(() async {
      await neugStore.query('MERGE (p:Photo {uri: \$uri})', params: params);
      await neugStore.replacePhotoTags(photo.uri, labels.tags);
      await neugStore.query('MERGE (s:LocalTagScan {uri: \$uri}) SET s.signature = \$signature', params: {...params, 'signature': manualPhotoLabelSignature});
      final linked = (await neugStore.query('MATCH (p:Photo {uri: \$uri})-[:HAS_CAPTION]->(c:LocalPhotoCaption) RETURN c.uri', params: params)).isNotEmpty;
      await neugStore.query('MERGE (c:LocalPhotoCaption {uri: \$uri}) SET c.signature = \$signature, c.text = \$text', params: {...params, 'signature': manualPhotoLabelSignature, 'text': labels.description});
      if (!linked) await neugStore.query('MATCH (p:Photo {uri: \$uri}), (c:LocalPhotoCaption {uri: \$uri}) CREATE (p)-[:HAS_CAPTION]->(c)', params: params);
    });
  }
}
