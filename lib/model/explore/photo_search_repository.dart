import 'package:aves/model/db/neug_store.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/location.dart';
import 'package:aves/model/explore/photo_labels.dart';
import 'package:aves/model/metadata/address.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/gallery_photos.dart';
import 'package:aves/services/ios_photos.dart';
import 'package:aves/ref/mime_types.dart';
import 'package:lpinyin/lpinyin.dart';

class PhotoEvidence {
  final int id;
  final String? city;
  final DateTime? date;
  final Map<int, String> people;
  final String? countryCode, countryName, caption;
  final List<String> tags;

  const new(this.id, this.city, this.date, this.people, {this.countryCode, this.countryName, this.caption, this.tags = const []});

  Map<String, Object?> toJson() => {
    'photoId': id,
    'city': city,
    'country': countryName,
    'date': date?.toIso8601String().split('T').first,
    'people': people.values.toList(),
    'tags': tags,
    if (caption != null) 'description': caption,
  };
}

class PhotoGroup {
  final String title;
  final List<PhotoEvidence> photos;
  final int evidenceLimit;

  const new(this.title, this.photos, {this.evidenceLimit = 8});

  Map<String, Object?> toJson() => {
    'title': title,
    'photoCount': photos.length,
    'photos': photos.take(evidenceLimit).map((photo) => photo.toJson()).toList(),
  };
}

class PhotoSearchResult {
  final String note;
  final List<PhotoGroup> groups;

  const new(this.note, this.groups);

  Map<String, Object?> toJson() => {
    'note': note,
    'groups': groups.map((group) => group.toJson()).toList(),
  };
}

/// Stable, read-only contract used by chat. The model never receives Cypher.
abstract class PhotoSearchRepository {
  Future<List<String>> namedPeople();

  Future<PhotoSearchResult> searchPhotos({String? city, String? person, List<String> people = const [], String? tag, String? description, DateTime? from, DateTime? to, int limit = 12});

  Future<PhotoSearchResult> repeatCitiesWithDifferentPeople({int limit = 5});

  Future<PhotoSearchResult> searchEvents({DateTime? from, DateTime? to, int limit = 5});
}

class NeugPhotoSearchRepository implements PhotoSearchRepository {
  final GalleryPhotos source;

  final bool resolvePersonPlaces;

  const new(this.source, {this.resolvePersonPlaces = true});

  Future<List<({AvesEntry photo, String caption})>> searchCaptions(String input) => const PhotoLabelsStore().searchCaptions(input, () => source.visibleEntries);

  @override
  Future<List<String>> namedPeople() async {
    await neugStore.init();
    if (source is IosLibrary) {
      final visible = {for (final photo in source.visibleEntries) photo.uri};
      final rows = await neugStore.query('MATCH (p:Photo)-[:HAS_FACE]->(:Face)-[:IDENTIFIES]->(n:Person) RETURN p.uri, n.name');
      return {
        for (final row in rows)
          if (visible.contains(row.first) && (row.last?.trim().isNotEmpty ?? false)) row.last!.trim(),
      }.toList();
    }
    final rows = await neugStore.query('MATCH (p:Person) RETURN p.name');
    return rows.map((row) => row.single?.trim() ?? '').where((name) => name.isNotEmpty).toList();
  }

