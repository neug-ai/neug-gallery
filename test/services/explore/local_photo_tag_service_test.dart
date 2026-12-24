import 'package:aves/services/explore/local_photo_tag_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('caption tags keep roadside portraits out of beach results', () {
    expect(LocalPhotoTagService.tagsFromCaption('A smiling child wearing a hat and a shirt with an American flag design.'), containsAll(['人像', '儿童']));
    expect(LocalPhotoTagService.tagsFromCaption('A family posing for a picture in a parking lot.'), containsAll(['合影', '人像']));
    expect(LocalPhotoTagService.tagsFromCaption('A woman and two children standing by cars.'), isNot(contains('海边')));
  });

  test('caption tags require visible scene words', () {
    expect(LocalPhotoTagService.tagsFromCaption('A sunset over the ocean beside a sandy beach.'), containsAll(['海边', '日落']));
    expect(LocalPhotoTagService.tagsFromCaption('A plate of fish with lime on a table.'), contains('美食'));
    expect(LocalPhotoTagService.tagsFromCaption('Trees beside a lake.'), contains('湖泊'));
    expect(LocalPhotoTagService.tagsFromCaption('Trees beside a lake.'), isNot(contains('森林')));
  });
}
