import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show DriftSqlType, GeneratedColumn;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/database/system_categories.dart';
import 'package:sqlite3/sqlite3.dart';

// R1 owns this file. Features never edit it: "upgraded from v13 == freshly created" covers every
// table a feature adds, and the Room comparison is limited to the 0.4.1 core tables.

/// Room's own schema for orbit.db v13, copied from the previous Orbit release's generated code.
final _roomSql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();

/// Creates a database exactly the way Room (Orbit 0.4.1) does.
Database _roomDatabase([String? path]) {
  final db = path == null ? sqlite3.openInMemory() : sqlite3.open(path);
  for (final line in _roomSql.split('\n')) {
    if (line.startsWith('CREATE') || line.startsWith('INSERT')) db.execute(line);
  }
  db.execute('PRAGMA user_version = 13');
  return db;
}

/// Everything about a schema that matters to SQLite and to Room: tables, columns (type, NOT NULL,
/// default, key position), indices and their columns, and the schema version.
/// [only] limits it to those tables (and their indices).
Map<String, Object?> _describe(Database db, {Set<String>? only}) {
  final out = <String, Object?>{};
  final objects = db
      .select("SELECT type, name, tbl_name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type, name")
      .where((r) => only == null || only.contains(r['tbl_name']))
      .toList();
  out['objects'] = [for (final r in objects) '${r['type']}:${r['name']}:${r['tbl_name']}'];
  for (final t in objects.where((r) => r['type'] == 'table')) {
    final name = t['name'] as String;
    out['columns:$name'] = [
      for (final c in db.select('PRAGMA table_info("$name")'))
        '${c['cid']}|${c['name']}|${c['type']}|${c['notnull']}|${c['dflt_value']}|${c['pk']}',
    ];
    for (final i in db.select('PRAGMA index_list("$name")')) {
      final index = i['name'] as String;
      out['index:$name:$index'] = [
        'unique=${i['unique']} origin=${i['origin']}',
        for (final c in db.select('PRAGMA index_info("$index")')) '${c['seqno']}|${c['name']}',
      ];
    }
  }
  if (only == null) out['user_version'] = db.select('PRAGMA user_version').first.columnAt(0);
  out['room_master'] = db
      .select('SELECT id, identity_hash FROM room_master_table')
      .map((r) => '${r['id']}|${r['identity_hash']}')
      .toList();
  return out;
}

void _expectSame(Map<String, Object?> actual, Map<String, Object?> expected) {
  for (final key in {...expected.keys, ...actual.keys}) {
    expect(actual[key], expected[key], reason: key);
  }
}

const _newerVersion = orbitSchemaVersion + 1;

/// Two synthetic rows in every core table. Fields read by the migration use valid legacy values.
void _seedEveryCoreTable(Database db) {
  for (final table in coreTables) {
    final cols = db.select('PRAGMA table_info("$table")');
    for (var n = 1; n <= 2; n++) {
      final values = [
        for (final c in cols)
          switch ((table, c['name'], c['type'])) {
            ('txs', 'type', _) => 'expense',
            ('txs', 'accountId', _) => 'accounts-id-$n',
            ('txs', 'categoryId', _) => 'categories-id-$n',
            ('categories', 'type', _) => 'expense',
            ('trash', 'json', _) => jsonEncode({
              'id': 'trash-id-$n',
              'type': 'income',
              'accountId': 'accounts-id-$n',
              'amount': n * 1000,
              'date': n,
              'createdAt': n,
              'updatedAt': n,
              'note': 'Synthetic historical entry',
            }),
            ('shared_records', 'recordKey', _) => 'party:party-$n',
            ('shared_records', 'json', _) => jsonEncode({
              'kind': 'party',
              'id': 'party-$n',
              'name': 'Synthetic person $n',
              'partyKind': 'PERSON',
              'archived': false,
            }),
            ('investment_records', 'recordKey', _) => 'platform:platform-$n',
            ('investment_records', 'json', _) => jsonEncode({
              'kind': 'platform',
              'id': 'platform-$n',
              'name': 'Synthetic platform $n',
              'fundingAccountId': 'accounts-id-$n',
              'stocksAccountId': null,
              'mfAccountId': null,
              'ipoAccountId': null,
              'chargesCategoryId': null,
              'gainCategoryId': null,
              'lossCategoryId': null,
            }),
            (_, _, 'INTEGER') => n * 1000 + (c['cid'] as int),
            (_, _, 'REAL') => n + 0.25,
            _ => '$table-${c['name']}-$n',
          },
      ];
      db.execute(
        'INSERT INTO "$table" (${cols.map((c) => '"${c['name']}"').join(',')}) '
        'VALUES (${List.filled(cols.length, '?').join(',')})',
        values,
      );
    }
  }
}