  Future<List<PhotoEvidence>> _photos({bool resolveCities = false, String? person, Set<String> requiredPeople = const {}, PlaceQuery? place}) async {
    await neugStore.init();
    final peopleByUri = <String, Map<int, String>>{};
    for (final row in await neugStore.query('MATCH (photo:Photo)-[:HAS_FACE]->(face:Face)-[:IDENTIFIES]->(person:Person) RETURN photo.uri, person.id, person.name')) {
      final id = int.parse(row[1]!);
      peopleByUri.putIfAbsent(row[0]!, () => {})[id] = (row[2]?.trim().isNotEmpty == true) ? row[2]!.trim() : '人物#$id';
    }
    final tagSignatures = {
      for (final row in await neugStore.query('MATCH (s:LocalTagScan) RETURN s.uri, s.signature'))
        if (row[1]?.endsWith(':$localPhotoTagVersion') == true) row[0]!: row[1],
    };
    final tagsByUri = <String, List<String>>{};
    for (final row in await neugStore.query('MATCH (photo:Photo)-[:HAS_TAG]->(tag:Tag) RETURN photo.uri, tag.name')) {
      if (!tagSignatures.containsKey(row[0])) continue;
      tagsByUri.putIfAbsent(row[0]!, () => []).add(row[1]!);
    }
    final captionsByUri = <String, (String, String)>{
      for (final row in await neugStore.query('MATCH (c:LocalPhotoCaption) RETURN c.uri, c.signature, c.text')) row[0]!: (row[1]!, row[2]!),
    };
    final addressesByCoordinate = <String, AddressDetails?>{};
    final photos = <PhotoEvidence>[];
    var addressLookups = 0;
    for (final entry in source.visibleEntries) {
      if (!MimeTypes.isImage(entry.mimeType)) continue;
      final people = peopleByUri[entry.uri] ?? const <int, String>{};
      if (person != null && person.isNotEmpty && !people.values.any((name) => name.toLowerCase().contains(person.toLowerCase()))) continue;
      if (requiredPeople.isNotEmpty && !people.values.map((name) => name.toLowerCase()).toSet().containsAll(requiredPeople)) continue;
      var address = entry.addressDetails;
      if ((resolveCities || place != null) && entry.hasGps) {
        final point = entry.latLng!;
        final key = '${point.latitude.toStringAsFixed(3)},${point.longitude.toStringAsFixed(3)}';
        if (cityOf(address) != null) {
          addressesByCoordinate[key] = address;
        } else if (addressesByCoordinate.containsKey(key)) {
          address = addressesByCoordinate[key];
        } else if (addressLookups < 16) {
          // shortcut: resolve at most 16 distinct uncached positions per query; a full city index needs a background job.
          addressLookups++;
          if (source case final IosLibrary library) {
            await library.resolve(entry);
          } else {
            await entry.findAddressLine(geocoderLocale: settings.avesLocale, usePhotonFallback: true);
          }
          address = entry.addressDetails;
          addressesByCoordinate[key] = address;
        }
      }
      if (place != null && !place.matches(address)) continue;
      final caption = captionsByUri[entry.uri];
      final currentCaption = photoLabelsCurrent(caption?.$1, entry) ? caption?.$2 : null;
      photos.add(
        PhotoEvidence(
          entry.id,
          cityOf(address),
          entry.bestDate,
          people,
          countryCode: address?.countryCode,
          countryName: address?.countryName,
          caption: currentCaption,
          tags: photoLabelsCurrent(tagSignatures[entry.uri], entry) ? tagsByUri[entry.uri] ?? const [] : const [],
        ),
      );
    }
    return photos;
  }

