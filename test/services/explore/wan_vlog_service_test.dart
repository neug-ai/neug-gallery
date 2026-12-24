import 'dart:typed_data';

import 'package:aves/services/explore/wan_vlog_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Wan request is one 30 second 720P task with ordered private images', () {
    final request = wanVlogRequest(
      '海边',
      [
        Uint8List.fromList([1]),
        Uint8List.fromList([2]),
      ],
      ['礁石', '日落'],
    );
    expect(request['model'], 'wan3.0-video');
    expect(request['parameters'], {'resolution': '720P', 'ratio': '16:9', 'duration': 30, 'audio': true, 'prompt_extend': false});
    final input = request['input'] as Map;
    expect(input['prompt'], contains('图1（礁石）、图2（日落）'));
    expect(input['prompt'], contains('水面、倒影'));
    expect(input['prompt'], contains('镜头时长在2到6秒间变化'));
    expect(input['media'], [
      {'type': 'reference_image', 'url': 'data:image/png;base64,AQ=='},
      {'type': 'reference_image', 'url': 'data:image/png;base64,Ag=='},
    ]);
    expect(() => wanVlogRequest('空', [], []), throwsArgumentError);
  });

  test('Vlog direction follows the album instead of reusing one shot list', () {
    final city = wanVlogRequest('城市漫游', [Uint8List.fromList([1])], ['街道与建筑']);
    final mountain = wanVlogRequest('徒步', [Uint8List.fromList([1])], ['雪山']);
    expect((city['input'] as Map)['prompt'], contains('城市漫游'));
    expect((mountain['input'] as Map)['prompt'], contains('户外空间'));
    expect((city['input'] as Map)['prompt'], isNot((mountain['input'] as Map)['prompt']));
  });
}
