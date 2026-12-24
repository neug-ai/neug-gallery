import 'dart:convert';
import 'dart:io';

import 'package:aves/model/covers.dart';
import 'package:aves/model/db/db.dart';
import 'package:aves/model/db/db_sqflite_schema.dart';
import 'package:aves/model/db/neug_store.dart';
import 'package:aves/model/dynamic_albums.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/favourites.dart';
import 'package:aves/model/filters/filters.dart';
import 'package:aves/model/metadata/address.dart';
import 'package:aves/model/metadata/catalog.dart';
import 'package:aves/model/metadata/trash.dart';
import 'package:aves/model/vaults/details.dart';
import 'package:aves/model/viewer/video_playback.dart';
import 'package:aves/services/common/services.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// China media cache in NeuG. SQLite is opened read-only once for migration.
class NeugLocalMediaDb implements LocalMediaDb {
  static const _tables = SqfliteLocalMediaDbSchema.allTables;
  static const _keys = {
    'entry': 'id',
    'dateTaken': 'id',
    'metadata': 'id',
    'address': 'id',
    'favourites': 'id',
    'covers': 'filter',
    'dynamicAlbums': 'name',
    'vaults': 'name',
    'trash': 'id',
    'videoPlayback': 'id',
    'debug': 'id',
    'migration': 'id',
  };
  static const _migrationKey = 'migration:metadata.db:v1';
  int _lastId = 0;
  int _lastDebugId = 0;

  @override
  int get nextId => ++_lastId;

  @override
  Future<String> get path async {
    await neugStore.init();
    return neugStore.path;
  }

  String _id(String kind, Object key) => sha256.convert(utf8.encode('$kind:$key')).toString();

  Future<Map<String, Object?>> _decode(String id, String first, int partCount) async {
    if (partCount == 0) return (jsonDecode(first) as Map).cast<String, Object?>();
    final parts = await neugStore.query('MATCH (r:Record {id: \$id})-[:HAS_PART]->(p:RecordPart) RETURN p.seq, p.payload ORDER BY p.seq', params: {'id': id});
    if (parts.length != partCount) throw StateError('Incomplete NeuG record $id');
    return (jsonDecode('$first${parts.map((row) => row[1]!).join()}') as Map).cast<String, Object?>();
  }

  Future<Map<String, Object?>?> _one(String kind, Object key) => neugStore.readTransaction(() async {
    final id = _id(kind, key);
    final rows = await neugStore.query('MATCH (r:Record {id: \$id}) RETURN r.payload, r.partCount', params: {'id': id});
    return rows.isEmpty ? null : await _decode(id, rows.single[0]!, int.tryParse(rows.single[1] ?? '') ?? 0);
  });

  Future<List<Map<String, Object?>>> _all(String kind) => neugStore.readTransaction(
    () async => [
      for (final row in await neugStore.query('MATCH (r:Record) WHERE r.kind = \$kind RETURN r.id, r.payload, r.partCount', params: {'kind': kind})) await _decode(row[0]!, row[1]!, int.tryParse(row[2] ?? '') ?? 0),
    ],
  );

  Future<List<Map<String, Object?>>> _byIds(String kind, Set<int> ids) => neugStore.readTransaction(() async {
    if (ids.isEmpty) return [];
    return [
      for (final row in await neugStore.query('MATCH (r:Record) WHERE r.id IN \$ids RETURN r.id, r.payload, r.partCount', params: {'ids': ids.map((id) => _id(kind, id)).toList()}))
        await _decode(row[0]!, row[1]!, int.tryParse(row[2] ?? '') ?? 0),
    ];
  });

