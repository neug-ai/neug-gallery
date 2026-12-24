import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aves/model/db/neug_store.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/face/face_matcher.dart';
import 'package:aves/model/source/gallery_photos.dart';
import 'package:aves/ref/mime_types.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class PersonAlbum {
  final int id;
  final String? name;
  final List<AvesEntry> photos;
  final String? coverPath;

  const new(this.id, this.name, this.photos, this.coverPath);
}

/// Local-only face index for the China demo. Media files are never modified.
class FaceIndex extends ChangeNotifier {
  static const _modelVersion = 'yunet-2023mar-sface-2021dec-v3';
  static const _channel = MethodChannel('deckers.thibault/aves/face_analysis');

  late final Future<void> _initialized = _open();
  late final Directory _cropDirectory;
  int _nextPersonId = 1, _nextFaceId = 1;
  Map<String, AvesEntry> _visible = {};
  List<PersonAlbum> albums = const [];
  bool scanning = false;
  bool _mergingNamedPeople = false;
  bool _stopRequested = false;
  int done = 0, total = 0, errors = 0;
  Future<void>? _scanFuture;

  Future<void> _open() async {
    await neugStore.init();
    await _migrate();
    _cropDirectory = Directory(p.join(await getDatabasesPath(), 'face_crops'));
    await _cropDirectory.create(recursive: true);
    _nextPersonId = await neugStore.nextId('Person');
    _nextFaceId = await neugStore.nextId('Face');
  }

  Future<void> _migrate() async {
    const marker = 'migration:face_index.db:v1';
    if ((await neugStore.query('MATCH (r:Record {id: \$id}) RETURN r.id', params: {'id': marker})).isNotEmpty) return;
    final path = p.join(await getDatabasesPath(), 'face_index.db');
    if (await File(path).exists()) {
      final db = await openDatabase(path, readOnly: true);
      try {
        final people = await db.query('people');
        final photos = await db.query('photos');
        final faces = await db.query('faces');
        await neugStore.transaction(() async {
          for (final row in people) {
            await neugStore.query('MERGE (p:Person {id: \$id}) SET p.name = \$name', params: {'id': row['id'], 'name': row['name'] ?? ''});
          }
          for (final row in photos) {
            await neugStore.query('MERGE (p:Photo {uri: \$uri}) SET p.signature = \$signature', params: row);
          }
          for (final row in faces) {
            await _insertFace(row['id'] as int, row['uri'] as String, row['person_id'] as int, (row['score'] as num).toDouble(), row['vector'] as String);
          }
          final photoCount = int.parse((await neugStore.query("MATCH (p:Photo) WHERE p.signature IS NOT NULL AND p.signature <> '' RETURN count(p)")).single.single!);
          final personCount = int.parse((await neugStore.query('MATCH (p:Person) RETURN count(p)')).single.single!);
          final faceCount = int.parse((await neugStore.query('MATCH (f:Face) RETURN count(f)')).single.single!);
          if (photoCount != photos.length || personCount != people.length || faceCount != faces.length) {
            throw StateError('NeuG face migration count mismatch: photos=$photoCount/${photos.length}, people=$personCount/${people.length}, faces=$faceCount/${faces.length}');
          }
          await neugStore.query('MERGE (r:Record {id: \$id}) SET r.kind = \$kind, r.payload = \$payload', params: {'id': marker, 'kind': 'migration', 'payload': '{}'});
        });
        debugPrint('NeuG migrated face index: ${photos.length} photos, ${people.length} people, ${faces.length} faces');
      } finally {
        await db.close();
      }
    } else {
      await neugStore.query('MERGE (r:Record {id: \$id}) SET r.kind = \$kind, r.payload = \$payload', params: {'id': marker, 'kind': 'migration', 'payload': '{}'});
    }
  }

