import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/ledger_integrity_upgrade.dart';
import 'package:orbit/core/database/ledger_v15_migration.dart' show ledgerUpgradeNoticeText;
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/database/system_categories.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:sqlite3/sqlite3.dart';

TxRow _difference(String id, String account, int time) => TxRow(
  id: id,
  type: 'expense',
  accountId: account,
  amount: 250,
  date: time,
  createdAt: time,
  updatedAt: time,
  note: 'Difference',
  description: '',
  tags: '',
);

void main() {
  late Directory temp;
  late File file;
  final v14 = orbitSchemaSteps.where((step) => step.version <= 14).toList();
  setUp(() {
    temp = Directory.systemTemp.createTempSync('orbit-f2-v15-');
    file = File('${temp.path}/orbit.db');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('v14 upgrades atomically and portable v7 preserves all available provenance', () async {
    final db = OrbitDatabase(NativeDatabase(file), steps: v14);
    final live = [
      _difference('opening', 'bank', 10),
      _difference('correction', 'bank', 20),
      _difference('after-binned', 'cash', 20),
      _difference('linked', 'card', 20),
      _difference('tied-first', 'other', 20),
      _difference('tied-second', 'other', 20).copyWith(description: 'Manual'),
    ];
    final binned = _difference('binned', 'cash', 10);
    await db.batch((batch) {
      batch.insertAll(db.txs, live);
      batch.insert(
        db.trash,
        TrashRow(id: binned.id, json: jsonEncode(Backup.txJson(OrbitDao.txFrom(binned))), deletedAt: 30),
      );
      batch.insert(
        db.entrySources,
        const EntrySourceRow(
          kind: 'capture',
          externalId: 'synthetic',
          revision: 1,
          txIds: '["linked"]',
          updatedAt: 20,
        ),
      );
    });
    final data = await OrbitDao(db).snapshot();
    final portable = jsonDecode(
      Backup.toJson(
        data,
        const Settings(),
        modules: {
          'entry_sources': [
            {
              'kind': 'capture',
              'externalId': 'synthetic',
              'revision': 1,
              'txIds': ['linked'],
              'updatedAt': 20,
            },
          ],
        },
      ),
    ) as Map<String, dynamic>;
    portable['version'] = 7;
    final legacy = jsonEncode(portable);
    expect(Backup.fromJson(legacy).txs.every((t) => t.categoryId == null), isTrue);
    final restore = Backup.forRestore(legacy);
    await db.close();
    expect(restore.findings.map((finding) => finding.code), ['uncategorised_entry']);
    final portableCategories = {for (final t in restore.data.txs) t.id: t.categoryId};
    expect(portableCategories, {
      'opening': SystemCategories.openingExpense,
      'correction': SystemCategories.unaccountedExpense,
      'after-binned': SystemCategories.openingExpense,
      'linked': null,
      'tied-first': null,
      'tied-second': null,
    });
    final v8 = Backup.toJson(restore.data, const Settings(), modules: restore.modules);
    final roundTrip = Backup.forRestore(v8);
    expect(roundTrip.data.txs, restore.data.txs);
    expect(roundTrip.warnings, isEmpty);
    expect((jsonDecode(v8) as Map)['version'], Backup.version);
    expect((jsonDecode(v8) as Map).containsKey('trash'), isFalse);
    expect(Backup.forRestore(Backup.toJson(data, const Settings())).findings.first.code, 'system_category_invalid');

    for (var attempt = 0; attempt < 2; attempt++) {
      final upgraded = OrbitDatabase(NativeDatabase(file));
      try {
        await openChecked(upgraded);
        final rows = await upgraded.select(upgraded.txs).get();
        LedgerIntegrityUpgrade.verifyBalances(live, rows);
        expect(
          {for (final t in rows) t.id: t.categoryId},
          {...portableCategories, 'after-binned': SystemCategories.unaccountedExpense},
        );
        final trash = await upgraded.select(upgraded.trash).getSingle();
        expect(trash.deletedAt, 30);
        expect(
          jsonDecode(trash.json),
          {...Backup.txJson(OrbitDao.txFrom(binned)), 'categoryId': SystemCategories.openingExpense},
        );
        expect(
          await upgraded.customSelect('PRAGMA user_version').getSingle().then((r) => r.read<int>('user_version')),
          orbitSchemaVersion,
        );
        final categories = await upgraded.select(upgraded.categories).get();
        expect(categories.map((r) => r.id).toSet(), SystemCategories.definitions.keys.toSet());
      } finally {
        await upgraded.close();
      }
    }
  });

  test('the upgrade notice uses singular and plural counts', () {
    expect(
      ledgerUpgradeNoticeText((opening: 1, correction: 1, uncategorised: 1)),
      '1 opening balance marked, 1 correction labelled, 1 entry needs a category.',
    );
    expect(
      ledgerUpgradeNoticeText((opening: 4, correction: 0, uncategorised: 2)),
      '4 opening balances marked, 0 corrections labelled, 2 entries need a category.',
    );
  });

  test('a reserved ID collision rolls back the version transition', () async {
    final old = OrbitDatabase(NativeDatabase(file), steps: v14);
    await old
        .into(old.categories)
        .insert(
          const CategoryRow(
            id: SystemCategories.openingExpense,
            name: 'Conflicting',
            type: 'expense',
            sortOrder: 1,
            archived: 0,
          ),
        );
    await old.close();
    final before = file.readAsBytesSync();
    final upgrade = OrbitDatabase(NativeDatabase(file));
    await expectLater(openChecked(upgrade), throwsA(isA<UnsupportedDatabase>()));
    await upgrade.close();
    expect(file.readAsBytesSync(), before);
    final raw = sqlite3.open(file.path);
    try {
      expect(raw.select('PRAGMA user_version').first['user_version'], 14);
    } finally {
      raw.close();
    }
  });
}