/// Every row of every core table, in a stable order.
Map<String, List<String>> _dumpCore(Database db, {bool includeSystemCategories = true}) => {
  for (final table in coreTables)
    table: [
      for (final r in db.select('SELECT * FROM "$table"'))
        if (includeSystemCategories || table != 'categories' || !SystemCategories.contains(r['id'] as String))
          r.values.join('|'),
    ]..sort(),
};

void _expectSystemCategories(Database db) {
  const ids = {
    'orbit.unaccounted.income': ('Unaccounted', 'income'),
    'orbit.unaccounted.expense': ('Unaccounted', 'expense'),
    'orbit.opening.income': ('Opening balance', 'income'),
    'orbit.opening.expense': ('Opening balance', 'expense'),
  };
  final categories = db.select('SELECT id, name, type, parentId, archived FROM categories');
  expect(
    {
      for (final row in categories.where((row) => ids.containsKey(row['id'])))
        row['id']: (row['name'], row['type'], row['parentId'], row['archived']),
    },
    {
      for (final entry in ids.entries) entry.key: (entry.value.$1, entry.value.$2, null, 0),
    },
  );
}

Future<void> _open(String path, {List<SchemaStep>? steps}) async {
  final drift = OrbitDatabase(NativeDatabase(File(path)), steps: steps);
  try {
    await drift.customSelect('SELECT 1').get();
  } finally {
    await drift.close();
  }
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('orbit_schema_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('a new database has exactly Room\'s v13 core tables, the current version and the 0.4.1 hash', () async {
    final path = '${tmp.path}/flutter.db';
    await _open(path);
    final room = _roomDatabase();
    final created = sqlite3.open(path);
    _expectSame(
      _describe(created, only: {...coreTables, 'room_master_table'}),
      _describe(room, only: {...coreTables, 'room_master_table'}),
    );
    expect(created.select('PRAGMA user_version').first.columnAt(0), orbitSchemaVersion);
    room.close();
    created.close();
  });

  test('a 0.4.1 / 0.4.2 database upgraded to the current version has exactly the layout of a new database', () async {
    final upgraded = '${tmp.path}/room.db';
    _roomDatabase(upgraded).close();
    await _open(upgraded);
    final fresh = '${tmp.path}/fresh.db';
    await _open(fresh);
    final a = sqlite3.open(upgraded), b = sqlite3.open(fresh);
    _expectSame(_describe(a), _describe(b));
    expect(_describe(a)['user_version'], orbitSchemaVersion);
    a.close();
    b.close();
  });

  test('upgrading keeps every row of every core table, and reopening changes nothing', () async {
    final path = '${tmp.path}/room.db';
    final room = _roomDatabase(path);
    _seedEveryCoreTable(room);
    final before = _dumpCore(room);
    room.close();
    expect(before.values.every((rows) => rows.length == 2), isTrue);

    await _open(path);
    final upgraded = sqlite3.open(path);
    expect(_dumpCore(upgraded, includeSystemCategories: false), before);
    _expectSystemCategories(upgraded);
    final afterUpgrade = _dumpCore(upgraded);
    upgraded.close();

    await _open(path);
    final reopened = sqlite3.open(path);
    expect(_dumpCore(reopened), afterUpgrade);
    reopened.close();
  });

  test('a later step adds its table in the same transaction as the version number', () async {
    final path = '${tmp.path}/room.db';
    final room = _roomDatabase(path);
    _seedEveryCoreTable(room);
    final before = _dumpCore(room);
    room.close();

    late OrbitDatabase db;
    db = OrbitDatabase(
      NativeDatabase(File(path)),
      steps: [
        ...orbitSchemaSteps,
        SchemaStep(
          _newerVersion,
          'sample',
          (m) => db.customStatement('CREATE TABLE IF NOT EXISTS sample_feature ("id" TEXT NOT NULL)'),
        ),
      ],
    );
    await db.customSelect('SELECT 1').get();
    await db.close();

    final after = sqlite3.open(path);
    expect(after.select('PRAGMA user_version').first.columnAt(0), _newerVersion);
    expect(after.select("SELECT 1 FROM sqlite_master WHERE name = 'sample_feature'"), hasLength(1));
    expect(_dumpCore(after, includeSystemCategories: false), before);
    _expectSystemCategories(after);
    after.close();
  });

  group('refuses without changing a byte', () {
    Future<void> expectRefusedUntouched(String path, {List<SchemaStep>? steps, int? version}) async {
      final bytes = File(path).readAsBytesSync();
      await expectLater(_open(path, steps: steps), throwsA(isA<UnsupportedDatabase>()));
      expect(File(path).readAsBytesSync(), bytes);
      if (version != null) {
        final db = sqlite3.open(path);
        expect(db.select('PRAGMA user_version').first.columnAt(0), version);
        db.close();
      }
    }

    test('an older Room database at version 12', () async {
      final path = '${tmp.path}/v12.db';
      (_roomDatabase(path)..execute('PRAGMA user_version = 12')).close();
      await expectRefusedUntouched(path, version: 12);
    });

    test('a version 13 database whose layout is not Orbit 0.4.1\'s', () async {
      final path = '${tmp.path}/foreign.db';
      (_roomDatabase(path)..execute("UPDATE room_master_table SET identity_hash = 'something-else'")).close();
      await expectRefusedUntouched(path, version: 13);
    });

    test('a database written by a newer Orbit', () async {
      final path = '${tmp.path}/newer.db';
      (_roomDatabase(path)..execute('PRAGMA user_version = $_newerVersion')).close();
      await expectRefusedUntouched(path, version: _newerVersion);
    });

    test('through the app\'s background connection, as UnsupportedDatabase (so main shows its message)', () async {
      final path = '${tmp.path}/newer-bg.db';
      (_roomDatabase(path)..execute('PRAGMA user_version = $_newerVersion')).close();
      final bytes = File(path).readAsBytesSync();
      final db = OrbitDatabase(NativeDatabase.createInBackground(File(path)));
      await expectLater(openChecked(db), throwsA(isA<UnsupportedDatabase>()));
      await db.close();
      expect(File(path).readAsBytesSync(), bytes);
    });

    test('a step that fails part-way: rolled back, still version 13, no new table', () async {
      final path = '${tmp.path}/room.db';
      final room = _roomDatabase(path);
      _seedEveryCoreTable(room);
      room.close();
      late OrbitDatabase db;
      final steps = [
        SchemaStep(14, 'creates then fails', (m) async {
          await db.customStatement('CREATE TABLE half_done ("id" TEXT NOT NULL)');
          throw StateError('injected failure');
        }),
      ];
      final bytes = File(path).readAsBytesSync();
      db = OrbitDatabase(NativeDatabase(File(path)), steps: steps);
      await expectLater(db.customSelect('SELECT 1').get(), throwsA(isA<UnsupportedDatabase>()));
      await db.close();
      expect(File(path).readAsBytesSync(), bytes);
      final after = sqlite3.open(path);
      expect(after.select('PRAGMA user_version').first.columnAt(0), 13);
      expect(after.select("SELECT 1 FROM sqlite_master WHERE name = 'half_done'"), isEmpty);
      after.close();
    });
  });

  group('layout check', () {
    test('every table of a Room-created database matches the build (so 0.4.2 data is never refused)', () async {
      final path = '${tmp.path}/room.db';
      _roomDatabase(path).close();
      final db = OrbitDatabase(NativeDatabase(File(path)));
      for (final t in db.allTables) {
        expect(await db.layoutProblem(t), isNull, reason: t.actualTableName);
      }
      await db.close();
    });

    test('an autoincrement key counts as nullable, as SQLite reports it (rehearsal finding)', () {
      GeneratedColumn<Object> col(String constraints, {bool nullable = false}) =>
          GeneratedColumn<int>('c', 't', nullable, type: DriftSqlType.int, $customConstraints: constraints);
      expect(OrbitDatabase.declaredNotNull(col('PRIMARY KEY AUTOINCREMENT')), isFalse);
      expect(OrbitDatabase.declaredNotNull(col('NOT NULL')), isTrue);
      expect(OrbitDatabase.declaredNotNull(col('NOT NULL DEFAULT 0')), isTrue);
      expect(OrbitDatabase.declaredNotNull(col('', nullable: true)), isFalse);
      expect(OrbitDatabase.declaredNotNull(GeneratedColumn<int>('c', 't', false, type: DriftSqlType.int)), isTrue);
    });

    test('names a table whose columns differ from the build', () async {
      final path = '${tmp.path}/room.db';
      final room = _roomDatabase(path);
      room.execute('ALTER TABLE tags ADD COLUMN extra TEXT');
      room.execute('DROP TABLE memos');
      room.execute(
        'CREATE TABLE memos ("id" TEXT NOT NULL, "date" TEXT NOT NULL, "title" TEXT NOT NULL, '
        '"text" TEXT NOT NULL, "color" INTEGER NOT NULL, "pinned" INTEGER NOT NULL, PRIMARY KEY("id"))',
      );
      room.close();
      final db = OrbitDatabase(NativeDatabase(File(path)));
      expect(await db.layoutProblem(db.tags), contains('extra'));
      expect(await db.layoutProblem(db.memos), contains('date'));
      expect(await db.layoutProblem(db.goals), isNull);
      await db.close();
    });
  });
}
