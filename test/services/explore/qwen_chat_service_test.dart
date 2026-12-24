import 'dart:convert';

import 'package:aves/model/explore/photo_search_repository.dart';
import 'package:aves/services/explore/qwen_chat_service.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakeSearch implements PhotoSearchRepository {
  @override
  Future<List<String>> namedPeople() async => [];

  @override
  Future<PhotoSearchResult> searchEvents({DateTime? from, DateTime? to, int limit = 5}) async => PhotoSearchResult('推定事件', [
    PhotoGroup('2012 年 6 月 · 海滩（推定）', [PhotoEvidence(4, null, DateTime(2012, 6, 30), const {})]),
  ]);

  @override
  Future<PhotoSearchResult> repeatCitiesWithDifferentPeople({int limit = 5}) async => PhotoSearchResult('推定到访', [
    PhotoGroup('杭州 · 第 1 次', [
      PhotoEvidence(1, '杭州', DateTime(2023, 1, 1), const {1: '甲', 2: '乙'}),
    ]),
    PhotoGroup('杭州 · 第 2 次', [
      PhotoEvidence(2, '杭州', DateTime(2024, 1, 1), const {3: '丙'}),
    ]),
  ]);

  @override
  Future<PhotoSearchResult> searchPhotos({String? city, String? person, List<String> people = const [], String? tag, String? description, DateTime? from, DateTime? to, int limit = 12}) async => const PhotoSearchResult('无匹配', []);
}

class _PersonSearch extends _FakeSearch {
  @override
  Future<PhotoSearchResult> searchPhotos({String? city, String? person, List<String> people = const [], String? tag, String? description, DateTime? from, DateTime? to, int limit = 12}) async {
    expect(person, '阿明');
    return PhotoSearchResult('匹配地点：东京。', [
      PhotoGroup('符合条件的照片', [
        PhotoEvidence(3, '东京', DateTime(2024, 1, 1), const {2: '阿明'}),
      ]),
    ]);
  }
}

class _DescriptionSearch extends _FakeSearch {
  String? description;

  @override
  Future<PhotoSearchResult> searchPhotos({String? city, String? person, List<String> people = const [], String? tag, String? description, DateTime? from, DateTime? to, int limit = 12}) async {
    this.description = description;
    return const PhotoSearchResult('无匹配', []);
  }
}

class _GroupSearch extends _FakeSearch {
  @override
  Future<List<String>> namedPeople() async => ['甲', '乙', '丙'];

  @override
  Future<PhotoSearchResult> searchPhotos({String? city, String? person, List<String> people = const [], String? tag, String? description, DateTime? from, DateTime? to, int limit = 12}) async {
    const photos = [
      PhotoEvidence(1, null, null, {1: '甲'}),
      PhotoEvidence(2, null, null, {2: '乙'}),
      PhotoEvidence(3, null, null, {1: '甲', 2: '乙', 4: '丁'}),
    ];
    final hits = photos.where((p) => (person == null || p.people.containsValue(person)) && people.every(p.people.containsValue)).toList();
    return PhotoSearchResult('匹配 ${hits.length} 张', [if (hits.isNotEmpty) PhotoGroup('匹配', hits)]);
  }
}

class _TowerSearch extends _FakeSearch {
  int reads = 0;

  @override
  Future<PhotoSearchResult> searchPhotos({String? city, String? person, List<String> people = const [], String? tag, String? description, DateTime? from, DateTime? to, int limit = 12}) async {
    reads++;
    if (city != '泉州' || description != '石塔') return const PhotoSearchResult('没有匹配照片', []);
    return const PhotoSearchResult('找到 1 张泉州石塔照片', [
      PhotoGroup('照片', [PhotoEvidence(7, '泉州', null, {})]),
    ]);
  }
}

http.Response _searchCalls(List<Map<String, Object?>> searches) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'choices': [
        {
          'message': {
            'role': 'assistant',
            'tool_calls': [
              for (final (i, args) in searches.indexed)
                {
                  'id': 'call-$i',
                  'type': 'function',
                  'function': {'name': 'search_library', 'arguments': jsonEncode(args)},
                },
            ],
          },
        },
      ],
    }),
  ),
  200,
);

