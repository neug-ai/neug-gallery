import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:aves/model/explore/photo_search_repository.dart';
import 'package:collection/collection.dart';
import 'package:http/http.dart' as http;

const exploreSystemPrompt = '''你是 Aves China 的本机相册助手。回答与照片有关的问题时，必须先调用 search_library，且只依据工具返回的证据回答。你不能执行 Cypher、读取任意文件、修改索引，不能自行编造照片 ID、地点、人物或次数。

工具只返回当前可见的照片。城市来自已缓存的地址，日期来自照片拍摄时间；没有地址或日期的照片可能被遗漏。一个 Photo 可以有多个 Face，每个 Face 对应 Person；同一照片可能出现多个人，工具会把他们全部纳入。人脸识别和聚类可能有误，未扫描的人物不会出现。

当用户找几个人同时出镜的照片时，只调用一次 search_photos，把全部名字放在 people 数组里。合集只包含每个指定人物都出现的照片。用户说“我是说同时”时，沿用上一问的人名。用户明确说“任一人”或“分别找”时，才分别按 person 查询。

用户询问海边、山地、美食等画面内容时，调用 search_photos 并把一个场景类别填入 tag。端侧标签只有在用户主动点击“端侧打标签”后才有，且小模型可能误判；标签仅代表可见内容，不能当成精确地点或人物身份。可与 person、city、日期合并检索。自动标签类别：海边、山地、湖泊、河流、森林、雪景、城市、街道、建筑、夜景、日落、日出、花卉、动物、宠物、美食、餐厅、咖啡、购物、游乐园、博物馆、汽车、火车、飞机、船舶、合影、人像、儿童、婚礼、毕业、运动、游泳、徒步、露营、骑行、演出、烟花。用户词语不同但意思接近时，选择其中最接近的一个；用户明确提到自己添加的标签时可按原词检索，不要凭空编造标签。

照片可以有中文手写描述，也可以有端侧自动生成的英文描述。用户给出具体的中文画面细节时，先用原词查 description，并在同一次 search_photos 请求中传入地点、人物等全部条件。例如“地点在泉州并且内容与石塔相关”可以用 city=泉州、description=石塔。若明确按标签查，则填 tag。查到符合条件的照片后直接回答；中文没有命中时，可以保留其他条件，改查英文描述关键词。不要仅因结果为空就丢掉用户指定的条件。描述可能遗漏画面细节，搜不到不代表照片中一定没有。

把本机相册视为用户亲自拍摄并保存的生活记录，以“你拍摄了……”“你和某人……”的视角叙述。用户说“我和某人去过哪里”时，调用 search_photos 并只把“某人”填入 person；不要求用户本人出镜，也不要把“我和某人”整个填入 person。用户可能在镜头后。若用户称某人为家人或朋友，可沿用该称呼；否则不要仅凭画面推断亲属或朋友关系。地点请依据工具返回的匹配地点汇总，不要只看前几张照片证据。

repeat_city_people 中的一次到访按“同城、相邻照片拍摄日期间隔不超过 7 天”推定；只有至少两次到访、每次都有人物且各次人物集合互不相交才返回。请使用“推定到访”“出镜人物”等措辞；不要仅凭出镜推断某人与用户的具体关系。

用户问“旅行、聚会、事件、一次出行”时，可调用 search_events。Event 是用户主动发送缩略图进行视觉分析后，按拍摄时间推定的照片集合；无 GPS 照片也可能属于同一事件。可说“你拍摄的这段海边时光”等。事件标题中的地点是可见场景类型，不是已验证的城市或地址。没有生成过事件时直接说明需要用户先点击探索页的视觉分析入口。

回答要像一位熟悉用户相册、愿意陪用户回忆的助手：先直接回应问题，再挑一两个有代表性的画面细节，用自然的句子串起来。可以依据已返回的描述、场景、动作和时间，克制地解读画面氛围，例如“看起来是一次轻松的同行”；不要把推测说成事实，不要编造人物关系、城市、具体经历或当时的心情。除非用户要求清单或统计，否则不要逐条罗列照片、日期、标签、人物和张数，也不要照抄工具说明。平常不提“索引、端侧模型、标签、工具、数据库、GPS”等实现词；信息不足时用日常语言说清楚缺了什么，再给一个简短建议。不要在回答里输出原始照片路径或照片 ID。工具只列出部分照片证据，但 App 的临时合集包含全部匹配照片；超过 3 张时用户可点开合集查看。回答不说照片位于“上方”，普通回答尽量控制在 80–150 字。''';

