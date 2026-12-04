import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide RestoreReceipt, Recurring;
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:sqlite3/sqlite3.dart';

final _roomSql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();

/// A database exactly as Room (Orbit 0.4.1) creates it, opened by the Flutter app.
OrbitDatabase _roomCreated(String path) {
  final db = sqlite3.open(path);
  for (final line in _roomSql.split('\n')) {
    if (line.startsWith('CREATE') || line.startsWith('INSERT')) db.execute(line);
  }
  db.execute('PRAGMA user_version = 13');
  db.close();
  return OrbitDatabase(NativeDatabase(File(path)));
}

void main() {
  final cases = ((jsonDecode(File('test/golden/backup.json').readAsStringSync()) as Map)['cases'] as List)
      .cast<Map<String, dynamic>>();
  late Directory dir;
  late OrbitDatabase db;
  late OrbitDao dao;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('orbit_dao');
    db = _roomCreated('${dir.path}/orbit.db');
    dao = OrbitDao(db);
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  void expectSameRows(OrbitData a, OrbitData b) {
    List<T> byId<T>(List<T> values, String Function(T) id) => [...values]..sort((a, b) => id(a).compareTo(id(b)));
    expect(byId(a.groups, (row) => row.id), byId(b.groups, (row) => row.id));
    expect(byId(a.accounts, (row) => row.id), byId(b.accounts, (row) => row.id));
    expect(byId(a.categories, (row) => row.id), byId(b.categories, (row) => row.id));
    expect(byId(a.txs, (row) => row.id), byId(b.txs, (row) => row.id));
    expect(byId(a.recurring, (row) => row.id), byId(b.recurring, (row) => row.id));
    expect(
      [...a.currencies]..sort((x, y) => x.code.compareTo(y.code)),
      [...b.currencies]..sort((x, y) => x.code.compareTo(y.code)),
    );
    expect(byId(a.bookmarks, (row) => row.id), byId(b.bookmarks, (row) => row.id));
    expect(byId(a.budgets, (row) => row.id), byId(b.budgets, (row) => row.id));
    expect(byId(a.tags, (row) => row.id), byId(b.tags, (row) => row.id));
    expect(byId(a.memos, (row) => row.id), byId(b.memos, (row) => row.id));
  }

  test('every synthetic backup survives replaceAll then snapshot on a Room-created database', () async {
    for (final c in cases) {
      final data = Backup.fromJson(c['json'] as String);
      await dao.replaceAll(data);
      expectSameRows(await dao.snapshot(), data);
    }
  });

  test('R0 gate: 0.4.2 backups (v6) restore into a database upgraded from Room v13 to 14, modules included', () async {
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, orbitSchemaVersion);
    final modules = PortableModules.create(db);
    var restoredModules = 0;
    for (final c in cases) {
      final text = c['json'] as String;
      expect((jsonDecode(text) as Map)['version'], lessThanOrEqualTo(6));
      final data = Backup.fromJson(text);
      final incoming = {
        for (final e in Backup.modules(text).entries) e.key: PortableModules.fromBackup(e.key, e.value),
      };
      await db.transaction(() async {
        await dao.replaceAll(data);
        for (final m in modules) {
          await m.replace(incoming[m.name]?.rows ?? const {});
        }
      });
      expectSameRows(await dao.snapshot(), data);
      for (final m in modules) {
        expect(
          (await m.capture()).rows,
          incoming[m.name]?.rows ?? const <String, String>{},
          reason: '${c['id']} ${m.name}',
        );
        if (incoming.containsKey(m.name)) restoredModules++;
      }
    }
    expect(restoredModules, greaterThan(0));
  });

  test('booleans are stored as Room does (INTEGER 0/1)', () async {
    final data = Backup.fromJson(cases.first['json'] as String);
    await dao.replaceAll(data);
    final raw = await db.customSelect('SELECT DISTINCT hidden FROM accounts').get();
    expect(raw.map((r) => r.data['hidden']).toSet().difference({0, 1}), isEmpty);
  });

  test('replaceAll empties the recycle bin; a duplicate id rolls the whole replacement back', () async {
    final first = Backup.fromJson(cases[3]['json'] as String);
    await dao.replaceAll(first);
    await dao.putTrashRows([const TrashedTx(id: 'x', json: '{}', deletedAt: 1)]);
    expect(await dao.allTrash(), hasLength(1));
    final dup = OrbitData(
      groups: [...first.groups, first.groups.first],
      accounts: first.accounts,
      categories: first.categories,
      txs: first.txs,
      recurring: first.recurring,
      currencies: first.currencies,
    );
    await expectLater(dao.replaceAll(dup), throwsA(anything));
    expectSameRows(await dao.snapshot(), first);
    expect(await dao.allTrash(), hasLength(1));
    await dao.replaceAll(Backup.fromJson(cases[4]['json'] as String));
    expect(await dao.allTrash(), isEmpty);
  });

  test('restore receipt is a singleton row', () async {
    expect(await dao.restoreReceipt(), isNull);
    await dao.upsertRestoreReceipt(const RestoreReceipt(operationId: 'a', candidateFingerprint: 'f1'));
    await dao.upsertRestoreReceipt(const RestoreReceipt(operationId: 'b', candidateFingerprint: 'f2'));
    expect(await dao.restoreReceipt(), const RestoreReceipt(operationId: 'b', candidateFingerprint: 'f2'));
    await dao.clearRestoreReceipt();
    expect(await dao.restoreReceipt(), isNull);
  });
}