  @override
  Future<PhotoSearchResult> searchPhotos({String? city, String? person, List<String> people = const [], String? tag, String? description, DateTime? from, DateTime? to, int limit = 12}) async {
    final place = city?.trim().isNotEmpty == true ? PlaceQuery(city!) : null;
    final requiredPeople = people.map((name) => name.trim().toLowerCase()).where((name) => name.isNotEmpty).toSet();
    final byPerson = requiredPeople.isNotEmpty || person?.isNotEmpty == true;
    final photos = await _photos(resolveCities: byPerson && resolvePersonPlaces, person: person, requiredPeople: requiredPeople, place: place);
    final requestedTag = tag?.trim();
    final matches = photos.where((photo) {
      if (requestedTag != null && requestedTag.isNotEmpty && !photo.tags.contains(requestedTag)) return false;
      if (!matchesCaption(photo.caption, description)) return false;
      if (from != null && (photo.date == null || photo.date!.isBefore(from))) return false;
      if (to != null && (photo.date == null || photo.date!.isAfter(to.add(const Duration(days: 1)).subtract(const Duration(milliseconds: 1))))) return false;
      return true;
    }).toList()..sort((a, b) => (b.date ?? DateTime(1970)).compareTo(a.date ?? DateTime(1970)));
    final places = matches.map((photo) => photo.city ?? photo.countryName).whereType<String>().toSet();
    final placeSummary = byPerson ? '匹配地点：${places.isEmpty ? '无可用地点' : places.join('、')}。' : '';
    final hasTagIndex = requestedTag == null || requestedTag.isEmpty || (await neugStore.query('MATCH (s:LocalTagScan) RETURN s.signature')).any((row) => row.single?.endsWith(':$localPhotoTagVersion') == true);
    final hasCaptions = description?.trim().isNotEmpty != true || photos.any((photo) => photo.caption != null);
    return PhotoSearchResult(
      '共找到 ${matches.length} 张照片。$placeSummary${hasTagIndex ? '' : '这些照片尚未添加场景信息。'}${hasCaptions ? '' : '这些照片尚未添加画面描述。'}',
      [
        if (matches.isNotEmpty) PhotoGroup('符合条件的照片', matches, evidenceLimit: limit.clamp(1, 24)),
      ],
    );
  }

  @override
  Future<PhotoSearchResult> repeatCitiesWithDifferentPeople({int limit = 5}) async {
    final groups = repeatCityGroups(await _photos(resolveCities: true), cityLimit: limit.clamp(1, 10));
    return PhotoSearchResult('同一城市中，相邻照片间隔不超过 7 天的记录算作一次推定到访；这些到访的出镜人物不同。', groups);
  }

  @override
  Future<PhotoSearchResult> searchEvents({DateTime? from, DateTime? to, int limit = 5}) async {
    final visible = {for (final entry in source.visibleEntries) entry.uri: entry.id};
    final evidence = {for (final photo in await _photos()) photo.id: photo};
    final rows = await neugStore.query('MATCH (p:Photo)-[:IN_EVENT]->(e:Event) RETURN e.id, e.title, e.startMillis, e.endMillis, p.uri ORDER BY e.startMillis DESC');
    final groups = <String, List<PhotoEvidence>>{};
    final titles = <String, String>{};
    for (final row in rows) {
      final start = DateTime.fromMillisecondsSinceEpoch(int.parse(row[2]!));
      final end = DateTime.fromMillisecondsSinceEpoch(int.parse(row[3]!));
      if (from != null && end.isBefore(from)) continue;
      if (to != null && start.isAfter(to.add(const Duration(days: 1)).subtract(const Duration(milliseconds: 1)))) continue;
      final id = visible[row[4]];
      if (id == null || evidence[id] == null) continue;
      final eventId = row[0]!;
      groups.putIfAbsent(eventId, () => []).add(evidence[id]!);
      titles[eventId] = row[1]!;
    }
    final result = [for (final id in groups.keys.take(limit.clamp(1, 10))) PhotoGroup(titles[id]!, groups[id]!)];
    return PhotoSearchResult('找到 ${result.length} 段按拍摄时间整理的照片记录；没有地点的照片也可能在其中。', result);
  }
}

bool matchesCaption(String? caption, String? keywords) {
  if (keywords?.trim().isNotEmpty != true) return true;
  if (caption == null) return false;
  final query = keywords!.trim().toLowerCase();
  if (RegExp(r'[^\x00-\x7F]').hasMatch(query)) return caption.toLowerCase().contains(query);
  final words = caption.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((word) => word.isNotEmpty).toSet();
  final queryWords = query.split(RegExp(r'[^a-z0-9]+')).where((word) => word.isNotEmpty);
  return queryWords.isNotEmpty && queryWords.every(words.contains);
}