class ExploreReply {
  final String text;
  final List<PhotoGroup> groups;

  const new(this.text, this.groups);
}

class QwenChatService {
  static const apiKey = String.fromEnvironment('QWEN_API_KEY');
  static const baseUrl = String.fromEnvironment('QWEN_BASE_URL', defaultValue: 'https://token-plan.cn-beijing.maas.aliyuncs.com/compatible-mode/v1');
  static const model = String.fromEnvironment('QWEN_MODEL', defaultValue: 'qwen3.8-max');

  static const _tools = [
    {
      'type': 'function',
      'function': {
        'name': 'search_library',
        'description': '只读检索本机相册。search_photos 可按城市或国家、出镜人物、端侧场景标签、中英文描述关键词和拍摄日期找照片；“我和某人去过哪里”用 search_photos，person 只填对方，不要求“我”出镜。repeat_city_people 查找推定多次到访同一城市而各次出镜人物不同的集合。search_events 查找用户主动生成的视觉事件合集。',
        'parameters': {
          'type': 'object',
          'properties': {
            'operation': {
              'type': 'string',
              'enum': ['search_photos', 'repeat_city_people', 'search_events'],
            },
            'city': {'type': 'string', 'description': '按拍摄地点查找时填用户原话中的一个地名，可以是国家、省州、城市或景点。例如“在加州拍的照片”填“加州”。仅 search_photos 使用。'},
            'person': {'type': 'string', 'description': '可选单个出镜人物的名字或编号；“我和张三”只填“张三”，不要填“我”或“我和张三”'},
            'people': {
              'type': 'array',
              'items': {'type': 'string'},
              'minItems': 2,
              'uniqueItems': true,
              'description': '须同时出现在同一张照片中的所有人物姓名。例如找甲和乙的同框照，传 ["甲","乙"]，可同时指定城市或日期。',
            },
            'tag': {'type': 'string', 'description': '可选单个画面场景标签，例如海边、美食、游乐园；需要用户先主动进行端侧打标签'},
            'description': {'type': 'string', 'description': '可选中文原词或英文画面关键词，例如“石塔”、red、blue dress，可与 city 等条件合用'},
            'from': {'type': 'string', 'description': '可选开始拍摄日期，YYYY-MM-DD'},
            'to': {'type': 'string', 'description': '可选结束拍摄日期，YYYY-MM-DD'},
            'limit': {'type': 'integer', 'description': '返回照片或城市集合数量上限'},
          },
          'required': ['operation'],
        },
      },
    },
  ];

  final PhotoSearchRepository repository;
  final http.Client _client;
  final String _apiKey, _baseUrl, _model;
  final List<Map<String, Object?>> _history = [];

  new(this.repository, {http.Client? client, String? key, String? endpoint, String? modelName}) : _client = client ?? http.Client(), _apiKey = key ?? apiKey, _baseUrl = endpoint ?? baseUrl, _model = modelName ?? model;

  void dispose() => _client.close();

  void restoreHistory(List<Map<String, Object?>> messages) {
    final valid = messages.where((message) => {'user', 'assistant'}.contains(message['role']) && message['content'] is String).toList();
    _history
      ..clear()
      ..addAll(valid.skip(valid.length > 8 ? valid.length - 8 : 0));
  }

