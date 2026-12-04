// Shared test support (F10 slice B): one synthetic ledger and one way to open a store on it.
// Database opening lives only here, so a change to how the app opens its database is fixed once.
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide RestoreReceipt, Recurring;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

final _roomSql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}

/// Synthetic rows only. Amounts are minor units (paise).
class Fx {
  static const group = AccountGroup(
    id: 'g',
    name: 'Synthetic bank',
    kind: GroupKind.bank,
    sortOrder: 0,
  );
  static const cash = Account(
    id: 'cash',
    name: 'Cash',
    groupId: 'g',
    currency: 'INR',
    hidden: false,
    sortOrder: 0,
  );
  static const bank = Account(
    id: 'bank',
    name: 'Bank',
    groupId: 'g',
    currency: 'INR',
    hidden: false,
    sortOrder: 1,
  );
  static const inr = Currency(
    code: 'INR',
    name: 'Rupee',
    symbol: '₹',
    rate: 1,
    main: true,
  );
  static const food = Category(
    id: 'food',
    name: 'Food',
    type: TxType.expense,
    parentId: null,
    sortOrder: 0,
    archived: false,
  );
  static const salary = Category(
    id: 'salary',
    name: 'Salary',
    type: TxType.income,
    parentId: null,
    sortOrder: 0,
    archived: false,
  );

  /// A valid synthetic category for [type]; transfers carry none.
  static String? categoryFor(String type) => switch (type) {
    TxType.expense => food.id,
    TxType.income => salary.id,
    _ => null,
  };
  static const trip = Tag(id: 'trip', name: 'Trip', sortOrder: 0);
  static final now = DateTime(2026, 11, 5, 12).millisecondsSinceEpoch;

  static Tx tx(
    String id, {
    String type = TxType.expense,
    int amount = 100,
    String account = 'cash',
    String? category = 'food',
    String? to,
    String tags = '',
    int updatedAt = 1,
  }) => Tx(
    id: id,
    type: type,
    date: now - 86400000,
    accountId: account,
    toAccountId: to,
    amount: amount,
    categoryId: category,
    tags: tags,
    createdAt: 1,
    updatedAt: updatedAt,
  );

  static OrbitData ledger({List<Tx>? txs, List<Category>? categories}) => OrbitData(
    groups: const [group],
    accounts: const [cash, bank],
    categories: categories ?? const [food],
    txs: txs ?? [tx('t1')],
    recurring: const [],
    currencies: const [inr],
    tags: const [trip],
  );
}

/// A started runtime + store over a version-13 database in a temp folder.
class TestLedger {
  TestLedger._(this.dir, this.db, this.runtime, this.store);
  final Directory dir;
  final OrbitDatabase db;
  final OrbitRuntime runtime;
  final LedgerStore store;

  OrbitDao get dao => store.dao;
  String get path => '${dir.path}/orbit.db';

  static Future<TestLedger> open({
    OrbitData? data,
    LedgerGuards? guards,
    int Function()? clock,
  }) async {
    final dir = Directory.systemTemp.createTempSync('orbit_f10');
    final file = raw.sqlite3.open('${dir.path}/orbit.db');
    for (final line in _roomSql.split('\n')) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) {
        file.execute(line);
      }
    }
    file.execute('PRAGMA user_version = 13');
    file.close();
    final db = OrbitDatabase(NativeDatabase(File('${dir.path}/orbit.db')));
    await OrbitDao(db).replaceAll(data ?? Fx.ledger());
    final runtime = await OrbitRuntime.create(
      db,
      dir,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
    final store = guards == null
        ? LedgerStore(runtime, clock: clock ?? () => Fx.now)
        : LedgerStore(runtime, guards: guards, clock: clock ?? () => Fx.now);
    await store.start();
    return TestLedger._(dir, db, runtime, store);
  }

  /// Lets the store's reload after a write finish.
  Future<void> settle() => settleStore(store);

  /// What a backup restore does to the ledger: replace everything under the boundary, then bump the generation.
  Future<void> simulateRestore(OrbitData data) async {
    await runtime.boundary.mutate(() => dao.replaceAll(data));
    runtime.datasetGeneration.value++;
    await settle();
  }

  /// Writes through a second connection the store does not watch, so `store.state` stays stale on purpose.
  void writeBehindStore(String sql) {
    final other = raw.sqlite3.open(path);
    try {
      other.execute(sql);
    } finally {
      other.close();
    }
  }

  Future<List<Tx>> storedTxs() async => (await dao.snapshot()).txs;

  Future<void> close() async {
    store.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  }
}

/// Waits until [store] has been quiet (no change notifications) for [quiet], after at least [min] and at most [max].
/// A fixed short delay raced the store's async undo/reload under a loaded 4-worker suite (R1, 18 Nov).
Future<void> settleStore(
  LedgerStore store, {
  Duration min = const Duration(milliseconds: 120),
  Duration quiet = const Duration(milliseconds: 60),
  Duration max = const Duration(seconds: 2),
}) async {
  final sw = Stopwatch()..start();
  var last = Duration.zero;
  void mark() => last = sw.elapsed;
  store.addListener(mark);
  try {
    while (sw.elapsed < max && (sw.elapsed < min || sw.elapsed - last < quiet)) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
  } finally {
    store.removeListener(mark);
  }
}