  Future<void> _insertFace(int id, String uri, int personId, double score, String vector) async {
    final chunks = splitNeugString(vector);
    await neugStore.query(
      'MERGE (f:Face {id: \$id}) SET f.uri = \$uri, f.personId = \$personId, f.score = \$score, f.vector = \$vector, f.vectorPartCount = \$partCount',
      params: {'id': id, 'uri': uri, 'personId': personId, 'score': score, 'vector': chunks.first, 'partCount': chunks.length - 1},
    );
    for (var i = 1; i < chunks.length; i++) {
      final partId = 'face:$id:$i';
      await neugStore.query('CREATE (:RecordPart {id: \$id, seq: \$seq, payload: \$payload})', params: {'id': partId, 'seq': i, 'payload': chunks[i]});
      await neugStore.query('MATCH (f:Face {id: \$faceId}), (p:RecordPart {id: \$partId}) CREATE (f)-[:HAS_VECTOR_PART]->(p)', params: {'faceId': id, 'partId': partId});
    }
    await neugStore.query('MATCH (p:Photo {uri: \$uri}), (f:Face {id: \$id}) CREATE (p)-[:HAS_FACE]->(f)', params: {'uri': uri, 'id': id});
    await neugStore.query('MATCH (f:Face {id: \$id}), (p:Person {id: \$personId}) CREATE (f)-[:IDENTIFIES]->(p)', params: {'id': id, 'personId': personId});
  }

  Future<String> _readVector(int id, String first, int partCount) async {
    if (partCount == 0) return first;
    final parts = await neugStore.query('MATCH (f:Face {id: \$id})-[:HAS_VECTOR_PART]->(p:RecordPart) RETURN p.seq, p.payload ORDER BY p.seq', params: {'id': id});
    if (parts.length != partCount) throw StateError('Incomplete NeuG face vector $id');
    return '$first${parts.map((row) => row[1]!).join()}';
  }

  Future<void> _deleteFaces(String uri) async {
    await neugStore.query('MATCH (p:Photo {uri: \$uri})-[:HAS_FACE]->(f:Face)-[:HAS_VECTOR_PART]->(part:RecordPart) DETACH DELETE part', params: {'uri': uri});
    await neugStore.query('MATCH (p:Photo {uri: \$uri})-[:HAS_FACE]->(f:Face) DETACH DELETE f', params: {'uri': uri});
  }

  Future<void> refresh(GalleryPhotos source) async {
    await _initialized;
    _visible = {for (final entry in source.visibleEntries) entry.uri: entry};
    if (!scanning) await _removeStaleCrops();
    await _loadAlbums();
    await _mergeNamedPeople();
  }

  Future<void> _loadAlbums() async {
    final rows = await neugStore.query('MATCH (photo:Photo)-[:HAS_FACE]->(f:Face)-[:IDENTIFIES]->(p:Person) RETURN p.id, photo.uri, p.name, f.id ORDER BY f.score DESC');
    final uris = <int, Set<String>>{};
    final names = <int, String?>{};
    final covers = <int, String>{};
    final cropFiles = <String>{};
    await for (final file in _cropDirectory.list()) {
      if (file is File) cropFiles.add(p.basename(file.path));
    }
    for (final row in rows) {
      final id = int.parse(row[0]!);
      final uri = row[1]!;
      if (!_visible.containsKey(uri)) continue;
      uris.putIfAbsent(id, () => {}).add(uri);
      names[id] = row[2]?.isEmpty == true ? null : row[2];
      final cropName = '${row[3]}.jpg';
      if (!covers.containsKey(id) && cropFiles.contains(cropName)) covers[id] = p.join(_cropDirectory.path, cropName);
    }
    albums = [
      for (final item in uris.entries)
        PersonAlbum(
          item.key,
          names[item.key],
          (item.value.map((uri) => _visible[uri]).nonNulls.toList()..sort(
            (a, b) => (b.bestDate ?? DateTime(1970)).compareTo(
              a.bestDate ?? DateTime(1970),
            ),
          )),
          covers[item.key],
        ),
    ]..sort((a, b) => b.photos.length.compareTo(a.photos.length));
    notifyListeners();
  }

  Future<void> scan(GalleryPhotos source) async {
    if (scanning) {
      await _scanFuture;
      return;
    }
    scanning = true;
    _stopRequested = false;
    done = 0;
    errors = 0;
    notifyListeners();
    _scanFuture = _runScan(source);
    try {
      await _scanFuture;
    } finally {
      scanning = false;
      _scanFuture = null;
      notifyListeners();
    }
  }

