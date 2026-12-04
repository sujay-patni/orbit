import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, GoalRow, GoalAllocationRow, GoalEventRow;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/more/presentation/more_guards.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../support/ledger_fixture.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List value) async => value;
  @override
  Future<Uint8List> seal(Uint8List value) async => value;
}

const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
  note: 'old note',
);
const bank = Account(
  id: 'bank',
  name: 'Bank',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 1,
);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late GoalsRepository repository;
  late DateTime now;
  Future<void> goal(String id, String name, {bool archived = false}) => db
      .into(db.goals)
      .insertOnConflictUpdate(
        GoalRow(
          id: id,
          name: name,
          kind: 'saving',
          currency: 'INR',
          targetMinor: 100000,
          dueDate: null,
          nextContributionDate: '2030-01-01',
          archived: archived ? 1 : 0,
          cycle: 1,
          revision: 0,
          createdAt: 1,
          updatedAt: 1,
        ).toCompanion(false),
      );
  Future<void> allocation(String goalId, String accountId, int value) => db
      .into(db.goalAllocations)
      .insertOnConflictUpdate(
        GoalAllocationRow(
          goalId: goalId,
          accountId: accountId,
          amountMinor: value,
        ).toCompanion(false),
      );
  Future<void> event(String id, int time) => db
      .into(db.goalEvents)
      .insertOnConflictUpdate(
        GoalEventRow(
          id: id,
          goalId: 'g',
          accountId: null,
          cycle: 1,
          kind: 'create',
          deltaMinor: 0,
          timestamp: time,
          snapshotJson: '{}',
        ).toCompanion(false),
      );
  Tx tx(String id, int amount, DateTime date, {String account = 'cash'}) => Tx(
    id: id,
    type: TxType.income,
    date: date.millisecondsSinceEpoch,
    accountId: account,
    amount: amount,
    categoryId: Fx.salary.id,
    createdAt: 1,
    updatedAt: 1,
  );
  Future<void> until(bool Function() predicate) async {
    final limit = DateTime.now().add(const Duration(seconds: 5));
    while (!predicate()) {
      if (DateTime.now().isAfter(limit)) {
        fail('Goals read model did not reach expected state');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  void observe() => repository.state.addListener(() {});

  Goal draft({
    String id = 'new',
    String kind = Goal.saving,
    String? due = '2030-12-31',
  }) => Goal(
    id: id,
    name: '  Emergency  ',
    kind: kind,
    currency: 'INR',
    targetMinor: 100000,
    dueDate: due,
    nextContributionDate: '2030-01-31',
    createdAt: 1,
    updatedAt: 1,
  );
  Future<void> create(Goal value) async {
    repository.markLedgerReady();
    await repository.save(
      value,
      expectedGeneration: repository.generationToken,
      expectedRevision: null,
    );
  }

  Future<GoalsSnapshot> stored() async {
    observe();
    await repository.refresh();
    return repository.state.value;
  }

  Matcher refusal(String text) => throwsA(predicate((e) => '$e'.contains(text)));

  setUp(() async {
    now = DateTime(2030, 1, 1, 12);
    tmp = Directory.systemTemp.createTempSync('orbit_goals');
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
      OrbitData(
        groups: const [
          AccountGroup(
            id: 'g',
            name: 'Cash group',
            kind: GroupKind.cash,
            sortOrder: 0,
          ),
        ],
        accounts: [cash, bank],
        categories: const [Fx.salary],
        txs: [tx('opening', 10000, now)],
        recurring: const [],
        currencies: const [
          Currency(
            code: 'INR',
            name: 'Rupee',
            symbol: '₹',
            rate: 1,
            main: true,
          ),
        ],
        tags: const [],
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
    repository = GoalsRepository(
      runtime,
      clock: () => now,
      pollInterval: const Duration(milliseconds: 10),
      retryDelay: const Duration(milliseconds: 30),
    );
  });
  tearDown(() async {
    await repository.dispose();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  test('unobserved/loading and loaded snapshot are distinct from catch-up readiness', () async {
    expect(repository.state.value.loaded, isFalse);
    expect(repository.ready.value, isFalse);
    observe();
    await until(() => repository.state.value.loaded);
    expect(repository.state.value.balances, {'cash': 10000, 'bank': 0});
    expect(repository.ready.value, isFalse);
    repository.markLedgerReady();
    expect(repository.ready.value, isTrue);
    runtime.startup.value = const StartupRecovering();
    expect(repository.ready.value, isFalse);
    expect(repository.state.value.loaded, isFalse);
    expect(repository.state.value.error, isNull);
    runtime.startup.value = const StartupReady();
    await until(() => repository.state.value.loaded);
    expect(repository.ready.value, isTrue);
  });

  test(
    'ordered live snapshots include all goal tables and ledger changes',
    () async {
      await goal('1', 'zeta');
      await goal('2', 'Alpha');
      await goal('3', 'alpha');
      await goal('4', 'Aardvark', archived: true);
      await allocation('3', 'cash', 200);
      await allocation('2', 'cash', 300);
      await allocation('2', 'bank', 400);
      await event('b', 2);
      await event('a', 2);
      await event('c', 1);
      observe();
      await until(() => repository.state.value.loaded);
      final snapshot = repository.state.value;
      expect(snapshot.goals.map((g) => g.id), ['2', '3', '1', '4']);
      expect(snapshot.allocations.map((a) => '${a.goalId}/${a.accountId}'), [
        '2/bank',
        '2/cash',
        '3/cash',
      ]);
      expect(snapshot.events.map((e) => e.id), ['a', 'b', 'c']);
      await OrbitDao(db).upsertTx(tx('extra', 250, now));
      await until(() => repository.state.value.balances['cash'] == 10250);
      await goal('5', 'New');
      await allocation('5', 'bank', 500);
      await until(
        () => repository.state.value.allocations.any((a) => a.goalId == '5'),
      );
      expect(repository.state.value.goals.any((g) => g.id == '5'), isTrue);
    },
  );

  test('today cutoff excludes future entries and polling refreshes at the next local day', () async {
    await OrbitDao(db).upsertTx(tx('tomorrow', 2000, now.add(const Duration(days: 1))));
    observe();
    await until(() => repository.state.value.loaded);
    expect(repository.state.value.balances['cash'], 10000);
    now = now.add(const Duration(days: 1));
    await until(() => repository.state.value.balances['cash'] == 12000);
  });

  test('read errors publish unloaded error instead of empty success and retry without a notification', () async {
    await OrbitDao(db).upsertTx(tx('broken', 1, now, account: 'missing'));
    observe();
    await until(() => repository.state.value.error != null);
    expect(repository.state.value.loaded, isFalse);
    expect(
      repository.state.value.error,
      'Goal balances are unavailable. Retrying…',
    );
    expect(repository.state.value.balances, isEmpty);
    // customStatement deliberately emits no table update; the retry timer must recover.
    await db.customStatement("DELETE FROM txs WHERE id = 'broken'");
    await until(() => repository.state.value.loaded);
    expect(repository.state.value.error, isNull);
    expect(repository.state.value.balances['cash'], 10000);
  });

  test('generation invalidates stale reads and publishes only the replacement after a held boundary', () async {
    await goal('old', 'Old');
    observe();
    await until(() => repository.state.value.loaded);
    final oldToken = repository.generationToken;
    final entered = Completer<void>(), release = Completer<void>();
    final hold = runtime.boundary.mutate(() async {
      entered.complete();
      await release.future;
      await db.delete(db.goals).go();
      await goal('new', 'New');
    });
    await entered.future;
    final pending = repository.refresh();
    final published = <List<String>>[];
    repository.state.addListener(() {
      if (repository.state.value.loaded) {
        published.add(repository.state.value.goals.map((g) => g.id).toList());
      }
    });
    runtime.datasetGeneration.value++;
    expect(repository.generationToken, isNot(oldToken));
    expect(repository.state.value.loaded, isFalse);
    release.complete();
    await hold;
    await pending;
    await until(
      () => repository.state.value.loaded && repository.state.value.goals.single.id == 'new',
    );
    expect(published, isNotEmpty);
    expect(
      published.every((ids) => ids.length == 1 && ids.single == 'new'),
      isTrue,
    );
  });

  test(
    'last listener stops observation and a new listener refreshes current rows',
    () async {
      void listener() {}
      repository.state.addListener(listener);
      await until(() => repository.state.value.loaded);
      repository.state.removeListener(listener);
      await OrbitDao(db).upsertTx(tx('unobserved', 300, now));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(repository.state.value.balances['cash'], 10000);
      repository.state.addListener(listener);
      await until(() => repository.state.value.balances['cash'] == 10300);
    },
  );

  test('reserved currency is kept while other edits/null clearing and zero-reserved accounts save normally', () async {
    await goal('g', 'Goal');
    await allocation('g', 'cash', 1000);
    await allocation('g', 'bank', 0);
    final kept = await runtime.boundary.mutate(
      () => repository.saveAccounts([
        cash.copyWith(currency: 'USD', hidden: true, note: null),
        bank.copyWith(currency: 'USD'),
      ]),
    );
    expect(kept, isTrue);
    final accounts = (await OrbitDao(db).snapshot()).accounts;
    final savedCash = accounts.firstWhere((a) => a.id == 'cash');
    expect(savedCash.currency, 'INR');
    expect(savedCash.hidden, isTrue);
    expect(savedCash.note, isNull);
    expect(accounts.firstWhere((a) => a.id == 'bank').currency, 'USD');
    await db.delete(db.goalAllocations).go();
    expect(
      await runtime.boundary.mutate(
        () => repository.saveAccounts([savedCash.copyWith(currency: 'USD')]),
      ),
      isFalse,
    );
    expect(
      (await OrbitDao(
        db,
      ).snapshot()).accounts.firstWhere((a) => a.id == 'cash').currency,
      'USD',
    );
  });

  test('per-runtime accessor and canonical startup/account saver hooks are live and do not deadlock', () async {
    final shared = GoalsRepository.of(runtime);
    expect(identical(shared, GoalsRepository.of(runtime)), isTrue);
    final store = LedgerStore(
      runtime,
      guards: CompositeGuards([
        moreGuards(runtime),
      ], accountSaver: moreAccountSaver(runtime)),
    );
    await store.start().timeout(const Duration(seconds: 5));
    expect(shared.ready.value, isTrue);
    await goal('g', 'Goal');
    await allocation('g', 'cash', 100);
    final messages = <String>[];
    final subscription = store.messages.listen(messages.add);
    await store.saveAccount(cash.copyWith(currency: 'USD'));
    expect(
      (await OrbitDao(
        db,
      ).snapshot()).accounts.firstWhere((a) => a.id == 'cash').currency,
      'INR',
    );
    await until(() => messages.isNotEmpty);
    expect(
      messages.single,
      'Currency not changed: money in this account is reserved for goals.',
    );
    await subscription.cancel();
    store.dispose();
    await shared.dispose();
    final next = GoalsRepository.of(runtime);
    expect(next.generationToken, isNot(shared.generationToken));
    await next.dispose();
  });

  test('commands refuse unready recovery and stale generation before creating any rows', () async {
    await expectLater(
      repository.save(
        draft(),
        expectedGeneration: repository.generationToken,
        expectedRevision: null,
      ),
      refusal('Wait for ledger recovery'),
    );
    repository.markLedgerReady();
    final oldToken = repository.generationToken;
    runtime.datasetGeneration.value++;
    await expectLater(
      repository.save(
        draft(),
        expectedGeneration: oldToken,
        expectedRevision: null,
      ),
      refusal('The dataset changed'),
    );
    expect(await db.select(db.goals).get(), isEmpty);
    expect(await db.select(db.goalEvents).get(), isEmpty);
  });

  test(
    'save trims names, preserves immutable history, clears nullable due date and rejects stale edits/collisions',
    () async {
      await create(draft());
      var row = (await stored()).goals.single;
      expect(row.name, 'Emergency');
      expect(
        (row.revision, row.cycle, row.createdAt),
        (0, 1, now.millisecondsSinceEpoch),
      );
      final created = row.createdAt;
      now = now.subtract(const Duration(days: 1));
      await repository.save(
        draft(due: null).copyWith(name: ' Edited ', archived: true, cycle: 8),
        expectedGeneration: repository.generationToken,
        expectedRevision: 0,
      );
      row = (await stored()).goals.single;
      expect(
        (row.name, row.dueDate, row.revision, row.archived, row.cycle),
        ('Edited', null, 1, false, 1),
      );
      expect((row.createdAt, row.updatedAt), (created, created));
      await expectLater(
        repository.save(
          draft(),
          expectedGeneration: repository.generationToken,
          expectedRevision: 0,
        ),
        refusal('This goal changed'),
      );
      await expectLater(
        repository.save(
          draft(),
          expectedGeneration: repository.generationToken,
          expectedRevision: null,
        ),
        refusal('already exists'),
      );
      await expectLater(
        repository.save(
          draft(kind: Goal.sinking),
          expectedGeneration: repository.generationToken,
          expectedRevision: 1,
        ),
        refusal('cannot change'),
      );
      expect((await stored()).events.map((e) => e.kind).toSet(), {
        'create',
        'edit',
      });
      expect((await GoalsModule(db).capture()).findings, isEmpty);
    },
  );

  test('allocation rechecks shared capacity, replaces totals atomically and never changes the ledger', () async {
    await create(draft());
    await create(draft(id: 'other'));
    final ledger = await OrbitDao(db).snapshot();
    final token = repository.generationToken;
    await repository.allocate('new', 0, {'cash': 3000}, token);
    await repository.allocate('other', 0, {'cash': 6000}, token);
    final before = await stored();
    await expectLater(
      repository.allocate('new', 1, {'cash': 5000}, token),
      refusal('not enough unreserved money'),
    );
    expect((await stored()).events.length, before.events.length);
    expect((await stored()).goals.firstWhere((g) => g.id == 'new').revision, 1);
    await repository.allocate('new', 1, {'cash': 2000, 'bank': 0}, token);
    final after = await stored();
    expect(
      after.allocations.firstWhere((a) => a.goalId == 'new').amountMinor,
      2000,
    );
    expect(after.allocations.any((a) => a.accountId == 'bank'), isFalse);
    expect(
      after.events.any((e) => e.kind == 'release' && e.deltaMinor == -1000),
      isTrue,
    );
    expect((await OrbitDao(db).snapshot()).txs, ledger.txs);
    expect((await OrbitDao(db).snapshot()).accounts, ledger.accounts);
    expect((await GoalsModule(db).capture()).findings, isEmpty);
  });

  test('allocation uses fresh balances/eligibility while allowing reductions during shortage', () async {
    await create(draft());
    final token = repository.generationToken;
    await repository.allocate('new', 0, {'cash': 8000}, token);
    await OrbitDao(db).upsertTxs([tx('opening', 1000, now)]);
    await OrbitDao(db).upsertAccounts([cash.copyWith(hidden: true)]);
    await expectLater(
      repository.allocate('new', 1, {'cash': 9000}, token),
      refusal('visible cash'),
    );
    await repository.allocate('new', 1, {'cash': 4000}, token);
    expect((await stored()).allocations.single.amountMinor, 4000);
    await expectLater(
      repository.allocate('new', 2, {'cash': -1}, token),
      refusal('cannot be negative'),
    );
    await repository.allocate('new', 2, {}, token);
    expect((await stored()).allocations, isEmpty);
    expect((await GoalsModule(db).capture()).findings, isEmpty);
  });

  test('archive/reopen/renew release reservations and retain exact cycle/history without ledger writes', () async {
    await create(draft(kind: Goal.sinking));
    final token = repository.generationToken;
    final txs = (await OrbitDao(db).snapshot()).txs;
    await repository.allocate('new', 0, {'cash': 1000}, token);
    await repository.lifecycle('new', 1, 'archive', token);
    expect((await stored()).allocations, isEmpty);
    expect((await stored()).goals.single.archived, isTrue);
    await expectLater(
      repository.allocate('new', 2, {'cash': 1}, token),
      refusal('Reopen the goal'),
    );
    await repository.lifecycle('new', 2, 'reopen', token);
    await repository.allocate('new', 3, {'cash': 2000}, token);
    await repository.lifecycle(
      'new',
      4,
      'renew',
      token,
      target: 200000,
      next: '2031-01-31',
    );
    final snapshot = await stored();
    final renewed = snapshot.goals.single;
    expect(
      (
        renewed.cycle,
        renewed.revision,
        renewed.targetMinor,
        renewed.dueDate,
        renewed.nextContributionDate,
      ),
      (2, 5, 200000, null, '2031-01-31'),
    );
    expect(snapshot.allocations, isEmpty);
    expect(
      snapshot.events.where((e) => e.kind == 'release').map((e) => (e.cycle, e.deltaMinor)).toSet(),
      {(1, -1000), (1, -2000)},
    );
    expect(snapshot.events.singleWhere((e) => e.kind == 'renew').cycle, 2);
    expect((await OrbitDao(db).snapshot()).txs, txs);
    expect((await GoalsModule(db).capture()).findings, isEmpty);
  });

  test(
    'lifecycle refuses invalid transitions and rolls back invalid renewal',
    () async {
      await create(draft());
      final token = repository.generationToken;
      await expectLater(
        repository.lifecycle('new', 0, 'reopen', token),
        refusal('state changed'),
      );
      await expectLater(
        repository.lifecycle(
          'new',
          0,
          'renew',
          token,
          target: 100,
          next: '2031-01-01',
        ),
        refusal('Only sinking funds'),
      );
      await create(draft(id: 'sink', kind: Goal.sinking));
      await repository.allocate('sink', 0, {'cash': 500}, token);
      await expectLater(
        repository.lifecycle(
          'sink',
          1,
          'renew',
          token,
          target: 0,
          next: 'invalid',
        ),
        refusal('positive target'),
      );
      expect((await stored()).allocations.single.amountMinor, 500);
      expect(
        (await stored()).goals.singleWhere((g) => g.id == 'sink').revision,
        1,
      );
      await expectLater(
        repository.lifecycle('missing', 0, 'archive', token),
        refusal('no longer available'),
      );
    },
  );
}