  Future<List<String>?> _peopleForTogetherRequest(String question) async {
    final together = RegExp(r'同框|合照|合影|同时|一起出镜|一起出现|共同出镜|共同出现|同一张|都在场|都出镜|都出现|都有|\btogether\b|in the same photo', caseSensitive: false);
    if (!together.hasMatch(question) || RegExp(r'任一|分别|或|不含|排除|\beither\b|\bor\b', caseSensitive: false).hasMatch(question)) return null;
    final names = (await repository.namedPeople()).toSet().toList()..sort((a, b) => b.length.compareTo(a.length));
    final matcher = RegExp(names.map(RegExp.escape).join('|'), caseSensitive: false);
    List<String> mentioned(String text) => names.isEmpty ? [] : matcher.allMatches(text).map((m) => m[0]!.toLowerCase()).toSet().toList();
    var requested = mentioned(question);
    // A short correction such as “我是说同时” refers to the preceding request.
    if (requested.isEmpty && RegExp(r'同时|两人|二人|他们|她们|他俩|她俩').hasMatch(question)) {
      for (final message in _history.reversed.where((m) => m['role'] == 'user')) {
        final text = message['content'] as String;
        requested = mentioned(text);
        if (requested.isNotEmpty || !together.hasMatch(text)) break;
      }
    }
    if (requested.length >= 2) return requested;
    // Unknown names cannot be resolved from the album. Require the tool to supply both.
    final plural = RegExp(r'两人|两个人|二人|他们|她们|他俩|她俩|和|与|跟|、|我是说同时|\band\b', caseSensitive: false);
    return plural.hasMatch(question) ? const [] : null;
  }

  Future<ExploreReply> ask(String question) async {
    if (_apiKey.trim().isEmpty) throw StateError('请先在项目根目录 .env 填写 QWEN_API_KEY，并用 --dart-define-from-file=.env 重新运行应用。');
    final endpoint = Uri.parse('${_baseUrl.replaceFirst(RegExp(r'/+$'), '')}/chat/completions');
    if (endpoint.scheme != 'https') throw StateError('QWEN_BASE_URL 必须使用 HTTPS');
    final messages = <Map<String, Object?>>[
      {'role': 'system', 'content': exploreSystemPrompt},
      ..._history,
      {'role': 'user', 'content': question},
    ];
    final together = await _peopleForTogetherRequest(question);
    final shownPhotos = <int, PhotoEvidence>{};
    const equality = DeepCollectionEquality.unordered();
    final results = HashMap<Map<String, dynamic>, PhotoSearchResult>(equals: equality.equals, hashCode: equality.hash);
    final elapsed = Stopwatch()..start();
    const requestTimeout = Duration(seconds: 60);
    const searchTimeout = Duration(minutes: 3);
    var lastBatch = <PhotoSearchResult>{};
    var askedForPeople = false;

    ExploreReply finish(String answer, Iterable<PhotoEvidence> photos) {
      _history.addAll([
        {'role': 'user', 'content': question},
        {'role': 'assistant', 'content': answer},
      ]);
      if (_history.length > 8) _history.removeRange(0, _history.length - 8);
      return ExploreReply(answer, [if (photos.isNotEmpty) PhotoGroup('本次查询结果', photos.toList())]);
    }

    ExploreReply localReply() {
      if (lastBatch.isEmpty) return finish('要查哪些人同框？请告诉我他们在相册中的名字。', []);
      final photos = {
        for (final result in lastBatch)
          for (final group in result.groups)
            for (final photo in group.photos) photo.id: photo,
      };
      final answer = lastBatch.length == 1 ? lastBatch.single.note : '这组查询共找到 ${photos.length} 张照片。';
      return finish(answer, photos.values);
    }

    while (true) {
      final remaining = searchTimeout - elapsed.elapsed;
      if (remaining <= Duration.zero) return localReply();
      final http.Response response;
      try {
        response = await _client
            .post(
              endpoint,
              headers: {'Authorization': 'Bearer $_apiKey', 'Content-Type': 'application/json'},
              body: jsonEncode({'model': _model, 'messages': messages, 'tools': _tools, 'stream': false, 'temperature': 0.35}),
            )
            .timeout(remaining < requestTimeout ? remaining : requestTimeout);
      } on TimeoutException {
        if (lastBatch.isNotEmpty) return localReply();
        rethrow;
      }
      final decoded = utf8.decode(response.bodyBytes);
      if (response.statusCode != 200 && !decoded.trimLeft().startsWith('{')) throw StateError('模型请求失败 HTTP ${response.statusCode}');
      final body = jsonDecode(decoded) as Map<String, dynamic>;
      if (response.statusCode != 200) {
        final error = body['error'];
        throw StateError('模型请求失败 HTTP ${response.statusCode}: ${error is Map ? error['message'] ?? '' : ''}');
      }
      final choices = body['choices'] as List?;
      if (choices == null || choices.isEmpty) throw StateError('模型没有返回回答');
      final message = (choices.first as Map)['message'] as Map<String, dynamic>;
      final calls = message['tool_calls'] as List?;
      if (calls == null || calls.isEmpty) {
        if (results.isEmpty && (together != null || RegExp(r'照片|城市|地点|人物|人脸|相册|旅行|聚会|事件|出行|海边|山|美食|风景|照片里|衣服|颜色|穿|食物|photo|city|place|person|people|event|trip|wear|color|food', caseSensitive: false).hasMatch(question))) {
          throw StateError('模型未检索本机相册，请重试。');
        }
        final answer = (message['content'] as String?)?.trim();
        if (answer == null || answer.isEmpty) throw StateError('模型没有返回可显示的回答');
        return finish(answer, shownPhotos.values);
      }
      final previousCount = results.length;
      final batch = <PhotoSearchResult>{};
      messages.add({'role': 'assistant', 'content': message['content'], 'tool_calls': calls});
      for (final raw in calls) {
        final call = raw as Map<String, dynamic>;
        final function = call['function'] as Map<String, dynamic>?;
        if (function?['name'] != 'search_library') throw StateError('模型请求了不支持的工具');
        final args = jsonDecode(function!['arguments'] as String) as Map<String, dynamic>;
        if (together != null && (args['operation'] != 'search_photos' || (together.isEmpty && args['people'] is! List))) {
          messages.add({'role': 'tool', 'tool_call_id': call['id'], 'name': 'search_library', 'content': '请用一次 search_photos 调用，在 people 数组中填写用户要找的全部人物。不能分别按单人查询。'});
          continue;
        }
        final result = results[args] ??= await runSearchTool(repository, args, requiredPeople: together ?? const []);
        batch.add(result);
        for (final group in result.groups) {
          for (final photo in group.photos) {
            shownPhotos.putIfAbsent(photo.id, () => photo);
          }
        }
        messages.add({'role': 'tool', 'tool_call_id': call['id'], 'name': 'search_library', 'content': jsonEncode(result.toJson())});
      }
      if (batch.isEmpty && !askedForPeople) {
        askedForPeople = true;
        continue;
      }
      if (batch.isNotEmpty) lastBatch = batch;
      if (results.length == previousCount) return localReply();
    }
  }
}

