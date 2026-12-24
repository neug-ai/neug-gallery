import 'dart:async';
import 'dart:convert';

import 'package:neug/neug.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

const localPhotoTagVersion = 'lfm2.5-vl-450m-q4km:caption-v2';

/// Database shared by the China media cache, face index, and exploration
/// features.
final neugStore = NeugStore();

List<String> splitNeugString(String value) {
  final chunks = <String>[];
  var part = StringBuffer();
  var size = 0;
  // Preserve the prototype chunk format during the API migration.
  for (final rune in value.runes) {
    final character = String.fromCharCode(rune);
    final length = utf8.encode(character).length;
    if (size + length > 200) {
      chunks.add(part.toString());
      part = StringBuffer();
      size = 0;
    }
    part.write(character);
    size += length;
  }
  chunks.add(part.toString());
  return chunks;
}

class NeugStore {
  new({this._directory});

  final String? _directory;
  final _transactionKey = Object();
  NeugDatabase? _database;
  Future<void>? _opening;
  Future<void>? _closing;
  late String path;

  NeugTransaction? get _transaction => Zone.current[_transactionKey] as NeugTransaction?;

  Future<void> init() {
    if (_transaction != null) return Future.value();
    final closing = _closing;
    if (closing != null) return closing.then((_) => init());
    if (_database != null && _opening == null) return Future.error(StateError('上次打开数据库时清理失败，请先重试关闭'));
    return _opening ??= _init();
  }

