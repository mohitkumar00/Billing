import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'offline_store.dart';

class _RawDriftDb extends GeneratedDatabase {
  _RawDriftDb(super.e);

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];
}

class PlatformOfflineStore implements OfflineStore {
  final _RawDriftDb? _providedDb;
  _RawDriftDb? _db;

  PlatformOfflineStore() : _providedDb = null;

  /// Constructor for unit tests using an in-memory SQLite database.
  PlatformOfflineStore.inMemory()
      : _providedDb = _RawDriftDb(NativeDatabase.memory());

  @override
  bool get isSupported => true;

  Future<_RawDriftDb> _database() async {
    if (_db != null) return _db!;
    if (_providedDb != null) {
      _db = _providedDb;
    } else {
      final dir = await getApplicationSupportDirectory();
      final dbFile = File(p.join(dir.path, 'billmate_offline.db'));
      _db = _RawDriftDb(NativeDatabase(dbFile));
    }
    await _ensureSchema(_db!);
    return _db!;
  }

  @override
  Future<void> init() async {
    await _database();
  }

  Future<void> _ensureSchema(_RawDriftDb db) async {
    if (_providedDb == null) {
      await db.customStatement('PRAGMA journal_mode=WAL;');
    }
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS store_metadata (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
    ''');
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS cached_products (
        id TEXT PRIMARY KEY,
        sku TEXT,
        barcode TEXT,
        name TEXT NOT NULL,
        json_payload TEXT NOT NULL,
        updated_utc TEXT NOT NULL
      );
    ''');
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_cached_products_name ON cached_products(name);',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_cached_products_barcode ON cached_products(barcode);',
    );
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS pending_sync_queue (
        id TEXT PRIMARY KEY,
        operation_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        client_created_utc TEXT NOT NULL,
        retry_count INTEGER NOT NULL DEFAULT 0,
        last_error TEXT
      );
    ''');
  }

  @override
  Future<void> ensureTenantScope(String businessId) async {
    final db = await _database();
    final rows = await db.customSelect(
      'SELECT value FROM store_metadata WHERE key = ?',
      variables: [Variable.withString('active_business_id')],
    ).get();
    final current = rows.isEmpty ? null : rows.first.read<String>('value');
    if (current != businessId) {
      await db.transaction(() async {
        await db.customStatement('DELETE FROM cached_products;');
        await db.customStatement('DELETE FROM pending_sync_queue;');
        await db.customStatement(
          'INSERT OR REPLACE INTO store_metadata (key, value) VALUES (?, ?);',
          ['active_business_id', businessId],
        );
      });
    }
  }

  @override
  Future<void> cacheProducts(List<Map<String, dynamic>> products) async {
    if (products.isEmpty) return;
    final db = await _database();
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction(() async {
      for (final prod in products) {
        final id = (prod['id'] ?? '').toString();
        if (id.isEmpty) continue;
        final name = (prod['name'] ?? '').toString();
        final sku = prod['sku']?.toString();
        final barcode = prod['barcode']?.toString();
        await db.customStatement(
          '''
          INSERT OR REPLACE INTO cached_products (id, sku, barcode, name, json_payload, updated_utc)
          VALUES (?, ?, ?, ?, ?, ?);
          ''',
          [id, sku, barcode, name, jsonEncode(prod), now],
        );
      }
    });
  }

  @override
  Future<List<Map<String, dynamic>>> searchCachedProducts(
    String? query, {
    int limit = 50,
  }) async {
    final db = await _database();
    final q = query?.trim() ?? '';
    final List<QueryRow> rows;
    if (q.isEmpty) {
      rows = await db.customSelect(
        'SELECT json_payload FROM cached_products ORDER BY name ASC LIMIT ?;',
        variables: [Variable.withInt(limit)],
      ).get();
    } else {
      final like = '%$q%';
      rows = await db.customSelect(
        '''
        SELECT json_payload FROM cached_products
        WHERE name LIKE ? OR sku LIKE ? OR barcode LIKE ?
        ORDER BY name ASC LIMIT ?;
        ''',
        variables: [
          Variable.withString(like),
          Variable.withString(like),
          Variable.withString(like),
          Variable.withInt(limit),
        ],
      ).get();
    }
    return rows
        .map((r) => jsonDecode(r.read<String>('json_payload')) as Map<String, dynamic>)
        .toList();
  }

  @override
  Future<void> enqueueOperation({
    required String id,
    required String operationType,
    required String entityId,
    required String payloadJson,
  }) async {
    final db = await _database();
    final now = DateTime.now().toUtc().toIso8601String();
    await db.customStatement(
      '''
      INSERT OR REPLACE INTO pending_sync_queue
      (id, operation_type, entity_id, payload_json, client_created_utc, retry_count, last_error)
      VALUES (?, ?, ?, ?, ?, 0, NULL);
      ''',
      [id, operationType, entityId, payloadJson, now],
    );
  }

  @override
  Future<List<PendingSyncOperation>> getPendingOperations() async {
    final db = await _database();
    final rows = await db.customSelect(
      'SELECT * FROM pending_sync_queue ORDER BY client_created_utc ASC;',
    ).get();
    return rows
        .map(
          (r) => PendingSyncOperation(
            id: r.read<String>('id'),
            operationType: r.read<String>('operation_type'),
            entityId: r.read<String>('entity_id'),
            payloadJson: r.read<String>('payload_json'),
            clientCreatedUtc: r.read<String>('client_created_utc'),
            retryCount: r.read<int>('retry_count'),
            lastError: r.readNullable<String>('last_error'),
          ),
        )
        .toList();
  }

  @override
  Future<int> pendingCount() async {
    final db = await _database();
    final rows = await db
        .customSelect('SELECT COUNT(*) AS cnt FROM pending_sync_queue;')
        .get();
    return rows.isEmpty ? 0 : rows.first.read<int>('cnt');
  }

  @override
  Future<void> removeOperation(String id) async {
    final db = await _database();
    await db.customStatement(
      'DELETE FROM pending_sync_queue WHERE id = ?;',
      [id],
    );
  }

  @override
  Future<void> recordFailure(String id, String error) async {
    final db = await _database();
    await db.customStatement(
      '''
      UPDATE pending_sync_queue
      SET retry_count = retry_count + 1, last_error = ?
      WHERE id = ?;
      ''',
      [error, id],
    );
  }

  @override
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

OfflineStore createOfflineStore() => PlatformOfflineStore();