  Future<void> _put(String kind, Map<String, Object?> row) async {
    final id = _id(kind, row[_keys[kind]]!);
    final chunks = splitNeugString(jsonEncode(row));
    final params = <String, Object?>{
      'id': id,
      'kind': kind,
      'payload': chunks.first,
      'partCount': chunks.length - 1,
      'uri': kind == 'entry' ? row['uri'] ?? '' : '',
      'title': kind == 'entry' ? row['title'] ?? '' : '',
      'dateMillis': kind == 'entry'
          ? row['sourceDateTakenMillis'] ?? 0
          : kind == 'metadata'
          ? row['dateMillis'] ?? 0
          : 0,
      'latitude': kind == 'metadata' ? row['latitude'] ?? 999.0 : 999.0,
      'longitude': kind == 'metadata' ? row['longitude'] ?? 999.0 : 999.0,
    };
    await neugStore.query(
      'MERGE (r:Record {id: \$id}) SET r.kind = \$kind, r.payload = \$payload, r.partCount = \$partCount, r.uri = \$uri, r.title = \$title, r.dateMillis = \$dateMillis, r.latitude = \$latitude, r.longitude = \$longitude',
      params: params,
    );
    await neugStore.query('MATCH (r:Record {id: \$id})-[:HAS_PART]->(p:RecordPart) DETACH DELETE p', params: {'id': id});
    for (var i = 1; i < chunks.length; i++) {
      final partId = '$id:$i';
      await neugStore.query('CREATE (:RecordPart {id: \$id, seq: \$seq, payload: \$payload})', params: {'id': partId, 'seq': i, 'payload': chunks[i]});
      await neugStore.query('MATCH (r:Record {id: \$recordId}), (p:RecordPart {id: \$partId}) CREATE (r)-[:HAS_PART]->(p)', params: {'recordId': id, 'partId': partId});
    }
    if (kind == 'entry') {
      final previous = await neugStore.query('MATCH (r:Record {id: \$id})-[:MEDIA_PHOTO]->(p:Photo) RETURN p.uri, p.signature', params: {'id': id});
      final oldUri = previous.isEmpty ? null : previous.single[0];
      final newUri = row['uri'] as String;
      final moved = oldUri != null && oldUri != newUri;
      final canMoveFaces =
          moved &&
          (await neugStore.query('MATCH (p:Photo {uri: \$uri}) RETURN p.uri', params: {'uri': newUri})).isEmpty &&
          (await neugStore.query('MATCH (r:Record)-[:MEDIA_PHOTO]->(p:Photo {uri: \$uri}) RETURN r.id', params: {'uri': oldUri})).length == 1;
      final movedFaceIds = canMoveFaces
          ? [
              for (final face in await neugStore.query('MATCH (p:Photo {uri: \$uri})-[:HAS_FACE]->(f:Face) RETURN f.id', params: {'uri': oldUri})) int.parse(face.single!),
            ]
          : const <int>[];
      await neugStore.query('MERGE (p:Photo {uri: \$uri})', params: {'uri': row['uri']});
      if (canMoveFaces) {
        if (previous.single[1] != null) await neugStore.query('MATCH (p:Photo {uri: \$uri}) SET p.signature = \$signature', params: {'uri': newUri, 'signature': previous.single[1]});
        final tagState = await neugStore.query('MATCH (s:LocalTagScan {uri: \$uri}) RETURN s.signature', params: {'uri': oldUri});
        if (tagState.isNotEmpty) {
          await neugStore.query('MERGE (s:LocalTagScan {uri: \$uri}) SET s.signature = \$signature', params: {'uri': newUri, 'signature': tagState.single.single});
          for (final tag in await neugStore.query('MATCH (p:Photo {uri: \$uri})-[:HAS_TAG]->(t:Tag) RETURN t.name', params: {'uri': oldUri})) {
            await neugStore.query('MATCH (p:Photo {uri: \$uri}), (t:Tag {name: \$name}) CREATE (p)-[:HAS_TAG]->(t)', params: {'uri': newUri, 'name': tag.single});
          }
        }
        final caption = await neugStore.query('MATCH (c:LocalPhotoCaption {uri: \$uri}) RETURN c.signature, c.text', params: {'uri': oldUri});
        if (caption.isNotEmpty) {
          await neugStore.query('MERGE (c:LocalPhotoCaption {uri: \$uri}) SET c.signature = \$signature, c.text = \$text', params: {'uri': newUri, 'signature': caption.single[0], 'text': caption.single[1]});
          await neugStore.query('MATCH (p:Photo {uri: \$uri}), (c:LocalPhotoCaption {uri: \$uri}) CREATE (p)-[:HAS_CAPTION]->(c)', params: {'uri': newUri});
        }
        for (final faceId in movedFaceIds) {
          await neugStore.query('MATCH (p:Photo {uri: \$uri})-[e:HAS_FACE]->(f:Face {id: \$faceId}) DELETE e', params: {'uri': oldUri, 'faceId': faceId});
          await neugStore.query('MATCH (p:Photo {uri: \$uri}), (f:Face {id: \$faceId}) CREATE (p)-[:HAS_FACE]->(f)', params: {'uri': newUri, 'faceId': faceId});
          await neugStore.query('MATCH (f:Face {id: \$faceId}) SET f.uri = \$uri', params: {'uri': newUri, 'faceId': faceId});
        }
      }
      await neugStore.query('MATCH (r:Record {id: \$id})-[e:MEDIA_PHOTO]->(p:Photo) DELETE e', params: {'id': id});
      await neugStore.query('MATCH (r:Record {id: \$id}), (p:Photo {uri: \$uri}) CREATE (r)-[:MEDIA_PHOTO]->(p)', params: {'id': id, 'uri': row['uri']});
      if (moved) await neugStore.deletePhotoIfUnreferenced(oldUri);
      await neugStore.query('MATCH (m:Record {id: \$id})-[e:HAS_METADATA]->(d:Record) DELETE e', params: {'id': id});
      await neugStore.query('MATCH (m:Record {id: \$id}), (d:Record {id: \$metadataId}) CREATE (m)-[:HAS_METADATA]->(d)', params: {'id': id, 'metadataId': _id('metadata', row['id']!)});
    } else if (kind == 'metadata') {
      final mediaId = _id('entry', row['id']!);
      await neugStore.query('MATCH (d:Record {id: \$id})<-[e:HAS_METADATA]-(m:Record) DELETE e', params: {'id': id});
      await neugStore.query('MATCH (m:Record {id: \$mediaId}), (d:Record {id: \$id}) CREATE (m)-[:HAS_METADATA]->(d)', params: {'mediaId': mediaId, 'id': id});
    }
  }

