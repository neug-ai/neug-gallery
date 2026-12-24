import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:aves/model/db/neug_store.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/images.dart';
import 'package:aves/model/source/gallery_photos.dart';
import 'package:aves/services/ios_photos.dart';
import 'package:aves/ref/mime_types.dart';
import 'package:aves/services/explore/qwen_chat_service.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

class VisualFrame {
  final String uri, scene, placeHint, activity;
  final DateTime date;

  const new(this.uri, this.date, this.scene, this.placeHint, this.activity);
}

class VisualEventResult {
  final int photoCount;
  final List<String> titles;

  const new(this.photoCount, this.titles);
}

List<List<VisualFrame>> inferEventGroups(List<VisualFrame> frames) {
  final ordered = [...frames]..sort((a, b) => a.date.compareTo(b.date));
  final groups = <List<VisualFrame>>[];
  for (final frame in ordered) {
    // Nearby pictures belong to one tentative outing even when landscape shots have no GPS or faces.
    if (groups.isEmpty || frame.date.difference(groups.last.last.date) > const Duration(hours: 36)) {
      groups.add([frame]);
    } else {
      groups.last.add(frame);
    }
  }
  return groups;
}

class VisualEventService {
  static const maxPhotos = 24;
  final GalleryPhotos source;
  final http.Client _client;

  new(this.source, {http.Client? client}) : _client = client ?? http.Client();

  void dispose() => _client.close();

  Future<VisualEventResult> analyzeMonth(DateTime month, {void Function(int done, int total)? onProgress}) async {
    if (QwenChatService.apiKey.isEmpty) throw StateError('请先配置 QWEN_API_KEY 并重新安装应用');
    final start = DateTime(month.year, month.month);
    final end = DateTime(month.year, month.month + 1);
    final photos = source.visibleEntries.where((entry) {
      final taken = entry.sourceDateTakenMillis;
      if (!MimeTypes.isImage(entry.mimeType) || taken == null) return false;
      final date = DateTime.fromMillisecondsSinceEpoch(taken);
      return !date.isBefore(start) && date.isBefore(end);
    }).toList()..sort((a, b) => a.sourceDateTakenMillis!.compareTo(b.sourceDateTakenMillis!));
    if (photos.isEmpty) throw StateError('这个月份没有可靠拍摄日期的照片');
    // shortcut: the interactive demo examines at most 24 photos per month; use a background job for a large library.
    final sample = photos.take(maxPhotos).toList();
    await neugStore.init();
    final frames = <VisualFrame>[];
    for (final photo in sample) {
      final signature = '${photo.dateModifiedMillis}:${photo.sizeBytes}:${QwenChatService.model}:visual-v1';
      final cached = await neugStore.query('MATCH (o:VisualObservation {uri: \$uri}) RETURN o.signature, o.scene, o.placeHint, o.activity', params: {'uri': photo.uri});
      final description = cached.isNotEmpty && cached.single[0] == signature ? (cached.single[1]!, cached.single[2]!, cached.single[3]!) : await _describe(photo);
      if (cached.isEmpty || cached.single[0] != signature) {
        await neugStore.transaction(() async {
          await neugStore.query('MERGE (p:Photo {uri: \$uri})', params: {'uri': photo.uri});
          await neugStore.query(
            'MERGE (o:VisualObservation {uri: \$uri}) SET o.signature = \$signature, o.scene = \$scene, o.placeHint = \$place, o.activity = \$activity',
            params: {'uri': photo.uri, 'signature': signature, 'scene': description.$1, 'place': description.$2, 'activity': description.$3},
          );
          if (cached.isEmpty) {
            await neugStore.query('MATCH (o:VisualObservation {uri: \$uri}), (p:Photo {uri: \$uri}) CREATE (o)-[:DESCRIBES]->(p)', params: {'uri': photo.uri});
          }
        });
      }
      frames.add(VisualFrame(photo.uri, DateTime.fromMillisecondsSinceEpoch(photo.sourceDateTakenMillis!), description.$1, description.$2, description.$3));
      onProgress?.call(frames.length, sample.length);
    }
    final groups = inferEventGroups(frames);
    final titles = <String>[];
    await neugStore.transaction(() async {
      final previous = await neugStore.query(
        'MATCH (e:Event) WHERE e.startMillis >= \$start AND e.startMillis < \$until RETURN e.id',
        params: {'start': start.millisecondsSinceEpoch, 'until': end.millisecondsSinceEpoch},
      );
      for (final row in previous) {
        await neugStore.query('MATCH (e:Event {id: \$id}) DETACH DELETE e', params: {'id': row.single});
      }
      for (var i = 0; i < groups.length; i++) {
        final group = groups[i];
        final place = _mostCommon(group.map((frame) => frame.placeHint).where((value) => value.isNotEmpty));
        final title = '${group.first.date.year} 年 ${group.first.date.month} 月 · ${place ?? '一次出行'}（推定）';
        final id = 'visual:${start.year}-${start.month}:$i';
        await neugStore.query(
          'CREATE (:Event {id: \$id, title: \$title, startMillis: \$start, endMillis: \$until})',
          params: {'id': id, 'title': title, 'start': group.first.date.millisecondsSinceEpoch, 'until': group.last.date.millisecondsSinceEpoch},
        );
        for (final frame in group) {
          await neugStore.query('MATCH (p:Photo {uri: \$uri}), (e:Event {id: \$id}) CREATE (p)-[:IN_EVENT]->(e)', params: {'uri': frame.uri, 'id': id});
        }
        titles.add(title);
      }
    });
    return VisualEventResult(frames.length, titles);
  }