  Future<void> _init() async {
    NeugDatabase? database;
    try {
      path = _directory ?? p.join(await getDatabasesPath(), 'neug');
      database = await NeugDatabase.open(path);
      for (final schema in [
        'CREATE NODE TABLE IF NOT EXISTS Record(id STRING, kind STRING, payload VARCHAR(4096), partCount INT64, uri VARCHAR(4096), title VARCHAR(4096), dateMillis INT64, latitude DOUBLE, longitude DOUBLE, PRIMARY KEY(id))',
        'CREATE NODE TABLE IF NOT EXISTS RecordPart(id STRING, seq INT64, payload VARCHAR(4096), PRIMARY KEY(id))',
        'CREATE NODE TABLE IF NOT EXISTS Photo(uri VARCHAR(4096), signature STRING, PRIMARY KEY(uri))',
        'CREATE NODE TABLE IF NOT EXISTS Person(id INT64, name VARCHAR(4096), PRIMARY KEY(id))',
        'CREATE NODE TABLE IF NOT EXISTS Face(id INT64, uri VARCHAR(4096), personId INT64, score DOUBLE, vector VARCHAR(4096), vectorPartCount INT64, PRIMARY KEY(id))',
        'CREATE NODE TABLE IF NOT EXISTS VisualObservation(uri VARCHAR(4096), signature STRING, scene STRING, placeHint STRING, activity STRING, PRIMARY KEY(uri))',
        'CREATE NODE TABLE IF NOT EXISTS LocalTagScan(uri VARCHAR(4096), signature STRING, PRIMARY KEY(uri))',
        'CREATE NODE TABLE IF NOT EXISTS LocalPhotoCaption(uri VARCHAR(4096), signature STRING, text VARCHAR(4096), PRIMARY KEY(uri))',
        'CREATE NODE TABLE IF NOT EXISTS Tag(name STRING, PRIMARY KEY(name))',
        'CREATE NODE TABLE IF NOT EXISTS Event(id STRING, title STRING, startMillis INT64, endMillis INT64, PRIMARY KEY(id))',
        'CREATE REL TABLE IF NOT EXISTS HAS_PART(FROM Record TO RecordPart)',
        'CREATE REL TABLE IF NOT EXISTS HAS_VECTOR_PART(FROM Face TO RecordPart)',
        'CREATE REL TABLE IF NOT EXISTS MEDIA_PHOTO(FROM Record TO Photo)',
        'CREATE REL TABLE IF NOT EXISTS HAS_METADATA(FROM Record TO Record)',
        'CREATE REL TABLE IF NOT EXISTS HAS_FACE(FROM Photo TO Face)',
        'CREATE REL TABLE IF NOT EXISTS IDENTIFIES(FROM Face TO Person)',
        'CREATE REL TABLE IF NOT EXISTS DESCRIBES(FROM VisualObservation TO Photo)',
        'CREATE REL TABLE IF NOT EXISTS HAS_TAG(FROM Photo TO Tag)',
        'CREATE REL TABLE IF NOT EXISTS HAS_CAPTION(FROM Photo TO LocalPhotoCaption)',
        'CREATE REL TABLE IF NOT EXISTS IN_EVENT(FROM Photo TO Event)',
      ]) {
        await database.query(schema);
      }
      _database = database;
    } catch (error, stack) {
      try {
        if (database != null) {
          try {
            await database.close();
          } catch (cleanupError) {
            _database = database;
            Error.throwWithStackTrace(
              StateError('打开数据库失败：$error；关闭失败：$cleanupError'),
              stack,
            );
          }
        }
      } finally {
        _opening = null;
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<void> close() {
    if (_transaction != null) return Future.error(StateError('不能在事务回调内关闭数据库'));
    return _closing ??= _close();
  }

  Future<void> _close() async {
    try {
      await _opening;
      final database = _database;
      if (database == null) return;
      try {
        await database.close();
      } finally {
        if (database.isClosed) {
          _database = null;
          _opening = null;
        }
      }
    } finally {
      _closing = null;
    }
  }

  NeugDatabase get _readyDatabase {
    if (_closing != null) throw StateError('数据库正在关闭');
    return _database ?? (throw StateError('请先等待数据库初始化完成'));
  }

  /// Convert typed SDK values to the string-row format expected by existing
  /// application code.
  Future<List<List<String?>>> query(
    String cypher, {
    Map<String, Object?>? params,
  }) async {
    final transaction = _transaction;
    final result = transaction == null ? await _readyDatabase.query(cypher, parameters: params ?? const {}) : await transaction.query(cypher, parameters: params ?? const {});
    return [
      for (final row in result.rows) [for (final value in row) value?.toString()],
    ];
  }

  /// Helpers in the async context share the transaction; external tasks use the
  /// SDK queue.
  Future<T> transaction<T>(Future<T> Function() action) {
    if (_transaction != null) return Future.error(StateError('不支持嵌套事务'));
    return _readyDatabase.transaction(
      (transaction) => runZoned(action, zoneValues: {_transactionKey: transaction}),
    );
  }

  /// Read all chunks of a record in one transaction, reusing an existing
  /// transaction when present.
  Future<T> readTransaction<T>(Future<T> Function() action) {
    if (_transaction != null) return action();
    return _readyDatabase.transaction(
      (transaction) => runZoned(action, zoneValues: {_transactionKey: transaction}),
      readOnly: true,
    );
  }

  Future<void> replacePhotoTags(String uri, List<String> labels) async {
    final params = {'uri': uri};
    final previous = [
      for (final row in (await query(
        'MATCH (p:Photo {uri: \$uri})-[:HAS_TAG]->(t:Tag) RETURN t.name',
        params: params,
      )))
        row.single!,
    ];
    await query(
      'MATCH (p:Photo {uri: \$uri})-[r:HAS_TAG]->(t:Tag) DELETE r',
      params: params,
    );
    for (final name in labels) {
      await query('MERGE (t:Tag {name: \$name})', params: {'name': name});
      await query(
        'MATCH (p:Photo {uri: \$uri}), (t:Tag {name: \$name}) CREATE (p)-[:HAS_TAG]->(t)',
        params: {...params, 'name': name},
      );
    }
    for (final name in previous) {
      if ((await query(
        'MATCH (p:Photo)-[:HAS_TAG]->(t:Tag {name: \$name}) RETURN p.uri',
        params: {'name': name},
      )).isEmpty) {
        await query(
          'MATCH (t:Tag {name: \$name}) DELETE t',
          params: {'name': name},
        );
      }
    }
  }

  Future<List<int>> deletePhotoIfUnreferenced(String uri) async {
    final params = {'uri': uri};
    if ((await query(
      'MATCH (p:Photo {uri: \$uri}) RETURN p.uri',
      params: params,
    )).isEmpty) {
      return const [];
    }
    if ((await query(
      'MATCH (r:Record)-[:MEDIA_PHOTO]->(p:Photo {uri: \$uri}) RETURN r.id',
      params: params,
    )).isNotEmpty) {
      return const [];
    }
    final faceIds = [
      for (final row in (await query(
        'MATCH (p:Photo {uri: \$uri})-[:HAS_FACE]->(f:Face) RETURN f.id',
        params: params,
      )))
        int.parse(row.single!),
    ];
    final personIds = {
      for (final row in (await query(
        'MATCH (photo:Photo {uri: \$uri})-[:HAS_FACE]->(f:Face)-[:IDENTIFIES]->(p:Person) RETURN p.id',
        params: params,
      )))
        int.parse(row.single!),
    };
    final eventIds = [
      for (final row in (await query(
        'MATCH (p:Photo {uri: \$uri})-[:IN_EVENT]->(e:Event) RETURN e.id',
        params: params,
      )))
        row.single!,
    ];
    final tagNames = [
      for (final row in (await query(
        'MATCH (p:Photo {uri: \$uri})-[:HAS_TAG]->(t:Tag) RETURN t.name',
        params: params,
      )))
        row.single!,
    ];
    await query(
      'MATCH (o:VisualObservation {uri: \$uri}) DETACH DELETE o',
      params: params,
    );
    await query(
      'MATCH (o:LocalTagScan {uri: \$uri}) DETACH DELETE o',
      params: params,
    );
    await query(
      'MATCH (o:LocalPhotoCaption {uri: \$uri}) DETACH DELETE o',
      params: params,
    );
    await query(
      'MATCH (p:Photo {uri: \$uri})-[:HAS_FACE]->(f:Face)-[:HAS_VECTOR_PART]->(part:RecordPart) DETACH DELETE part',
      params: params,
    );
    await query(
      'MATCH (p:Photo {uri: \$uri})-[:HAS_FACE]->(f:Face) DETACH DELETE f',
      params: params,
    );
    await query('MATCH (p:Photo {uri: \$uri}) DETACH DELETE p', params: params);
    for (final name in tagNames) {
      if ((await query(
        'MATCH (p:Photo)-[:HAS_TAG]->(t:Tag {name: \$name}) RETURN p.uri',
        params: {'name': name},
      )).isEmpty) {
        await query(
          'MATCH (t:Tag {name: \$name}) DELETE t',
          params: {'name': name},
        );
      }
    }
    for (final id in eventIds) {
      if ((await query(
        'MATCH (p:Photo)-[:IN_EVENT]->(e:Event {id: \$id}) RETURN p.uri',
        params: {'id': id},
      )).isEmpty) {
        await query(
          'MATCH (e:Event {id: \$id}) DETACH DELETE e',
          params: {'id': id},
        );
      }
    }
    for (final id in personIds) {
      if ((await query(
        'MATCH (f:Face)-[:IDENTIFIES]->(p:Person {id: \$id}) RETURN f.id',
        params: {'id': id},
      )).isEmpty) {
        await query(
          'MATCH (p:Person {id: \$id}) DETACH DELETE p',
          params: {'id': id},
        );
      }
    }
    return faceIds;
  }

  Future<int> nextId(String label) async {
    if (label != 'Person' && label != 'Face') throw ArgumentError.value(label);
    final value = (await query('MATCH (n:$label) RETURN max(n.id)'))[0][0];
    return (int.tryParse(value ?? '') ?? 0) + 1;
  }
}