  Future<void> _putAll(String kind, Iterable<Map<String, Object?>> rows) async {
    await neugStore.transaction(() async {
      for (final row in rows) {
        await _put(kind, row);
      }
    });
  }

  Future<void> _delete(String kind, Object key) async {
    final id = _id(kind, key);
    await neugStore.query('MATCH (r:Record {id: \$id})-[:HAS_PART]->(p:RecordPart) DETACH DELETE p', params: {'id': id});
    await neugStore.query('MATCH (r:Record {id: \$id}) DETACH DELETE r', params: {'id': id});
  }

  Future<int> _clear(String kind) async {
    final count = (await _all(kind)).length;
    await neugStore.query('MATCH (r:Record)-[:HAS_PART]->(p:RecordPart) WHERE r.kind = \$kind DETACH DELETE p', params: {'kind': kind});
    await neugStore.query('MATCH (r:Record) WHERE r.kind = \$kind DETACH DELETE r', params: {'kind': kind});
    return count;
  }

  @override
  Future<void> init() async {
    await neugStore.init();
    await _migrate();
    for (final row in await _all('entry')) {
      final id = row['id'] as int;
      if (id > _lastId) _lastId = id;
    }
    for (final row in await _all('debug')) {
      final id = row['id'] as int;
      if (id > _lastDebugId) _lastDebugId = id;
    }
  }

  Future<void> _migrate() async {
    if (await _one('migration', _migrationKey) != null) return;
    final legacy = p.join(await getDatabasesPath(), 'metadata.db');
    if (!await File(legacy).exists()) {
      await neugStore.transaction(() async => _put('migration', {'id': _migrationKey, 'done': true}));
      return;
    }
    final db = await openDatabase(legacy, readOnly: true);
    try {
      final tables = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'")).map((row) => row['name']).toSet();
      for (final table in _tables) {
        if (!tables.contains(table)) continue;
        var offset = 0;
        while (true) {
          final rows = await db.query(table, limit: 500, offset: offset);
          // Repeated batches are safe if the app stops before the marker is written.
          await _putAll(table, rows);
          if (rows.length < 500) break;
          offset += rows.length;
        }
        final expected = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM "$table"')) ?? 0;
        final actual = (await _all(table)).length;
        if (actual != expected) throw StateError('NeuG migration count mismatch for $table: $actual/$expected');
        debugPrint('NeuG migrated $table: $actual rows');
      }
      await neugStore.transaction(() async => _put('migration', {'id': _migrationKey, 'done': true}));
    } finally {
      await db.close();
    }
  }

