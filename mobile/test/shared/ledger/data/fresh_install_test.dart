// F10 fresh-install fix (owner approved option A, 14 Nov 2026): a new database starts with INR as the main
// currency, so a fresh install can add an account. Upgraded databases are never seeded. Synthetic data only.
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide RestoreReceipt, Recurring;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('orbit_fresh_install'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('a new database has INR as its one main currency (rate 1, ₹)', () async {
    final db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
    final currencies = (await OrbitDao(db).snapshot()).currencies;
    expect(currencies, const [Currency(code: 'INR', name: 'Indian Rupee', symbol: '₹', rate: 1, main: true)]);
    await db.close();
  });

  test('a fresh install can add a group and then an account end to end', () async {
    final db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
    final runtime = await OrbitRuntime.create(
      db,
      tmp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
    final store = LedgerStore(runtime);
    await store.start();
    expect(store.state.mainCurrency, 'INR');
    await store.saveGroup(const AccountGroup(id: 'g', name: 'Synthetic bank', kind: GroupKind.bank, sortOrder: 0));
    final result = await store.submitAccount(
      Account(
        id: 'a',
        name: 'Synthetic account',
        groupId: 'g',
        currency: store.state.mainCurrency,
        hidden: false,
        sortOrder: 0,
      ),
      isNew: true,
      targetBalance: 500,
      expectedDatasetGeneration: runtime.datasetGeneration.value,
    );
    expect(result, isA<AccountSaved>(), reason: result is AccountFailed ? result.message : null);
    final rows = await OrbitDao(db).snapshot();
    expect(rows.accounts.map((a) => a.id), ['a']);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    store.dispose();
    await db.close();
  });

  test('an upgraded 0.4.1 database is not seeded', () async {
    final r = raw.sqlite3.open('${tmp.path}/orbit.db');
    for (final line in File('test/fixtures/legacy-schema-v13.sql').readAsLinesSync()) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) r.execute(line);
    }
    r.execute('PRAGMA user_version = 13');
    r.close();
    final db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
    expect((await OrbitDao(db).snapshot()).currencies, isEmpty);
    await db.close();
  });
}
