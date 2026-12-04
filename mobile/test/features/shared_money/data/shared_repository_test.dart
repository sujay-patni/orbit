import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, SharedRecordRow;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/shared_money/data/shared_drift_adapter.dart';
import 'package:orbit/features/shared_money/data/shared_repository.dart';
import 'package:orbit/features/shared_money/domain/shared_commands.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:sqlite3/sqlite3.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List bytes) async => bytes;
  @override
  Future<Uint8List> seal(Uint8List bytes) async => bytes;
}

const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const refunds = Category(
  id: 'refunds',
  name: 'Refunds',
  type: TxType.income,
  parentId: null,
  sortOrder: 0,
  archived: false,
);
const food = Category(
  id: 'food',
  name: 'Food',
  type: TxType.expense,
  parentId: null,
  sortOrder: 0,
  archived: false,
);
const expense = Tx(
  id: 'expense',
  type: TxType.expense,
  date: 1,
  accountId: 'cash',
  amount: 10000,
  categoryId: 'food',
  createdAt: 1,
  updatedAt: 1,
);
const alex = SharedParty(id: 'alex', name: 'Alex', kind: PartyKind.person);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late SharedDriftAdapter adapter;
  Future<void> until(bool Function() predicate) async {
    final limit = DateTime.now().add(const Duration(seconds: 5));
    while (!predicate()) {
      if (DateTime.now().isAfter(limit)) {
        fail('Shared state did not reach the expected coherent revision');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<SharedReady> ready() async {
    await adapter.refresh();
    expect(adapter.repository.state.value, isA<SharedReady>());
    return adapter.repository.state.value as SharedReady;
  }

  Future<SharedReady> bill() async {
    var current = await ready();
    expect(
      await adapter.submit(
        current,
        SharedChange(current.snapshot.copyWith(parties: [alex])),
      ),
      isA<SharedSaved>(),
    );
    current = await ready();
    expect(
      await adapter.submit(
        current,
        SharedCommands.attachBill(current.snapshot, expense, 'INR', 'Dinner', {
          'alex': 4000,
        }, 6000),
      ),
      isA<SharedSaved>(),
    );
    return ready();
  }

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('orbit_shared');
    final raw = sqlite3.open('${tmp.path}/orbit.db');
    for (final line in File(
      'test/fixtures/legacy-schema-v13.sql',
    ).readAsStringSync().split('\n')) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) {
        raw.execute(line);
      }
    }
    raw.execute('PRAGMA user_version = 13');
    raw.close();
    db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
    await OrbitDao(db).replaceAll(
      const OrbitData(
        groups: [
          AccountGroup(
            id: 'g',
            name: 'Cash',
            kind: GroupKind.cash,
            sortOrder: 0,
          ),
        ],
        accounts: [cash],
        categories: [food, refunds],
        txs: [expense],
        recurring: [],
        tags: [],
        currencies: [
          Currency(
            code: 'INR',
            name: 'Rupee',
            symbol: '₹',
            rate: 1,
            main: true,
          ),
        ],
      ),
    );
    runtime = await OrbitRuntime.create(
      db,
      tmp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
    adapter = SharedDriftAdapter.of(runtime);
  });
  tearDown(() async {
    await adapter.dispose();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  test('shared read state distinguishes recovery/loading, ready and malformed integrity failure', () async {
    expect(adapter.repository.state.value, isA<SharedLoading>());
    runtime.startup.value = const StartupRecovering();
    await adapter.refresh();
    expect(adapter.repository.state.value, isA<SharedLoading>());
    runtime.startup.value = const StartupReady();
    final load = await ready();
    expect(load.snapshot.items, isEmpty);
    expect(load.ledger.txs, [expense]);
    await db
        .into(db.sharedRecords)
        .insertOnConflictUpdate(
          const SharedRecordRow(
            recordKey: 'party:bad',
            json: '{}',
          ).toCompanion(false),
        );
    await adapter.refresh();
    expect(adapter.repository.state.value, isA<SharedInvalid>());
    await db.delete(db.sharedRecords).go();
    expect((await ready()).snapshot.parties, isEmpty);
  });

  test('real observation refreshes coherent ledger/shared revisions and resumes after last consumer leaves', () async {
    expect(identical(adapter, SharedDriftAdapter.of(runtime)), isTrue);
    void listener() {}
    adapter.repository.state.addListener(listener);
    await until(() => adapter.repository.state.value is SharedReady);
    await bill();
    await OrbitDao(db).upsertTx(expense.copyWith(amount: 20000));
    await until(() => adapter.repository.state.value is SharedInvalid);
    await OrbitDao(db).upsertTx(expense);
    await until(() => adapter.repository.state.value is SharedReady);
    adapter.repository.state.removeListener(listener);
    final retained = adapter.repository.state.value;
    await OrbitDao(db).upsertAccounts([cash.copyWith(note: 'new observation')]);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(identical(adapter.repository.state.value, retained), isTrue);
    adapter.repository.state.addListener(listener);
    await until(
      () =>
          adapter.repository.state.value is SharedReady &&
          (adapter.repository.state.value as SharedReady).ledger.accounts.single.note == 'new observation',
    );
    adapter.repository.state.removeListener(listener);
  });

  test(
    'shared metadata and attached expense preserve bank rows, and stale shared or ledger references refuse writes',
    () async {
      final original = await bill();
      expect((await OrbitDao(db).snapshot()).txs, [expense]);
      final renamed = original.snapshot.copyWith(
        parties: [alex.copyWith(name: 'Alex updated')],
      );
      expect(
        await adapter.submit(original, SharedChange(renamed)),
        isA<SharedSaved>(),
      );
      expect(
        await adapter.submit(original, SharedChange(original.snapshot)),
        isA<SharedStale>(),
      );
      final current = await ready();
      await OrbitDao(db).upsertAccounts([cash.copyWith(note: 'edited account')]);
      expect(
        await adapter.submit(current, SharedChange(current.snapshot)),
        isA<SharedStale>(),
      );
      expect((await ready()).snapshot.parties.single.name, 'Alex updated');
      final latest = await ready();
      runtime.datasetGeneration.value++;
      expect(
        await adapter.submit(latest, SharedChange(latest.snapshot)),
        isA<SharedStale>(),
      );
    },
  );

  test('invalid candidates and unlinked new actual rows are refused without partially writing bank data', () async {
    final current = await bill();
    final actual = SharedCommands.actualPayment(
      'cash',
      100,
      DebtDirection.receive,
      2,
      'Unlinked',
    );
    final invalid = SharedChange(current.snapshot, newActual: [actual]);
    expect(await adapter.submit(current, invalid), isA<SharedFailed>());
    expect((await OrbitDao(db).snapshot()).txs, [expense]);
    final badShare = current.snapshot.copyWith(
      debts: [current.snapshot.debts.single.copyWith(principal: 9000)],
    );
    expect(
      await adapter.submit(current, SharedChange(badShare)),
      isA<SharedFailed>(),
    );
    expect((await ready()).snapshot.debts.single.principal, 4000);
  });

  test(
    'new repayment saves exactly one actual, and unlink optionally deletes only an owned created-here payment',
    () async {
      var current = await bill();
      final payment = SharedCommands.actualPayment(
        'cash',
        2000,
        DebtDirection.receive,
        2,
        'Repayment',
      ).copyWith(categoryId: refunds.id);
      expect(
        await adapter.submit(
          current,
          SharedCommands.repay(
            current.snapshot,
            'alex',
            DebtDirection.receive,
            'INR',
            payment,
            {current.snapshot.debts.single.id: 2000},
            createdHere: true,
          ),
        ),
        isA<SharedSaved>(),
      );
      current = await ready();
      expect(SharedEngine.outstanding(current.snapshot).single.recoverable, 2000);
      expect((await OrbitDao(db).snapshot()).txs.length, 2);
      expect(
        await adapter.submit(
          current,
          SharedCommands.unlinkPayment(
            current.snapshot,
            current.snapshot.settlements.single.id,
            deleteCreatedPayment: true,
          ),
        ),
        isA<SharedSaved>(),
      );
      current = await ready();
      expect(SharedEngine.outstanding(current.snapshot).single.recoverable, 4000);
      expect((await OrbitDao(db).snapshot()).txs, [expense]);
      final removed = SharedCommands.removeItem(
        current.snapshot,
        current.snapshot.items.single.id,
      );
      expect(
        await adapter.submit(
          current,
          SharedChange(removed.snapshot, deleteActual: {'expense'}),
        ),
        isA<SharedFailed>(),
      );
      expect((await OrbitDao(db).snapshot()).txs, [expense]);
      expect(await adapter.submit(current, removed), isA<SharedSaved>());
      expect((await OrbitDao(db).snapshot()).txs, [expense]);
    },
  );

  test(
    'linking and unlinking an existing payment never duplicates or deletes it',
    () async {
      var current = await bill();
      final payment = SharedCommands.actualPayment(
        'cash',
        1000,
        DebtDirection.receive,
        2,
        'Existing',
      ).copyWith(categoryId: refunds.id);
      await OrbitDao(db).upsertTx(payment);
      current = await ready();
      expect(
        await adapter.submit(
          current,
          SharedCommands.repay(
            current.snapshot,
            'alex',
            DebtDirection.receive,
            'INR',
            payment,
            {current.snapshot.debts.single.id: 1000},
            createdHere: false,
          ),
        ),
        isA<SharedSaved>(),
      );
      current = await ready();
      expect(
        () => SharedCommands.unlinkPayment(
          current.snapshot,
          current.snapshot.settlements.single.id,
          deleteCreatedPayment: true,
        ),
        throwsA(anything),
      );
      expect(
        await adapter.submit(
          current,
          SharedCommands.unlinkPayment(
            current.snapshot,
            current.snapshot.settlements.single.id,
          ),
        ),
        isA<SharedSaved>(),
      );
      expect((await OrbitDao(db).snapshot()).txs.length, 2);
    },
  );

  test('recovery refuses writes and a held read cannot publish the prior dataset after replacement', () async {
    final old = await ready();
    runtime.startup.value = const StartupRecovering();
    expect(
      await adapter.submit(old, SharedChange(old.snapshot)),
      isA<SharedStale>(),
    );
    runtime.startup.value = const StartupReady();
    final entered = Completer<void>(), release = Completer<void>();
    final write = runtime.boundary.mutate(() async {
      entered.complete();
      await release.future;
      await adapter.store.put(const SharedSnapshot(parties: [alex]));
      runtime.datasetGeneration.value++;
    });
    await entered.future;
    final read = adapter.refresh();
    release.complete();
    await write;
    await read;
    final latest = await ready();
    expect(latest.generation, runtime.datasetGeneration.value);
    expect(latest.snapshot.parties, [alex]);
  });
}