  @override
  Future<int> dbFileSize() async {
    var size = 0;
    await for (final item in Directory(await path).list(recursive: true)) {
      if (item is File) size += await item.length();
    }
    return size;
  }

  @override
  Future<void> reset() async {
    await neugStore.transaction(() async {
      for (final kind in _tables) {
        await _clear(kind);
      }
    });
    _lastId = _lastDebugId = 0;
  }

  @override
  Future<void> removeIds(Set<int> ids, {Set<EntryDataType>? dataTypes}) async {
    final types = dataTypes ?? EntryDataType.values.toSet();
    final removedFaceIds = <int>{};
    await neugStore.transaction(() async {
      for (final id in ids) {
        if (types.contains(EntryDataType.basic)) {
          final entryId = _id('entry', id);
          final uris = [
            for (final row in await neugStore.query('MATCH (r:Record {id: \$id})-[:MEDIA_PHOTO]->(p:Photo) RETURN p.uri', params: {'id': entryId})) row.single!,
          ];
          await _delete('entry', id);
          for (final uri in uris) {
            removedFaceIds.addAll(await neugStore.deletePhotoIfUnreferenced(uri));
          }
        }
        if (types.contains(EntryDataType.catalog)) {
          await _delete('dateTaken', id);
          await _delete('metadata', id);
        }
        if (types.contains(EntryDataType.address)) await _delete('address', id);
        if (types.contains(EntryDataType.references)) {
          for (final kind in ['favourites', 'trash', 'videoPlayback']) {
            await _delete(kind, id);
          }
          for (final row in (await _all('covers')).where((row) => row['entryId'] == id)) {
            await _delete('covers', row['filter']!);
          }
        }
      }
    });
    if (removedFaceIds.isNotEmpty) {
      final directory = p.join(await getDatabasesPath(), 'face_crops');
      for (final id in removedFaceIds) {
        try {
          final file = File(p.join(directory, '$id.jpg'));
          if (await file.exists()) await file.delete();
        } catch (error) {
          debugPrint('Could not remove face crop $id: $error');
        }
      }
    }
  }

  @override
  Future<void> clearEntries() async => await neugStore.transaction(() async => _clear('entry'));

  @override
  Future<Set<AvesEntry>> loadEntries({int? origin, String? directory}) async {
    final separator = pContext.separator;
    final prefix = directory == null
        ? null
        : directory.endsWith(separator)
        ? directory
        : '$directory$separator';
    return {
      for (final row in await _all('entry'))
        if ((origin == null || row['origin'] == origin) && (prefix == null || ((row['path'] as String?)?.startsWith(prefix) == true && !(row['path'] as String).substring(prefix.length).contains(separator)))) AvesEntry.fromMap(row),
    };
  }

  @override
  Future<Set<AvesEntry>> loadEntriesById(Set<int> ids) async => (await _byIds('entry', ids)).map(AvesEntry.fromMap).toSet();

  @override
  Future<void> insertEntries(Set<AvesEntry> entries) async => await _putAll('entry', entries.map((entry) => entry.toDatabaseMap()));

  @override
  Future<void> updateEntry(int id, AvesEntry entry) async {
    await neugStore.transaction(() async {
      if (id != entry.id) await _delete('entry', id);
      await _put('entry', entry.toDatabaseMap());
    });
  }

  @override
  Future<Set<AvesEntry>> searchLiveEntries(String query, {int? limit}) async {
    final matches =
        (await _all('entry')).where((row) => row['trashed'] == 0 && ((row['title'] as String? ?? '').toLowerCase().contains(query.toLowerCase()) || (row['path'] as String? ?? '').toLowerCase().contains(query.toLowerCase()))).toList()
          ..sort((a, b) => ((b['sourceDateTakenMillis'] as int?) ?? 0).compareTo((a['sourceDateTakenMillis'] as int?) ?? 0));
    return (limit == null ? matches : matches.take(limit)).map(AvesEntry.fromMap).toSet();
  }

