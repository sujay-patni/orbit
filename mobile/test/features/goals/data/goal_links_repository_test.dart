import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/goals/data/goal_link_guard.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List value) async => value;
  @override
  Future<Uint8List> seal(Uint8List value) async => value;
}

void main() {
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late GoalsRepository repo;
  late Directory temp;
  final now = DateTime(2026, 11, 13, 12);
  late Goal draft;
  String getGeneration() => repo.generationToken;
  Future<GoalsSnapshot> state() async {
    await repo.refresh();
    return repo.state.value;
  }

  Future<Goal> goal() async => (await state()).goals.single;
  Future<void> create({
    String kind = Goal.planned,
    GoalOptions? options,
  }) async {
    await repo.save(
      draft.copyWith(kind: kind),
      expectedGeneration: getGeneration(),
      expectedRevision: null,
      options: options,
    );
    await repo.allocate('trip', 0, {'bank': 40000}, getGeneration());
  }

  Tx entry(
    String id,
    int amount, {
    String account = 'bank',
    String type = TxType.expense,
  }) => Tx(
    id: id,
    type: type,
    date: now.millisecondsSinceEpoch,
    accountId: account,
    amount: amount,
    categoryId: Fx.categoryFor(type),
    createdAt: 1,
    updatedAt: 1,
  );
  Future<String> link(
    String id,
    int amount, {
    String account = 'bank',
    int hold = 0,
    int rereserve = 0,
    String type = TxType.expense,
    Map<String, int> sources = const {},
  }) async {
    final tx = entry(id, amount, account: account, type: type);
    await OrbitDao(db).upsertTx(tx);
    final g = await goal();
    return repo.link(
      g.id,
      g.revision,
      id,
      LinkPlan(
        role: GoalLinkEngine.roleFor(g, tx),
        amount: amount.abs(),
        sources: sources,
        hold: hold,
        holdAccountId: hold > 0 ? 'bank' : null,
        rereserve: rereserve,
      ),
      getGeneration(),
    );
  }

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('orbit_f6_synthetic_');
    db = OrbitDatabase(NativeDatabase.memory());
    const bank = Account(
      id: 'bank',
      name: 'Synthetic bank',
      groupId: 'bank',
      currency: 'INR',
      hidden: false,
      sortOrder: 0,
    );
    await OrbitDao(db).replaceAll(
      OrbitData(
        groups: const [
          AccountGroup(
            id: 'bank',
            name: 'Bank',
            kind: GroupKind.bank,
            sortOrder: 0,
          ),
        ],
        accounts: [
          bank,
          const Account(
            id: 'card',
            name: 'Synthetic card',
            groupId: 'bank',
            currency: 'INR',
            hidden: false,
            sortOrder: 1,
            paymentDay: 10,
          ),
        ],
        categories: const [Fx.food, Fx.salary],
        txs: [entry('opening', 100000, type: TxType.income)],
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
      temp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
    repo = GoalsRepository(runtime, clock: () => now);
    repo.markLedgerReady();
    draft = const Goal(
      id: 'trip',
      name: 'Synthetic trip',
      kind: Goal.planned,
      currency: 'INR',
      targetMinor: 60000,
      dueDate: '2026-12-20',
      nextContributionDate: '2026-11-13',
      createdAt: 1,
      updatedAt: 1,
    );
  });
  tearDown(() async {
    await repo.dispose();
    await db.close();
    temp.deleteSync(recursive: true);
  });
  final refused = throwsA(isA<RuleViolation>());

  test('bank purchase releases only selected reservation, entries unchanged, backup round trip', () async {
    await create(
      options: const GoalOptions(note: 'synthetic', categoryIds: ['travel']),
    );
    final id = await link('purchase', 12000, sources: {'bank': 12000});
    final before = await OrbitDao(db).snapshot();
    final s = await state();
    expect(s.allocations.single.amountMinor, 28000);
    expect(GoalLinkEngine.progress(s, s.goals.single).funded, 40000);
    expect(s.links.single.id, id);
    final module = GoalsModule(db);
    final rows = (await module.capture()).rows;
    await db.transaction(() => module.replace({}));
    expect(await db.select(db.goalLinks).get(), isEmpty);
    await db.transaction(() => module.replace(rows));
    expect((await module.capture()).rows, rows);
    expect((await OrbitDao(db).snapshot()).txs, before.txs);
  });
  test('legacy backup stays unversioned and clears newer links/options on replacement', () async {
    await create(kind: Goal.saving);
    final module = GoalsModule(db);
    final legacy = (await module.capture()).rows;
    expect(legacy.containsKey('f:format'), isFalse);
    await link('purchase', 1000, sources: {'bank': 1000});
    final g = await goal();
    await repo.save(
      g,
      expectedGeneration: getGeneration(),
      expectedRevision: g.revision,
      options: const GoalOptions(note: 'new options'),
    );
    expect((await module.capture()).rows.containsKey('f:format'), isTrue);
    await db.transaction(() => module.replace(legacy));
    expect((await module.capture()).rows, legacy);
    expect(await db.select(db.goalLinks).get(), isEmpty);
    expect(await db.select(db.goalOptions).get(), isEmpty);
  });
  test(
    'fresh state prevents overlapping links beyond the saved amount',
    () async {
      await create();
      await link('purchase', 1000, sources: {'bank': 1000});
      final before = (await GoalsModule(db).capture()).rows;
      await expectLater(
        repo.link(
          'trip',
          (await goal()).revision,
          'purchase',
          const LinkPlan(role: GoalLink.purchase, amount: 1),
          getGeneration(),
        ),
        refused,
      );
      expect((await GoalsModule(db).capture()).rows, before);
    },
  );
  test(
    'card hold cannot be allocated away and releases exactly once',
    () async {
      await create();
      final id = await link('purchase', 5000, account: 'card', hold: 5000);
      var g = await goal();
      await expectLater(
        repo.allocate(g.id, g.revision, {'bank': 4999}, getGeneration()),
        refused,
      );
      await repo.releaseHold(g.id, g.revision, id, getGeneration());
      g = await goal();
      await expectLater(
        repo.releaseHold(g.id, g.revision, id, getGeneration()),
        refused,
      );
      final s = await state();
      expect(s.allocations.single.amountMinor, 35000);
      expect(s.links.single.holdMinor, 0);
      expect((await GoalsModule(db).capture()).findings, isEmpty);
    },
  );
  test('unlink leaves released money released and clears card hold without releasing reservation', () async {
    await create();
    final id = await link('purchase', 5000, sources: {'bank': 5000});
    await repo.unlink('trip', (await goal()).revision, id, getGeneration());
    expect((await state()).allocations.single.amountMinor, 35000);
    final cardId = await link(
      'cardPurchase',
      2000,
      account: 'card',
      hold: 2000,
    );
    await repo.unlink('trip', (await goal()).revision, cardId, getGeneration());
    expect((await state()).allocations.single.amountMinor, 35000);
    expect((await GoalsModule(db).capture()).findings, isEmpty);
  });
  test('negative expense refund re-reserve is opt-in; unlink purchase cannot orphan refunds', () async {
    await create();
    final purchase = await link('purchase', 12000, sources: {'bank': 12000});
    final refund = await link('refund', -6000, rereserve: 6000);
    final s = await state();
    expect(s.allocations.single.amountMinor, 34000);
    expect(GoalLinkEngine.spent(s, s.goals.single), 6000);
    await expectLater(
      repo.unlink('trip', s.goals.single.revision, purchase, getGeneration()),
      refused,
    );
    await repo.unlink('trip', (await goal()).revision, refund, getGeneration());
    await repo.unlink(
      'trip',
      (await goal()).revision,
      purchase,
      getGeneration(),
    );
    expect((await state()).allocations.single.amountMinor, 34000);
    expect((await GoalsModule(db).capture()).findings, isEmpty);
  });
  test('renew carries allocations and old-cycle card holds; release option clears both', () async {
    await create(kind: Goal.sinking);
    await link('purchase', 5000, account: 'card', hold: 5000);
    await repo.lifecycle(
      'trip',
      (await goal()).revision,
      'renew',
      getGeneration(),
      target: 60000,
      next: '2027-11-13',
      due: '2027-12-20',
      carry: true,
    );
    var s = await state();
    expect(s.goals.single.cycle, 2);
    expect(s.allocations.single.amountMinor, 40000);
    expect(s.links.single.holdMinor, 5000);
    expect(GoalLinkEngine.spent(s, s.goals.single), 0);
    expect((await GoalsModule(db).capture()).findings, isEmpty);
    await repo.lifecycle(
      'trip',
      (await goal()).revision,
      'renew',
      getGeneration(),
      target: 60000,
      next: '2028-11-13',
    );
    s = await state();
    expect(s.allocations, isEmpty);
    expect(s.links.single.holdMinor, 0);
    expect((await GoalsModule(db).capture()).findings, isEmpty);
  });
  test(
    'complete archives planned goal, clears holds, and keeps spending history',
    () async {
      await create();
      await link('purchase', 5000, account: 'card', hold: 5000);
      await repo.lifecycle(
        'trip',
        (await goal()).revision,
        'complete',
        getGeneration(),
      );
      final s = await state();
      expect(s.goals.single.archived, isTrue);
      expect(s.allocations, isEmpty);
      expect(s.links.single.amountMinor, 5000);
      expect((await GoalsModule(db).capture()).findings, isEmpty);
    },
  );
  test('stale revision, stale generation and missing saved entry refuse without writes', () async {
    await create();
    await OrbitDao(db).upsertTx(entry('purchase', 1000));
    final before = (await GoalsModule(db).capture()).rows;
    const plan = LinkPlan(
      role: GoalLink.purchase,
      amount: 1000,
      sources: {'bank': 1000},
    );
    await expectLater(
      repo.link('trip', 0, 'purchase', plan, getGeneration()),
      refused,
    );
    await expectLater(repo.link('trip', 1, 'purchase', plan, 'stale'), refused);
    await expectLater(
      repo.link('trip', 1, 'missing', plan, getGeneration()),
      refused,
    );
    expect((await GoalsModule(db).capture()).rows, before);
  });
  test('failure writing a link rolls back allocation, revision and history together', () async {
    await create();
    await OrbitDao(db).upsertTx(entry('purchase', 1000));
    final before = (await GoalsModule(db).capture()).rows;
    await db.customStatement(
      "CREATE TRIGGER fail_link BEFORE INSERT ON goal_links BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END",
    );
    await expectLater(
      repo.link(
        'trip',
        1,
        'purchase',
        const LinkPlan(
          role: GoalLink.purchase,
          amount: 1000,
          sources: {'bank': 1000},
        ),
        getGeneration(),
      ),
      throwsA(anything),
    );
    expect((await GoalsModule(db).capture()).rows, before);
  });
  test('guard protects delete, purge, amount, type, account, currency and transformed edits', () async {
    await create();
    await link('purchase', 12000, sources: {'bank': 12000});
    final guard = GoalLinkGuard(db);
    final tx = entry('purchase', 12000);
    expect(await guard.trashIssue(['purchase']), GoalLinkGuard.message);
    expect(await guard.purgeIssue(['purchase']), GoalLinkGuard.message);
    for (final edited in [
      tx.copyWith(amount: 11999),
      tx.copyWith(amount: -12000),
      tx.copyWith(type: TxType.income),
      tx.copyWith(accountId: 'card'),
      tx.copyWith(currency: 'USD'),
    ]) {
      expect(await guard.bulkIssue([edited]), GoalLinkGuard.message);
      expect(
        await guard.entryIssue(SingleEntry(edited)),
        GoalLinkGuard.message,
      );
    }
    expect(
      await guard.entryIssue(InstallmentEntry(tx, 2)),
      GoalLinkGuard.message,
    );
    expect(
      await guard.entryIssue(
        SingleEntry(tx.copyWith(amount: 13000, note: 'edited')),
      ),
      isNull,
    );
    final bank = (await OrbitDao(
      db,
    ).snapshot()).accounts.firstWhere((a) => a.id == 'bank');
    expect(
      await guard.accountIssue([bank.copyWith(currency: 'USD')]),
      GoalLinkGuard.message,
    );
    await repo.unlink(
      'trip',
      (await goal()).revision,
      (await state()).links.single.id,
      getGeneration(),
    );
    expect(await guard.trashIssue(['purchase']), isNull);
  });
  test(
    'ledger saving path actually invokes goal guard for linked entries',
    () async {
      await create();
      await link('purchase', 1000, sources: {'bank': 1000});
      final store = LedgerStore(runtime, guards: GoalLinkGuard(db));
      await store.start();
      final result = await store.submitEntry(
        SingleEntry(entry('purchase', 999)),
        expectedDatasetGeneration: runtime.datasetGeneration.value,
      );
      expect(result, isA<EntryFailed>());
      expect((result as EntryFailed).message, GoalLinkGuard.message);
      await store.deleteTx('purchase');
      expect(
        (await db.select(db.txs).get()).any((t) => t.id == 'purchase'),
        isTrue,
      );
      store.dispose();
    },
  );
  test(
    'restore rejects damaged amounts, cycles, holds, history and newer format',
    () async {
      await create();
      await link('purchase', 5000, account: 'card', hold: 5000);
      final original = (await GoalsModule(db).capture()).rows;
      for (final change in <String, Object?>{
        'amountMinor': -1,
        'cycle': 2,
        'holdMinor': 40001,
        'role': GoalLink.withdrawal,
      }.entries) {
        final rows = Map<String, String>.from(original);
        final key = rows.keys.firstWhere((k) => k.startsWith('l:'));
        final row = jsonDecode(rows[key]!) as Map<String, dynamic>;
        row[change.key] = change.value;
        rows[key] = jsonEncode(row);
        expect(() => GoalsModule.decode(rows), throwsA(anything));
      }
      final rows = Map<String, String>.from(original)..remove('f:format');
      expect(() => GoalsModule.decode(rows), throwsA(anything));
      final future = Map<String, String>.from(original)..['f:format'] = '{"type":"format","version":3}';
      expect(() => GoalsModule.decode(future), throwsA(anything));
      final brokenHistory = Map<String, String>.from(original);
      brokenHistory.removeWhere(
        (k, v) => k.startsWith('e:') && (jsonDecode(v) as Map)['kind'] == 'reserve',
      );
      expect(() => GoalsModule.decode(brokenHistory), throwsA(anything));
    },
  );
  test('missing linked entry warns; wrong entry role blocks restore', () async {
    await create();
    await link('purchase', 12000, sources: {'bank': 12000});
    final module = await GoalsModule(db).capture();
    final ledger = await OrbitDao(db).snapshot();
    await (db.delete(db.txs)..where((t) => t.id.equals('purchase'))).go();
    final missing = GoalsModule.staticFindings(
      module,
      await OrbitDao(db).snapshot(),
    );
    expect(missing.single.severity.name, 'warning');
    await OrbitDao(db).upsertTx(entry('purchase', 12000, type: TxType.income));
    final invalid = GoalsModule.staticFindings(
      module,
      await OrbitDao(db).snapshot(),
    );
    expect(invalid.single.severity.name, 'blocking');
    expect(GoalsModule.staticFindings(module, ledger), isEmpty);
  });
}
