import 'package:aves/model/face/face_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a face joins only one sufficiently distinct representative', () {
    final people = {
      1: [
        FaceMatcher.normalize([1, 0, 0]),
      ],
      2: [
        FaceMatcher.normalize([0, 1, 0]),
      ],
    };
    expect(
      FaceMatcher.match(FaceMatcher.normalize([.9, .1, 0]), people, {}),
      1,
    );
    expect(
      FaceMatcher.match(FaceMatcher.normalize([.7, .7, 0]), people, {}),
      isNull,
    );
    expect(
      FaceMatcher.match(FaceMatcher.normalize([1, 0, 0]), people, {1}),
      isNull,
    );
    expect(FaceMatcher.normalize([0, 0, 0]), isEmpty);
  });

  test('different poses can match one person without dropping the competing person margin', () {
    final people = <int, List<List<double>>>{};
    FaceMatcher.addSample(people, 1, FaceMatcher.normalize([1, 0, 0]));
    FaceMatcher.addSample(people, 1, FaceMatcher.normalize([.2, .98, 0]));
    FaceMatcher.addSample(people, 2, FaceMatcher.normalize([0, 0, 1]));
    expect(FaceMatcher.match(FaceMatcher.normalize([.1, .99, 0]), people, {}), 1);
    expect(FaceMatcher.match(FaceMatcher.normalize([0, .7, .7]), people, {}), isNull);
    expect(people[1], hasLength(2));
  });
}