  Future<(String, String, String)> _describe(AvesEntry photo) async {
    final bytes = await visualThumbnailBytes(photo);
    final endpoint = Uri.parse('${QwenChatService.baseUrl.replaceFirst(RegExp(r'/+$'), '')}/chat/completions');
    if (endpoint.scheme != 'https') throw StateError('QWEN_BASE_URL 必须使用 HTTPS');
    final response = await _client
        .post(
          endpoint,
          headers: {'Authorization': 'Bearer ${QwenChatService.apiKey}', 'Content-Type': 'application/json'},
          body: jsonEncode({
            'model': QwenChatService.model,
            'temperature': 0,
            'stream': false,
            'messages': [
              {
                'role': 'user',
                'content': [
                  {'type': 'text', 'text': '只返回 JSON 对象，字段 scene、placeHint、activity，值均为不超过 12 个汉字的短语。scene 是可见场景，placeHint 是通用地点类型（如海滩、山地、餐厅），activity 是可见活动。不能从画面确定时填空字符串；不要猜人名、城市、拍摄者或精确地址。'},
                  {
                    'type': 'image_url',
                    'image_url': {'url': 'data:image/png;base64,${base64Encode(bytes)}'},
                  },
                ],
              },
            ],
          }),
        )
        .timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) throw StateError('视觉分析请求失败 HTTP ${response.statusCode}');
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final content = ((body['choices'] as List).first as Map)['message']['content'] as String?;
    if (content == null) throw const FormatException('视觉模型没有返回描述');
    return parseVisualDescription(content);
  }
}

Future<Uint8List> visualThumbnailBytes(AvesEntry photo, {double extent = 512}) async {
  if (photo.uri.startsWith('ph://')) {
    final bytes = await IosLibrary.preview(photo, extent.round(), png: true);
    if (bytes == null) throw StateError('无法从系统相册读取缩略图');
    return bytes;
  }
  final stream = photo.getThumbnail(extent: extent).resolve(const ImageConfiguration());
  final result = Completer<Uint8List>();
  late ImageStreamListener listener;
  listener = ImageStreamListener(
    (image, _) async {
      stream.removeListener(listener);
      try {
        final data = await image.image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('无法编码照片缩略图');
        result.complete(data.buffer.asUint8List());
      } catch (error, stack) {
        result.completeError(error, stack);
      }
    },
    onError: (error, stack) {
      stream.removeListener(listener);
      result.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  try {
    return await result.future.timeout(const Duration(seconds: 20));
  } finally {
    stream.removeListener(listener);
  }
}

(String, String, String) parseVisualDescription(String content) {
  final cleaned = content.trim().replaceFirst(RegExp(r'^```(?:json)?\s*'), '').replaceFirst(RegExp(r'\s*```$'), '');
  final value = jsonDecode(cleaned);
  if (value is! Map) throw const FormatException('视觉模型返回格式不正确');
  String field(String key) {
    final text = value[key];
    if (text is! String) throw FormatException('视觉模型缺少 $key');
    return String.fromCharCodes(text.trim().runes.take(30));
  }

  return (field('scene'), field('placeHint'), field('activity'));
}

String? _mostCommon(Iterable<String> values) {
  final counts = <String, int>{};
  for (final value in values) {
    counts[value] = (counts[value] ?? 0) + 1;
  }
  if (counts.isEmpty) return null;
  return counts.keys.reduce((a, b) => counts[a]! >= counts[b]! ? a : b);
}