  Future<void> _runScan(GalleryPhotos source) async {
    await _initialized;
    await refresh(source);
    final photos = source.sortedEntriesByDate.where((entry) => MimeTypes.isImage(entry.mimeType)).toList();
    total = photos.length;
    final currentUris = photos.map((entry) => entry.uri).toSet();
    final indexed = {
      for (final row in await neugStore.query("MATCH (p:Photo) WHERE p.signature IS NOT NULL AND p.signature <> '' RETURN p.uri, p.signature")) row[0]!: row[1]!,
    };
    for (final uri in indexed.keys.where((uri) => !currentUris.contains(uri))) {
      await neugStore.transaction(() async {
        await neugStore.deletePhotoIfUnreferenced(uri);
        await _deleteFaces(uri);
        await neugStore.query("MATCH (p:Photo {uri: \$uri}) SET p.signature = ''", params: {'uri': uri});
      });
    }
    final representatives = <int, List<List<double>>>{};
    await neugStore.readTransaction(() async {
      final existingFaces = await neugStore.query('MATCH (f:Face) RETURN f.id, f.personId, f.vector, f.vectorPartCount ORDER BY f.score DESC');
      for (final row in existingFaces) {
        final id = int.parse(row[1]!);
        FaceMatcher.addSample(
          representatives,
          id,
          (jsonDecode(await _readVector(int.parse(row[0]!), row[2]!, int.tryParse(row[3] ?? '') ?? 0)) as List).cast<num>().map((v) => v.toDouble()).toList(),
        );
      }
    });

    for (final photo in photos) {
      if (_stopRequested) break;
      final signature = '${photo.dateModifiedMillis}:${photo.sizeBytes}:$_modelVersion';
      if (indexed[photo.uri] != signature) {
        try {
          final raw =
              await _channel.invokeListMethod<dynamic>('analyze', {
                'uri': photo.uri,
              }) ??
              const [];
          if (_stopRequested) break;
          final vectors = <(List<double>, double, Uint8List)>[];
          for (final item in raw) {
            final face = item as Map;
            final vector = FaceMatcher.normalize(
              (face['vector'] as List).cast<num>().map((v) => v.toDouble()).toList(),
            );
            if (vector.isNotEmpty) {
              final crop = face['crop'] as Uint8List;
              if (crop.isEmpty) throw StateError('Empty face crop');
              vectors.add((vector, (face['score'] as num).toDouble(), crop));
            }
          }
          final detected = <(int, List<double>, double)>[];
          for (final (vector, score, crop) in vectors) {
            final id = _nextFaceId++;
            await File(p.join(_cropDirectory.path, '$id.jpg')).writeAsBytes(crop);
            detected.add((id, vector, score));
          }
          final newSamples = <int, List<List<double>>>{};
          await neugStore.transaction(() async {
            await _deleteFaces(photo.uri);
            await neugStore.query('MERGE (p:Photo {uri: \$uri}) SET p.signature = \$signature', params: {'uri': photo.uri, 'signature': signature});
            final usedInPhoto = <int>{};
            for (final (faceId, vector, score) in detected) {
              var personId = FaceMatcher.match(
                vector,
                representatives,
                usedInPhoto,
              );
              if (personId == null) {
                personId = _nextPersonId++;
                await neugStore.query('CREATE (:Person {id: \$id})', params: {'id': personId});
              }
              usedInPhoto.add(personId);
              await _insertFace(faceId, photo.uri, personId, score, jsonEncode(vector));
              newSamples.putIfAbsent(personId, () => []).add(vector);
            }
          });
          for (final entry in newSamples.entries) {
            for (final vector in entry.value) {
              FaceMatcher.addSample(representatives, entry.key, vector);
            }
          }
          indexed[photo.uri] = signature;
        } catch (error) {
          errors++;
          debugPrint('Failed to index faces for ${photo.uri}: $error');
        }
      }
      done++;
      if (done % 10 == 0 || done == total) notifyListeners();
    }
    await _removeStaleCrops();
    await _loadAlbums();
  }

