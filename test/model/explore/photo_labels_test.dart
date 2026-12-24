import 'package:aves/model/explore/photo_labels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('manual labels normalize duplicate tags and reject values NeuG cannot reopen', () {
    expect(PhotoLabels.parseTags('海边、旅行, 海边\n家人'), ['海边', '旅行', '家人']);
    expect(() => PhotoLabels.validate(['海边'], '家庭旅行'), returnsNormally);
    expect(() => PhotoLabels.validate([], '旅行' * 70), throwsFormatException);
    expect(() => PhotoLabels.validate(['海边' * 70], ''), throwsFormatException);
  });
}