String? cityOf(AddressDetails? address) {
  if (address == null) return null;
  final admin = address.adminArea?.trim();
  final locality = address.locality?.trim();
  final city = {'CN', 'JP'}.contains(address.countryCode) || (admin?.endsWith('市') ?? false) ? admin ?? locality : locality ?? admin;
  return city?.isNotEmpty == true ? city : null;
}

class PlaceQuery {
  final String _target;
  late final String _name = _placeName(_target);
  late final bool _hasHan = _han.hasMatch(_name);
  late final String _pinyin = _toPinyin(_name);

  new(String place) : _target = place.trim().toLowerCase();

  bool matches(AddressDetails? address) {
    if (address == null || _target.isEmpty) return false;
    final city = cityOf(address);
    final labels = [
      city,
      address.countryCode,
      address.countryName,
      if (address.countryCode == 'JP') ...['Japan', '日本'],
    ];
    if (labels.whereType<String>().any((v) => v.toLowerCase().contains(_target))) return true;

    final parts = address.addressLine?.split(_addressSeparator) ?? const <String>[];
    if ([address.adminArea, address.locality, ...parts].whereType<String>().any((part) => part.trim().toLowerCase() == _target)) return true;

    // Chinese addresses can also contain an accented or spaced pinyin spelling of the same place.
    final isChina = address.countryCode == 'CN' || const {'china', '中国'}.contains(address.countryName?.toLowerCase());
    if (!isChina || _name.isEmpty) return false;
    return [city, address.locality, ...parts].whereType<String>().any((part) {
      final name = _placeName(part);
      if (name == _name) return true;
      // Keep distinct Chinese names distinct even when they share a pronunciation.
      return _han.hasMatch(name) != _hasHan && _toPinyin(name) == _pinyin;
    });
  }

  static final _han = RegExp(r'[\u3400-\u9fff]');
  static final _addressSeparator = RegExp('[,，、]');
  static final _suffix = RegExp(r'(市|省|区|县|\s+(?:shi|sheng|qu|xian|city|province|district|county))$');
  static final _spacing = RegExp(r"[\s'’-]+");
  static final _tone = RegExp('[${PinyinHelper.allMarkedVowel}ü]');

  static String _placeName(String value) {
    var name = value.trim().toLowerCase();
    if (_tone.hasMatch(name)) name = PinyinHelper.convertWithoutTone(name).join(',');
    return name.replaceFirst(_suffix, '').replaceAll(_spacing, '');
  }

  static String _toPinyin(String name) => _han.hasMatch(name) ? PinyinHelper.getPinyinE(name, separator: '', defPinyin: '�') : name;
}

List<PhotoGroup> repeatCityGroups(List<PhotoEvidence> photos, {int cityLimit = 5}) {
  final byCity = <String, List<PhotoEvidence>>{};
  for (final photo in photos) {
    if (photo.city != null && photo.date != null) byCity.putIfAbsent(photo.city!, () => []).add(photo);
  }
  final result = <PhotoGroup>[];
  var matchedCities = 0;
  for (final city in byCity.keys.toList()..sort()) {
    final cityPhotos = byCity[city]!..sort((a, b) => a.date!.compareTo(b.date!));
    final visits = <List<PhotoEvidence>>[];
    for (final photo in cityPhotos) {
      if (visits.isEmpty || photo.date!.difference(visits.last.last.date!) > const Duration(days: 7)) {
        visits.add([photo]);
      } else {
        visits.last.add(photo);
      }
    }
    if (visits.length < 2) continue;
    final people = visits.map((visit) => visit.expand((photo) => photo.people.keys).toSet()).toList();
    if (people.any((ids) => ids.isEmpty)) continue;
    final allPeople = people.expand((ids) => ids).toList();
    if (allPeople.toSet().length != allPeople.length) continue;
    for (var i = 0; i < visits.length; i++) {
      final names = visits[i].expand((photo) => photo.people.values).toSet().join('、');
      result.add(PhotoGroup('$city · 第 ${i + 1} 次 · $names', visits[i]));
    }
    if (++matchedCities >= cityLimit) break;
  }
  return result;
}
