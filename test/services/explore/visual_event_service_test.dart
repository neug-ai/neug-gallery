import 'package:aves/services/explore/visual_event_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses only short visual fields, including fenced JSON', () {
    final result = parseVisualDescription('```json\n{"scene":"海边日落","placeHint":"海滩","activity":"合影"}\n```');
    expect(result, ('海边日落', '海滩', '合影'));
    expect(() => parseVisualDescription('{"scene":"海滩"}'), throwsFormatException);
  });

  test('nearby landscape and portrait photos form one tentative event without GPS', () {
    final groups = inferEventGroups([
      VisualFrame('portrait', DateTime(2012, 6, 30, 18, 30), '人物', '海滩', '合影'),
      VisualFrame('landscape', DateTime(2012, 6, 30, 18, 40), '日落', '海边', '观景'),
      VisualFrame('other', DateTime(2012, 7, 5), '城市', '街道', '步行'),
    ]);
    expect(groups.map((group) => group.map((frame) => frame.uri).toList()).toList(), [
      ['portrait', 'landscape'],
      ['other'],
    ]);
  });
}