void main() {
  test('多轮组合查询可超过三轮，重复条件直接展示最后一组本地结果', () async {
    final search = _TowerSearch();
    var rounds = 0;
    final client = MockClient((request) async {
      rounds++;
      if (rounds <= 3) {
        return _searchCalls([
          {'operation': 'search_photos', 'city': '泉州', 'description': '关键词$rounds'},
        ]);
      }
      if (rounds == 4) {
        return _searchCalls([
          {'operation': 'search_photos', 'city': '泉州', 'description': '石塔'},
        ]);
      }
      expect(rounds, 5);
      return _searchCalls([
        {'description': '石塔', 'city': '泉州', 'operation': 'search_photos'},
      ]);
    });
    final service = QwenChatService(search, client: client, key: 'test');
    addTearDown(service.dispose);
    final reply = await service.ask('找出地点在泉州并且内容与石塔相关的照片');
    expect(search.reads, 4);
    expect(reply.text, '找到 1 张泉州石塔照片');
    expect(reply.groups.single.photos.single.id, 7);
  });

  test('一轮可查多个不同条件，重复的空结果不夹带更早命中的照片', () async {
    final search = _TowerSearch();
    var rounds = 0;
    final service = QwenChatService(
      search,
      key: 'test',
      client: MockClient((request) async {
        rounds++;
        expect(rounds, lessThanOrEqualTo(2));
        return _searchCalls([
          if (rounds == 1)
            for (final term in ['灯塔', '石塔', '铁塔']) {'operation': 'search_photos', 'city': '泉州', 'description': term},
          {'operation': 'search_photos', 'city': '泉州', 'description': '木塔'},
        ]);
      }),
    );
    addTearDown(service.dispose);
    final reply = await service.ask('找泉州的照片');
    expect(search.reads, 4);
    expect(reply.text, '没有匹配照片');
    expect(reply.groups, isEmpty);
  });

  test('模型一直漏掉同框人物时结束并询问人名', () async {
    var rounds = 0;
    final service = QwenChatService(
      _FakeSearch(),
      key: 'test',
      client: MockClient((request) async {
        expect(++rounds, lessThanOrEqualTo(2));
        return _searchCalls([
          {'operation': 'search_photos', 'person': '甲'},
        ]);
      }),
    );
    addTearDown(service.dispose);
    final reply = await service.ask('找他们两人的同框照片');
    expect(reply.text, contains('名字'));
    expect(reply.groups, isEmpty);
  });

  test('tool calls merge and deduplicate photos into one result collection', () async {
    final requests = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://example.com/compatible-mode/v1/chat/completions');
      expect(request.headers['Authorization'], 'Bearer test-key');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      requests.add(body);
      if (requests.length == 1) {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'role': 'assistant',
                    'content': null,
                    'tool_calls': [
                      {
                        'id': 'call-1',
                        'type': 'function',
                        'function': {'name': 'search_library', 'arguments': '{"operation":"repeat_city_people"}'},
                      },
                      {
                        'id': 'call-2',
                        'type': 'function',
                        'function': {'name': 'search_library', 'arguments': '{"operation":"repeat_city_people"}'},
                      },
                    ],
                  },
                },
              ],
            }),
          ),
          200,
        );
      }
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': '杭州有两次推定到访，出镜人物不同。'},
              },
            ],
          }),
        ),
        200,
      );
    });
    final service = QwenChatService(_FakeSearch(), client: client, key: 'test-key', endpoint: 'https://example.com/compatible-mode/v1');
    final reply = await service.ask('哪些城市我去过两次？');
    expect(reply.groups, hasLength(1));
    expect(reply.groups.single.photos.map((photo) => photo.id).toList(), [1, 2]);
    expect(reply.groups.single.photos.first.people.values, containsAll(['甲', '乙']));
    final messages = requests.last['messages'] as List;
    expect(messages.last['role'], 'tool');
    expect(messages.last['content'], contains('丙'));
    expect(reply.text, contains('杭州'));
    service.dispose();
  });

  test('personal travel query describes the subject without requiring the user in frame', () async {
    expect(exploreSystemPrompt, contains('不要求用户本人出镜'));
    expect(exploreSystemPrompt, contains('视为用户亲自拍摄'));
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final messages = body['messages'] as List;
      if (messages.length == 2) {
        final tool = (body['tools'] as List).single as Map;
        final function = tool['function'] as Map;
        expect((function['description'] as String), contains('person 只填对方'));
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'role': 'assistant',
                    'content': null,
                    'tool_calls': [
                      {
                        'id': 'call-person',
                        'type': 'function',
                        'function': {'name': 'search_library', 'arguments': '{"operation":"search_photos","person":"阿明"}'},
                      },
                    ],
                  },
                },
              ],
            }),
          ),
          200,
        );
      }
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': '根据相册照片推定，你们去过东京。'},
              },
            ],
          }),
        ),
        200,
      );
    });
    final service = QwenChatService(_PersonSearch(), client: client, key: 'test-key');
    final reply = await service.ask('我和阿明去过哪里？');
    expect(reply.groups.single.photos.single.people, {2: '阿明'});
    service.dispose();
  });

  test('同框、追问和分别检索在模型拆成单人调用时仍返回正确的合集', () async {
    for (final (question, previous, expected) in [
      ('甲和乙同时在场的照片', '', [3]),
      ('我是说同时', '查看甲和乙的照片', [3]),
      ('甲和丙的合照', '', <int>[]),
      ('分别找甲或乙的照片', '', [1, 3, 2]),
    ]) {
      final client = MockClient((request) async {
        final messages = jsonDecode(request.body)['messages'] as List;
        final Map<String, dynamic> message;
        if (messages.last['role'] == 'tool') {
          final counts = messages.where((m) => m['role'] == 'tool').map((m) => jsonDecode(m['content'])['note']);
          if (!question.contains('分别')) expect(counts, everyElement('匹配 ${expected.length} 张'));
          message = {'role': 'assistant', 'content': '查询完成'};
        } else {
          final names = question.contains('丙') ? ['甲', '丙'] : ['甲', '乙'];
          message = {
            'role': 'assistant',
            'tool_calls': [
              for (final name in names)
                {
                  'id': 'call-$name',
                  'type': 'function',
                  'function': {
                    'name': 'search_library',
                    'arguments': jsonEncode({'operation': 'search_photos', 'person': name}),
                  },
                },
            ],
          };
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'choices': [
                {'message': message},
              ],
            }),
          ),
          200,
        );
      });
      final service = QwenChatService(_GroupSearch(), client: client, key: 'test');
      if (previous.isNotEmpty) {
        service.restoreHistory([
          {'role': 'user', 'content': previous},
        ]);
      }
      final reply = await service.ask(question);
      expect(reply.groups.expand((g) => g.photos).map((p) => p.id), expected);
      service.dispose();
    }
  });

  test('多人参数匹配同一张照片并校验输入', () async {
    final repo = _GroupSearch();
    final result = await runSearchTool(repo, {
      'operation': 'search_photos',
      'people': [' 甲', '乙'],
    });
    expect(result.groups.single.photos.single.id, 3);
    for (final invalid in [
      [],
      ['甲'],
      ['甲', ' 甲 '],
      ['甲', ''],
      ['甲', 1],
      '甲、乙',
    ]) {
      await expectLater(Future.sync(() => runSearchTool(repo, {'operation': 'search_photos', 'people': invalid})), throwsFormatException);
    }
  });

  test('unsupported operations and bad dates are rejected', () async {
    expect(() => runSearchTool(_FakeSearch(), {'operation': 'raw_cypher', 'query': 'DELETE n'}), throwsFormatException);
    expect(() => runSearchTool(_FakeSearch(), {'operation': 'search_photos', 'from': '2024-02-30'}), throwsFormatException);
  });

  test('description keywords reach the search repository', () async {
    final search = _DescriptionSearch();
    await runSearchTool(search, {'operation': 'search_photos', 'description': 'blue dress'});
    expect(search.description, 'blue dress');
  });

  test('visual event tool returns a photo collection', () async {
    final result = await runSearchTool(_FakeSearch(), {'operation': 'search_events', 'from': '2012-06-01', 'to': '2012-06-30'});
    expect(result.groups.single.photos.single.id, 4);
    expect(result.groups.single.title, contains('海滩'));
  });

  test('photo answers require local evidence', () async {
    final client = MockClient(
      (_) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': '上海有三次。'},
              },
            ],
          }),
        ),
        200,
      ),
    );
    final service = QwenChatService(_FakeSearch(), client: client, key: 'test-key');
    await expectLater(service.ask('我在上海的照片有多少张？'), throwsStateError);
    service.dispose();
  });

  test('saved chat messages keep photo groups and follow-up context', () async {
    const group = CustomMessage(
      id: 'group-1',
      authorId: 'assistant',
      metadata: {
        'title': '日本照片',
        'photoIds': [1, 2, 3, 4],
      },
    );
    final restored = Message.fromJson(group.toJson()) as CustomMessage;
    expect(restored.metadata?['photoIds'], [1, 2, 3, 4]);

    Map<String, dynamic>? requestBody;
    final client = MockClient((request) async {
      requestBody = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': '有四张。'},
              },
            ],
          }),
        ),
        200,
      );
    });
    final service = QwenChatService(_FakeSearch(), client: client, key: 'test-key');
    service.restoreHistory([
      {'role': 'user', 'content': '日本有照片吗？'},
      {'role': 'assistant', 'content': '找到四张。'},
    ]);
    await service.ask('还有多少张？');
    final messages = requestBody!['messages'] as List;
    expect(messages[1]['content'], '日本有照片吗？');
    expect(messages[2]['content'], '找到四张。');
    expect(messages.last['content'], '还有多少张？');
    service.dispose();
  });
}
