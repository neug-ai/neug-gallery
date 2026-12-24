import 'dart:async';
import 'dart:io';

import 'package:aves/model/db/neug_store.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/explore/photo_labels.dart';
import 'package:aves/model/source/gallery_photos.dart';
import 'package:aves/ref/mime_types.dart';
import 'package:aves/services/explore/visual_event_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:lib_llama_cpp/lib_llama_cpp.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class LocalPhotoTagService {
  new _();

  static final instance = LocalPhotoTagService._();
  final progress = ValueNotifier<String?>(null);
  bool running = false;
  bool _stop = false;
  final _verified = <String>{};

  static const _model = 'LFM2.5-VL-450M-Q4_K_M.gguf';
  static const _projector = 'mmproj-LFM2.5-VL-450m-Q8_0.gguf';
  static const _modelHash = '1093f1331319199bbcacdbd7ecc9aa6e5678db6b55073948d0f508be90c8ab68';
  static const _projectorHash = 'ebfc428baa37efad8bae93864f914b2634a09009f91ad59f974fe1a1565d8561';
  static const _base = 'https://huggingface.co/LiquidAI/LFM2.5-VL-450M-GGUF/resolve/main/';
  static const _mirror = 'https://hf-mirror.com/LiquidAI/LFM2.5-VL-450M-GGUF/resolve/main/';
  static const tags = [
    '海边',
    '山地',
    '湖泊',
    '河流',
    '森林',
    '雪景',
    '城市',
    '街道',
    '建筑',
    '夜景',
    '日落',
    '日出',
    '花卉',
    '动物',
    '宠物',
    '美食',
    '餐厅',
    '咖啡',
    '购物',
    '游乐园',
    '博物馆',
    '汽车',
    '火车',
    '飞机',
    '船舶',
    '合影',
    '人像',
    '儿童',
    '婚礼',
    '毕业',
    '运动',
    '游泳',
    '徒步',
    '露营',
    '骑行',
    '演出',
    '烟花',
  ];
  static const _tagPrompt = 'Describe only what is visible in this image in one short English sentence.';
  static const _captionKeywords = <String, List<String>>{
    '海边': ['beach', 'seaside', 'coast', 'coastline', 'shoreline', 'ocean', 'sea'],
    '山地': ['mountain', 'mountains', 'hill', 'hills', 'peak', 'peaks'],
    '湖泊': ['lake', 'lakes'],
    '河流': ['river', 'rivers', 'stream', 'creek'],
    '森林': ['forest', 'woods', 'woodland'],
    '雪景': ['snow', 'snowy', 'snowfall'],
    '城市': ['city', 'urban', 'skyline', 'downtown'],
    '街道': ['street', 'road', 'avenue', 'sidewalk', 'crosswalk'],
    '建筑': ['building', 'buildings', 'house', 'houses', 'church', 'temple', 'tower', 'skyscraper'],
    '夜景': ['night', 'nighttime'],
    '日落': ['sunset', 'dusk', 'setting sun'],
    '日出': ['sunrise', 'dawn', 'rising sun'],
    '花卉': ['flower', 'flowers', 'blossom', 'bouquet'],
    '动物': ['animal', 'animals', 'dog', 'dogs', 'cat', 'cats', 'bird', 'birds', 'horse', 'horses'],
    '宠物': ['dog', 'dogs', 'cat', 'cats', 'puppy', 'puppies', 'kitten', 'kittens'],
    '美食': ['food', 'meal', 'dish', 'plate of', 'pizza', 'cake', 'sandwich', 'sushi', 'salad', 'pasta', 'burger', 'dessert'],
    '餐厅': ['restaurant', 'diner', 'cafe', 'cafeteria'],
    '咖啡': ['coffee', 'espresso', 'cappuccino'],
    '购物': ['shopping', 'store', 'shop', 'mall', 'market'],
    '游乐园': ['amusement park', 'theme park', 'roller coaster', 'ferris wheel', 'carousel'],
    '博物馆': ['museum', 'gallery', 'exhibit'],
    '汽车': ['car', 'cars', 'vehicle', 'vehicles', 'truck', 'trucks', 'bus', 'buses'],
    '火车': ['train', 'trains', 'railway', 'railroad'],
    '飞机': ['airplane', 'airplanes', 'aircraft', 'plane', 'planes', 'jet'],
    '船舶': ['boat', 'boats', 'ship', 'ships', 'ferry', 'sailboat'],
    '合影': ['family', 'group of people', 'posing for a photo', 'posing for a picture', 'couple'],
    '人像': ['person', 'people', 'man', 'men', 'woman', 'women', 'boy', 'boys', 'girl', 'girls', 'child', 'children', 'family', 'couple'],
    '儿童': ['child', 'children', 'kid', 'kids', 'boy', 'boys', 'girl', 'girls', 'baby', 'toddler'],
    '婚礼': ['wedding', 'bride', 'groom'],
    '毕业': ['graduation', 'graduate', 'diploma', 'cap and gown'],
    '运动': ['sports', 'soccer', 'football', 'basketball', 'tennis', 'running race'],
    '游泳': ['swimming', 'swimmer', 'swimmers', 'pool'],
    '徒步': ['hiking', 'hiker', 'hikers'],
    '露营': ['camping', 'tent', 'campfire'],
    '骑行': ['cycling', 'cyclist', 'bicycle', 'bicycles', 'bike', 'bikes'],
    '演出': ['concert', 'performance', 'performer', 'stage', 'singer', 'musician'],
    '烟花': ['firework', 'fireworks'],
  };

  void stop() {
    _stop = true;
    if (running) progress.value = '正在停止端侧打标签';
  }

  Future<void> scan(GalleryPhotos source) async {
    if (running) return;
    running = true;
    _stop = false;
    var done = 0;
    var errors = 0;
    try {
      await neugStore.init();
      final indexed = {
        for (final row in await neugStore.query('MATCH (s:LocalTagScan) RETURN s.uri, s.signature')) row[0]!: row[1],
      };
      final captioned = {
        for (final row in await neugStore.query('MATCH (c:LocalPhotoCaption) RETURN c.uri, c.signature')) row[0]!: row[1],
      };
      final photos = source.visibleEntries.where((entry) => MimeTypes.isImage(entry.mimeType)).toList();
      final pending = photos.where((photo) {
        return !photoLabelsCurrent(indexed[photo.uri], photo) || !photoLabelsCurrent(captioned[photo.uri], photo);
      }).toList();
      if (pending.isEmpty) {
        progress.value = '标签已是最新：${photos.length} 张照片';
        return;
      }
      progress.value = '准备端侧模型：${pending.length} 张待分析';
      final directory = Directory(p.join((await getApplicationSupportDirectory()).path, 'photo_tag_model'));
      await directory.create(recursive: true);
      final model = await _download(directory, _model, _modelHash);
      if (_stop) return;
      final projector = await _download(directory, _projector, _projectorHash);
      if (_stop) return;
      AvesEntry? currentPhoto;
      var output = StringBuffer();
      String? generationError;
      Stopwatch? timer;
      Stream<LlamaCommand> commands() async* {
        yield LlamaLoadModelCommand(modelPath: model.path, mmprojPath: projector.path, contextSize: 4096, imageMaxTokens: 128);
        for (final photo in pending) {
          if (_stop) break;
          try {
            final bytes = await visualThumbnailBytes(photo, extent: 192);
            currentPhoto = photo;
            output = StringBuffer();
            generationError = null;
            timer = Stopwatch()..start();
            yield LlamaGenerateMessagesCommand(
              messages: [
                LlamaMessage(
                  role: 'user',
                  content: <LlamaContentPart>[
                    const LlamaTextPart(_tagPrompt),
                    LlamaImageBytesPart(bytes: bytes, mimeType: 'image/png'),
                  ],
                ),
              ],
              maxTokens: 48,
              temperature: 0,
              stop: const ['\n'],
            );
          } catch (error) {
            errors++;
            done++;
            debugPrint('Local photo tag scan failed for ${photo.uri}: $error');
            progress.value = '端侧打标签 $done/${pending.length}，失败 $errors';
          }
        }
        yield const LlamaDisposeCommand();
      }

      await for (final response in const LibLlamaCpp().transform(commands())) {
        switch (response) {
          case LlamaTokenResponse(:final text):
            output.write(text);
          case LlamaErrorResponse(:final message):
            if (currentPhoto == null) throw StateError('加载端侧模型失败：$message');
            generationError = message;
          case LlamaDoneResponse():
            final photo = currentPhoto;
            if (photo == null) break;
            final inferenceMs = timer?.elapsedMilliseconds;
            final writeTimer = Stopwatch()..start();
            try {
              if (generationError != null) throw StateError(generationError!);
              final caption = output.toString().trim();
              if (caption.isEmpty) throw const FormatException('视觉模型没有返回描述');
              await _writeTags(photo, caption, tagsFromCaption(caption));
            } catch (error) {
              errors++;
              debugPrint('Local photo tag scan failed for ${photo.uri}: $error');
            }
            done++;
            if (done <= 3 || done % 50 == 0) debugPrint('Local photo tag scan $done: inference ${inferenceMs}ms, database ${writeTimer.elapsedMilliseconds}ms, output ${output.length} chars');
            progress.value = '端侧打标签 $done/${pending.length}${errors == 0 ? '' : '，失败 $errors'}';
            currentPhoto = null;
          case LlamaReadyResponse() || LlamaStateChangedResponse() || LlamaToolCallResponse():
            break;
        }
      }
      progress.value = _stop ? '已停止：完成 $done/${pending.length}，失败 $errors' : '标签完成：$done 张，失败 $errors；现在可在聊天中按场景检索';
    } catch (error) {
      debugPrint('Local photo tag scan failed: $error');
      progress.value = _stop ? '已停止：完成 $done 张' : '标签未完成：$error';
    } finally {
      running = false;
    }
  }

  Future<void> _writeTags(AvesEntry photo, String caption, List<String> labels) async {
    final signature = photoLabelSignature(photo);
    await neugStore.transaction(() async {
      final current = await neugStore.query('MATCH (s:LocalTagScan {uri: \$uri}) RETURN s.signature', params: {'uri': photo.uri});
      if (current.isNotEmpty && current.single.single == manualPhotoLabelSignature) return;
      await neugStore.query('MERGE (p:Photo {uri: \$uri})', params: {'uri': photo.uri});
      await neugStore.replacePhotoTags(photo.uri, labels);
      await neugStore.query('MERGE (s:LocalTagScan {uri: \$uri}) SET s.signature = \$signature', params: {'uri': photo.uri, 'signature': signature});
      // Preserve the prototype short-description format and truncation rules
      // during this API migration.
      final shortCaption = splitNeugString(caption).first;
      final hasCaption = (await neugStore.query('MATCH (p:Photo {uri: \$uri})-[:HAS_CAPTION]->(c:LocalPhotoCaption) RETURN c.uri', params: {'uri': photo.uri})).isNotEmpty;
      await neugStore.query('MERGE (c:LocalPhotoCaption {uri: \$uri}) SET c.signature = \$signature, c.text = \$text', params: {'uri': photo.uri, 'signature': signature, 'text': shortCaption});
      if (!hasCaption) await neugStore.query('MATCH (p:Photo {uri: \$uri}), (c:LocalPhotoCaption {uri: \$uri}) CREATE (p)-[:HAS_CAPTION]->(c)', params: {'uri': photo.uri});
    });
  }

  static List<String> tagsFromCaption(String caption) {
    assert(_captionKeywords.length == tags.length);
    final words = ' ${caption.toLowerCase().replaceAll(RegExp(r'[^a-z]+'), ' ').trim().replaceAll(RegExp(r' +'), ' ')} ';
    return [
      for (final tag in tags)
        if (_captionKeywords[tag]!.any((keyword) => words.contains(' $keyword '))) tag,
    ];
  }

  Future<File> _download(Directory directory, String name, String expectedHash) async {
    final file = File(p.join(directory.path, name));
    if (_verified.contains(name)) return file;
    if (await file.exists()) {
      if (await _hash(file) == expectedHash) {
        _verified.add(name);
        return file;
      }
      await file.delete();
    }
    final part = File('${file.path}.part');
    final start = await part.exists() ? await part.length() : 0;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
    try {
      HttpClientResponse? response;
      Object? failure;
      for (final base in [_base, _mirror]) {
        try {
          final request = await client.getUrl(Uri.parse('$base$name'));
          if (start > 0) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-');
          final candidate = await request.close();
          if (candidate.statusCode == HttpStatus.ok || candidate.statusCode == HttpStatus.partialContent) {
            response = candidate;
            break;
          }
          failure = HttpException('模型下载失败 HTTP ${candidate.statusCode}', uri: request.uri);
          await candidate.drain<void>();
        } catch (error) {
          failure = error;
        }
      }
      if (response == null) throw StateError('无法下载端侧模型：$failure');
      final resumed = response.statusCode == HttpStatus.partialContent;
      final sink = part.openWrite(mode: resumed ? FileMode.append : FileMode.write);
      var bytes = resumed ? start : 0;
      try {
        await for (final chunk in response) {
          if (_stop) throw const HttpException('已停止下载');
          sink.add(chunk);
          bytes += chunk.length;
          if (bytes % (4 * 1024 * 1024) < chunk.length) progress.value = '下载端侧模型 $name：${(bytes / 1048576).toStringAsFixed(0)} MB';
        }
      } finally {
        await sink.close();
      }
      progress.value = '校验端侧模型 $name';
      if (await _hash(part) != expectedHash) {
        await part.delete();
        throw const FormatException('模型文件校验失败，请重试');
      }
      await part.rename(file.path);
      _verified.add(name);
      return file;
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _hash(File file) async => (await sha256.bind(file.openRead()).first).toString();
}