  Future<void> _removeStaleCrops() async {
    final faceIds = {for (final row in await neugStore.query('MATCH (f:Face) RETURN f.id')) int.parse(row[0]!)};
    await for (final file in _cropDirectory.list()) {
      if (file is File && !faceIds.contains(int.tryParse(p.basenameWithoutExtension(file.path)))) await file.delete();
    }
  }

  void stop() => _stopRequested = true;

  // Hide cached covers immediately when PhotoKit access is reduced.
  void hideAlbums() {
    stop();
    _visible = {};
    albums = [];
    notifyListeners();
  }

  Future<void> rename(int personId, String name) async {
    await _initialized;
    await neugStore.query('MATCH (p:Person {id: \$id}) SET p.name = \$name', params: {'id': personId, 'name': name.trim()});
    await _loadAlbums();
    await _mergeNamedPeople();
  }

  Future<void> _mergeNamedPeople() async {
    if (scanning || _mergingNamedPeople) return;
    _mergingNamedPeople = true;
    try {
      while (true) {
        (int, int)? pair;
        for (var i = 0; i < albums.length && pair == null; i++) {
          final target = albums[i];
          final name = target.name?.trim().toLowerCase();
          if (name == null || name.isEmpty) continue;
          final targetUris = target.photos.map((photo) => photo.uri).toSet();
          for (final source in albums.skip(i + 1)) {
            if (source.name?.trim().toLowerCase() != name) continue;
            if (source.photos.any((photo) => targetUris.contains(photo.uri))) continue;
            pair = (source.id, target.id);
            break;
          }
        }
        if (pair == null) break;
        assert(pair.$1 != pair.$2);
        await merge(pair.$1, pair.$2);
      }
    } finally {
      _mergingNamedPeople = false;
    }
  }

  Future<void> merge(int fromId, int intoId) async {
    await _initialized;
    if (scanning || fromId == intoId) throw StateError('Cannot merge people during a scan');
    final from = albums.where((album) => album.id == fromId).firstOrNull;
    final into = albums.where((album) => album.id == intoId).firstOrNull;
    if (from == null || into == null) throw StateError('Person album is no longer available');
    if (from.photos.map((photo) => photo.uri).toSet().intersection(into.photos.map((photo) => photo.uri).toSet()).isNotEmpty) {
      throw StateError('People appearing in the same photo cannot be merged');
    }
    final faceIds = [
      for (final row in await neugStore.query('MATCH (f:Face)-[:IDENTIFIES]->(p:Person {id: \$id}) RETURN f.id', params: {'id': fromId})) int.parse(row.single!),
    ];
    await neugStore.transaction(() async {
      if (into.name == null && from.name != null) {
        await neugStore.query('MATCH (p:Person {id: \$id}) SET p.name = \$name', params: {'id': intoId, 'name': from.name});
      }
      for (final id in faceIds) {
        await neugStore.query('MATCH (f:Face {id: \$id})-[e:IDENTIFIES]->(p:Person {id: \$fromId}) DELETE e', params: {'id': id, 'fromId': fromId});
        await neugStore.query('MATCH (f:Face {id: \$id}) SET f.personId = \$intoId', params: {'id': id, 'intoId': intoId});
        await neugStore.query('MATCH (f:Face {id: \$id}), (p:Person {id: \$intoId}) CREATE (f)-[:IDENTIFIES]->(p)', params: {'id': id, 'intoId': intoId});
      }
      await neugStore.query('MATCH (p:Person {id: \$id}) DETACH DELETE p', params: {'id': fromId});
    });
    await _loadAlbums();
  }

  Future<void> clear() async {
    stop();
    await _scanFuture;
    await _initialized;
    await neugStore.transaction(() async {
      await neugStore.query('MATCH (f:Face)-[:HAS_VECTOR_PART]->(part:RecordPart) DETACH DELETE part');
      await neugStore.query('MATCH (f:Face) DETACH DELETE f');
      await neugStore.query('MATCH (p:Person) DETACH DELETE p');
      await neugStore.query("MATCH (p:Photo) SET p.signature = ''");
    });
    await _cropDirectory.delete(recursive: true);
    await _cropDirectory.create(recursive: true);
    albums = const [];
    done = total = errors = 0;
    notifyListeners();
  }
}

final faceIndex = FaceIndex();