  @override
  Future<Set<AvesEntry>> searchLiveDuplicates(int origin, Set<AvesEntry>? entries) async {
    final allowed = entries?.map((entry) => entry.contentId).toSet();
    final groups = <int?, List<Map<String, Object?>>>{};
    for (final row in await _all('entry')) {
      final contentId = row['contentId'] as int?;
      if (row['origin'] != origin || row['trashed'] != 0 || (allowed != null && !allowed.contains(contentId))) continue;
      groups.putIfAbsent(contentId, () => []).add(row);
    }
    return {
      for (final group in groups.values)
        if (group.length > 1) AvesEntry.fromMap(group.reduce((a, b) => (a['id'] as int) > (b['id'] as int) ? a : b)),
    };
  }

  @override
  Future<void> clearDates() async => await neugStore.transaction(() async => _clear('dateTaken'));

  @override
  Future<Map<int?, int?>> loadDates() async => {
    for (final row in await _all('dateTaken')) row['id'] as int: row['dateMillis'] as int? ?? 0,
  };

  @override
  Future<void> clearCatalogMetadata() async => await neugStore.transaction(() async => _clear('metadata'));

  @override
  Future<Set<CatalogMetadata>> loadCatalogMetadata() async => (await _all('metadata')).map(CatalogMetadata.fromMap).toSet();

  @override
  Future<Set<CatalogMetadata>> loadCatalogMetadataById(Set<int> ids) async => (await _byIds('metadata', ids)).map(CatalogMetadata.fromMap).toSet();

  @override
  Future<void> saveCatalogMetadata(Set<CatalogMetadata> metadataEntries) async {
    try {
      await neugStore.transaction(() async {
        for (final metadata in metadataEntries) {
          await _saveMetadata(metadata);
        }
      });
    } catch (error, stack) {
      debugPrint('$runtimeType failed to save metadata with error=$error\n$stack');
      rethrow;
    }
  }

  Future<void> _saveMetadata(CatalogMetadata metadata) async {
    if (metadata.dateMillis != 0) await _put('dateTaken', {'id': metadata.id, 'dateMillis': metadata.dateMillis});
    await _put('metadata', metadata.toDbMap());
  }

  @override
  Future<void> updateCatalogMetadata(int id, CatalogMetadata? metadata) async {
    await neugStore.transaction(() async {
      await _delete('dateTaken', id);
      await _delete('metadata', id);
      if (metadata != null) await _saveMetadata(metadata);
    });
  }

  @override
  Future<void> clearAddresses() async => await neugStore.transaction(() async => _clear('address'));

  @override
  Future<Set<AddressDetails>> loadAddresses() async => (await _all('address')).map(AddressDetails.fromMap).toSet();

  @override
  Future<Set<AddressDetails>> loadAddressesById(Set<int> ids) async => (await _byIds('address', ids)).map(AddressDetails.fromMap).toSet();

  @override
  Future<void> saveAddresses(Set<AddressDetails> addresses) async => await _putAll('address', addresses.map((row) => row.toDbMap()));

  @override
  Future<void> updateAddress(int id, AddressDetails? address) async {
    await neugStore.transaction(() async {
      await _delete('address', id);
      if (address != null) await _put('address', address.toDbMap());
    });
  }

  @override
  Future<void> clearVaults() async => await neugStore.transaction(() async => _clear('vaults'));

  @override
  Future<Set<VaultDetails>> loadAllVaults() async => (await _all('vaults')).map(VaultDetails.fromMap).toSet();

  @override
  Future<void> addVaults(Set<VaultDetails> rows) async => await _putAll('vaults', rows.map((row) => row.toDbMap()));

  @override
  Future<void> updateVault(String oldName, VaultDetails row) async {
    await neugStore.transaction(() async {
      await _delete('vaults', oldName);
      await _put('vaults', row.toDbMap());
    });
  }

  @override
  Future<void> removeVaults(Set<VaultDetails> rows) async => await neugStore.transaction(() async {
    for (final row in rows) {
      await _delete('vaults', row.name);
    }
  });

  @override
  Future<void> clearTrashDetails() async => await neugStore.transaction(() async => _clear('trash'));

  @override
  Future<Set<TrashDetails>> loadAllTrashDetails() async => (await _all('trash')).map(TrashDetails.fromMap).toSet();