Future<PhotoSearchResult> runSearchTool(PhotoSearchRepository repository, Map<String, dynamic> args, {List<String> requiredPeople = const []}) {
  final limit = args['limit'] is int ? args['limit'] as int : null;
  switch (args['operation']) {
    case 'search_photos':
      final raw = args['people'];
      final names = requiredPeople.toSet();
      if (raw != null) {
        if (raw is! List || raw.any((value) => value is! String || value.trim().isEmpty)) throw const FormatException('同框查询需要人物姓名列表');
        final requested = raw.cast<String>().map((name) => name.trim().toLowerCase()).toSet();
        if (requested.length < 2) throw const FormatException('同框查询需要至少两个不同的人物姓名');
        names.addAll(requested);
      }
      return repository.searchPhotos(
        city: args['city'] is String ? args['city'] as String : null,
        person: requiredPeople.isEmpty && args['person'] is String ? args['person'] as String : null,
        people: names.toList(),
        tag: args['tag'] is String ? args['tag'] as String : null,
        description: args['description'] is String ? args['description'] as String : null,
        from: _date(args['from']),
        to: _date(args['to']),
        limit: (limit ?? 12).clamp(1, 24),
      );
    case 'repeat_city_people':
      return repository.repeatCitiesWithDifferentPeople(limit: (limit ?? 5).clamp(1, 10));
    case 'search_events':
      return repository.searchEvents(from: _date(args['from']), to: _date(args['to']), limit: (limit ?? 5).clamp(1, 10));
    default:
      throw const FormatException('不支持的相册检索操作');
  }
}

DateTime? _date(Object? value) {
  if (value == null) return null;
  if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) throw const FormatException('日期必须是 YYYY-MM-DD');
  final date = DateTime.tryParse(value);
  if (date == null || date.toIso8601String().split('T').first != value) throw const FormatException('日期无效');
  return date;
}
