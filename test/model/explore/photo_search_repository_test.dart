import 'package:aves/model/explore/photo_search_repository.dart';
import 'package:aves/model/metadata/address.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('description search matches complete English words in one caption', () {
    expect(matchesCaption('A child wearing a blue dress beside a car.', 'blue dress'), isTrue);
    expect(matchesCaption('A child in a red dress.', 'blue dress'), isFalse);
    expect(matchesCaption('A blueberry cake on a table.', 'blue'), isFalse);
    expect(matchesCaption('公园里有木栅栏和蓝天。', '木栅栏'), isTrue);
    expect(matchesCaption('公园里有木栅栏和蓝天。', '海边'), isFalse);
    expect(matchesCaption(null, 'blue'), isFalse);
    expect(const PhotoEvidence(1, null, null, {}, caption: 'A child wearing blue.').toJson()['description'], 'A child wearing blue.');
  });

  test('temporary album keeps every photo while model evidence stays bounded', () {
    final group = PhotoGroup('日本照片', [for (var i = 0; i < 19; i++) PhotoEvidence(i, 'Tokyo', null, const {})], evidenceLimit: 12);
    expect(group.photos, hasLength(19));
    expect(group.toJson()['photoCount'], 19);
    expect(group.toJson()['photos'], hasLength(12));
  });

  test('same photo may contain several people, and visits need different sets', () {
    final photos = [
      PhotoEvidence(1, '杭州', DateTime(2023, 1, 1), const {1: '甲', 2: '乙'}),
      PhotoEvidence(2, '杭州', DateTime(2023, 1, 3), const {2: '乙'}),
      PhotoEvidence(3, '杭州', DateTime(2023, 3, 1), const {3: '丙'}),
    ];
    final groups = repeatCityGroups(photos);
    expect(groups.map((group) => group.photos.map((photo) => photo.id).toList()).toList(), [
      [1, 2],
      [3],
    ]);
    expect(groups.first.title, contains('甲、乙'));

    photos.add(PhotoEvidence(4, '杭州', DateTime(2023, 3, 2), const {1: '甲'}));
    expect(repeatCityGroups(photos), isEmpty);
  });

  test('7-day boundary and city labels use cached address', () {
    expect(cityOf(const AddressDetails(id: 1, countryCode: 'CN', adminArea: '杭州市', locality: '西湖区')), '杭州市');
    expect(cityOf(const AddressDetails(id: 2, countryCode: 'FR', adminArea: 'Île-de-France', locality: 'Paris')), 'Paris');
    const tokyo = AddressDetails(id: 3, countryCode: 'JP', countryName: 'Japan', adminArea: 'Tokyo', locality: 'Suginami');
    expect(cityOf(tokyo), 'Tokyo');
    expect(PlaceQuery('Tokyo').matches(tokyo), isTrue);
    expect(PlaceQuery('Japan').matches(tokyo), isTrue);
    expect(PlaceQuery('日本').matches(tokyo), isTrue);
    final groups = repeatCityGroups([
      PhotoEvidence(1, 'Paris', DateTime(2024, 1, 1), const {1: '甲'}),
      PhotoEvidence(2, 'Paris', DateTime(2024, 1, 8, 1), const {2: '乙'}),
    ]);
    expect(groups.length, 2);
  });

  test('地点可匹配州和完整地址中的地名，不把街道名的一部分当作州名', () {
    const address = AddressDetails(id: 1, countryCode: 'US', adminArea: 'California', locality: 'San Mateo', addressLine: '鸽点灯塔，加州，美国');
    for (final place in ['California', 'San Mateo', '加州', '鸽点灯塔', '美国']) {
      expect(PlaceQuery(place).matches(address), isTrue, reason: place);
    }
    expect(PlaceQuery('加州').matches(const AddressDetails(id: 2, countryCode: 'US', addressLine: '加州大道，美国')), isFalse);
  });

  test('同一条南安地址能用泉州中文名、连写拼音和地图拼写查到', () {
    const address = AddressDetails(
      id: 1,
      countryCode: 'CN',
      adminArea: 'Nan An Shi',
      addressLine: 'Wèi Mìng Míng De Dào Lù, Nan An Shi, Quan Zhou Shi, Fu Jian Sheng, China, 362312',
    );
    for (final city in ['泉州', '泉州市', 'Quanzhou', 'Quan Zhou Shi', 'Quánzhōu', '南安']) {
      expect(PlaceQuery(city).matches(address), isTrue, reason: city);
    }
    expect(PlaceQuery('厦门').matches(address), isFalse);
    expect(PlaceQuery('Quanzhou').matches(const AddressDetails(id: 2, countryCode: 'CN', adminArea: '泉州市')), isTrue);
  });

  test('地名匹配不会把泉州路、中文同音地名或没有城市信息的照片算作泉州', () {
    final query = PlaceQuery('泉州');
    for (final line in ['Quan Zhou Lu, Xia Men Shi, China', '全州县，广西壮族自治区', 'Zhenguo Tower, West Street, Kaiyuan, Licheng, Fujian Province, China']) {
      expect(query.matches(AddressDetails(id: 1, countryCode: 'CN', addressLine: line)), isFalse, reason: line);
    }
    expect(query.matches(null), isFalse);
    expect(PlaceQuery(' ').matches(const AddressDetails(id: 1, countryCode: 'CN')), isFalse);
  });
}