  @override
  Future<void> updateTrash(int id, TrashDetails? details) async {
    await neugStore.transaction(() async {
      await _delete('trash', id);
      if (details != null) await _put('trash', details.toDbMap());
    });
  }

  @override
  Future<void> clearFavourites() async => await neugStore.transaction(() async => _clear('favourites'));

  @override
  Future<Set<FavouriteRow>> loadAllFavourites() async => (await _all('favourites')).map(FavouriteRow.fromMap).toSet();

  @override
  Future<void> addFavourites(Set<FavouriteRow> rows) async => await _putAll('favourites', rows.map((row) => row.toDbMap()));

  @override
  Future<void> updateFavouriteId(int id, FavouriteRow row) async {
    await neugStore.transaction(() async {
      await _delete('favourites', id);
      await _put('favourites', row.toDbMap());
    });
  }

  @override
  Future<void> removeFavourites(Set<FavouriteRow> rows) async => await neugStore.transaction(() async {
    for (final row in rows) {
      await _delete('favourites', row.entryId);
    }
  });

  @override
  Future<void> clearCovers() async => await neugStore.transaction(() async => _clear('covers'));

  @override
  Future<Set<CoverRow>> loadAllCovers() async => (await _all('covers')).map(CoverRow.fromMap).nonNulls.toSet();

  @override
  Future<void> addCovers(Set<CoverRow> rows) async => await _putAll('covers', rows.map((row) => row.toDbMap()));

  @override
  Future<void> updateCoverEntryId(int id, CoverRow row) async {
    await neugStore.transaction(() async {
      for (final old in (await _all('covers')).where((old) => old['entryId'] == id)) {
        await _delete('covers', old['filter']!);
      }
      await _put('covers', row.toDbMap());
    });
  }

  @override
  Future<void> removeCovers(Set<CollectionFilter> filters) async => await neugStore.transaction(() async {
    for (final row in await _all('covers')) {
      final json = row['filter'] as String?;
      if (json != null && filters.any((filter) => filter == CollectionFilter.fromJson(json))) await _delete('covers', json);
    }
  });

  @override
  Future<int> clearDynamicAlbums() async => await neugStore.transaction(() async => _clear('dynamicAlbums'));

  @override
  Future<Set<DynamicAlbumRow>> loadAllDynamicAlbums() async => (await _all('dynamicAlbums')).map(DynamicAlbumRow.fromMap).nonNulls.toSet();

  @override
  Future<void> addDynamicAlbums(Set<DynamicAlbumRow> rows) async => await _putAll('dynamicAlbums', rows.map((row) => row.toDbMap()));

  @override
  Future<void> removeDynamicAlbums(Set<String> names) async => await neugStore.transaction(() async {
    for (final name in names) {
      await _delete('dynamicAlbums', name);
    }
  });

  @override
  Future<void> clearVideoPlayback() async => await neugStore.transaction(() async => _clear('videoPlayback'));

  @override
  Future<Set<VideoPlaybackRow>> loadAllVideoPlayback() async => (await _all('videoPlayback')).map(VideoPlaybackRow.fromMap).nonNulls.toSet();

  @override
  Future<VideoPlaybackRow?> loadVideoPlayback(int id) async {
    final row = await _one('videoPlayback', id);
    return row == null ? null : VideoPlaybackRow.fromMap(row);
  }

  @override
  Future<void> addVideoPlayback(Set<VideoPlaybackRow> rows) async => await _putAll('videoPlayback', rows.map((row) => row.toDbMap()));

  @override
  Future<void> removeVideoPlayback(Set<int> ids) async => await neugStore.transaction(() async {
    for (final id in ids) {
      await _delete('videoPlayback', id);
    }
  });

  @override
  Future<void> clearDebugLog() async => await neugStore.transaction(() async => _clear('debug'));

  @override
  Future<List<String>> loadAllDebugLog() async {
    final rows = (await _all('debug'))..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
    return [for (final row in rows) row['message'] as String];
  }

  @override
  Future<void> addDebugLog(String message) => neugStore.transaction(() async {
    await _put('debug', {'id': ++_lastDebugId, 'message': message});
  });
}
