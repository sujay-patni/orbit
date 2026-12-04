import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/more/presentation/more_guards.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:sqlite3/sqlite3.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed;
  @override
  Future<Uint8List> seal(Uint8List plain) async => plain;
}

class _AccountGuard extends LedgerGuards {
  _AccountGuard({this.issue});
  final String? issue;
  int checks = 0, saves = 0;
  @override
  Future<String?> accountIssue(List<Account> accounts) async {
    checks++;
    return issue;
  }

  @override
  Future<bool> saveAccounts(OrbitDao dao, List<Account> accounts) async {
    saves++;
    return super.saveAccounts(dao, accounts);
  }
}

const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const bank = Account(
  id: 'bank',
  name: 'Bank',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 1,
);
Account fresh(String id) => Account(
  id: id,
  name: 'Synthetic account',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 2,
);
final now = DateTime(2026, 11, 8, 12).millisecondsSinceEpoch;
Tx expense() => Tx(
  id: 'original',
  type: TxType.expense,
  date: now,
  accountId: 'cash',
  amount: 100,
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late LedgerStore store;
  GoalsRepository? goals;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('orbit_account_submit');
    final raw = sqlite3.open('${tmp.path}/orbit.db');
    for (final line in File(
      'test/fixtures/legacy-schema-v13.sql',
    ).readAsLinesSync()) {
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
            name: 'Bank',
            kind: GroupKind.bank,
            sortOrder: 0,
          ),
        ],
        accounts: const [cash, bank],
        categories: const [],
        recurring: const [],
        currencies: const [
          Currency(
            code: 'INR',
            name: 'Rupee',
            symbol: '₹',
            rate: 1,
            main: true,
          ),
          Currency(
            code: 'EUR',
            name: 'Euro',
            symbol: '€',
            rate: 90,
            main: false,
          ),
        ],
        txs: [expense()],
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
    store = LedgerStore(runtime, clock: () => now);
    await store.start();
  });
  tearDown(() async {
    await goals?.dispose();
    goals = null;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    store.dispose();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  Future<AccountSubmitResult> submit(
    Account account, {
    bool isNew = false,
    int target = 500,
    int? generation,
  }) => store.submitAccount(
    account,
    isNew: isNew,
    targetBalance: target,
    expectedDatasetGeneration: generation ?? runtime.datasetGeneration.value,
  );
  Future<OrbitData> snapshot() => OrbitDao(db).snapshot();

  test('guard refusal changes neither account nor balance and never calls the saver', () async {
    final guard = _AccountGuard(
      issue: 'Open Investments to change this linked account.',
    );
    store.guards = guard;
    final result = await submit(cash.copyWith(name: 'Changed'));
    expect(
      (result as AccountFailed).message,
      'Open Investments to change this linked account.',
    );
    final rows = await snapshot();
    expect(rows.accounts.firstWhere((a) => a.id == cash.id), cash);
    expect(rows.txs, [expense()]);
    expect((guard.checks, guard.saves), (1, 0));
  });

  test('queued save uses current rows including a future transfer destination amount', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final writer = runtime.boundary.mutate(() async {
      entered.complete();
      await release.future;
      await OrbitDao(db).upsertTx(
        Tx(
          id: 'concurrent',
          type: TxType.transfer,
          date: now + 86400000,
          accountId: 'bank',
          toAccountId: 'cash',
          amount: 500,
          toAmount: 450,
          createdAt: 2,
          updatedAt: 2,
        ),
      );
    });
    await entered.future;
    final saving = submit(cash.copyWith(name: 'Changed'), target: 1000);
    release.complete();
    await writer;
    expect(await saving, isA<AccountSaved>());
    final rows = await snapshot();
    expect(balances(rows.txs)['cash'], 1000);
    final difference = rows.txs.singleWhere((t) => t.note == 'Difference');
    expect(
      (difference.type, difference.amount, difference.categoryId),
      (TxType.income, 650, SystemCategories.unaccountedIncome),
    );
    expect(rows.accounts.firstWhere((a) => a.id == 'cash').name, 'Changed');
  });

  test(
    'generation replacement ahead of a queued save refuses the old draft',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      final generation = runtime.datasetGeneration.value;
      final replacement = runtime.boundary.mutate(() async {
        entered.complete();
        await release.future;
        runtime.datasetGeneration.value++;
      });
      await entered.future;
      final saving = submit(
        cash.copyWith(name: 'Stale draft'),
        generation: generation,
      );
      release.complete();
      await replacement;
      expect(
        (await saving as AccountFailed).message,
        'Your data was replaced. Review this account before saving.',
      );
      expect(
        (await snapshot()).accounts.firstWhere((a) => a.id == 'cash'),
        cash,
      );
      expect((await snapshot()).txs, [expense()]);
    },
  );

  test('new id collision and missing or deleted existing rows cannot overwrite or resurrect accounts', () async {
    expect(
      await submit(cash.copyWith(name: 'Collision'), isNew: true),
      isA<AccountFailed>(),
    );
    expect(await submit(fresh('missing')), isA<AccountFailed>());
    await OrbitDao(db).upsertAccount(cash.copyWith(deleted: true));
    expect(
      await submit(cash.copyWith(name: 'Resurrection')),
      isA<AccountFailed>(),
    );
    final rows = await snapshot();
    expect(
      rows.accounts.firstWhere((a) => a.id == 'cash'),
      cash.copyWith(deleted: true),
    );
    expect(rows.accounts.any((a) => a.id == 'missing'), isFalse);
    expect(rows.txs, [expense()]);
  });

  test('new stable ids keep positive negative and zero opening Difference semantics', () async {
    for (final (id, target) in [
      ('positive', 1250),
      ('negative', -250),
      ('zero', 0),
    ]) {
      expect(
        await submit(fresh(id), isNew: true, target: target),
        isA<AccountSaved>(),
      );
    }
    final rows = await snapshot();
    expect(rows.accounts.where((a) => a.id == 'positive'), hasLength(1));
    final positive = rows.txs.singleWhere((t) => t.accountId == 'positive');
    final negative = rows.txs.singleWhere((t) => t.accountId == 'negative');
    expect(
      (positive.type, positive.amount, positive.note, positive.categoryId),
      (TxType.income, 1250, 'Difference', SystemCategories.openingIncome),
    );
    expect(
      (negative.type, negative.amount, negative.note, negative.categoryId),
      (TxType.expense, 250, 'Difference', SystemCategories.openingExpense),
    );
    expect(rows.txs.where((t) => t.accountId == 'zero'), isEmpty);
    expect(
      await submit(fresh('positive'), isNew: true, target: 1250),
      isA<AccountFailed>(),
    );
    expect((await snapshot()).txs.length, rows.txs.length);
  });

  test('repeated existing target save creates no second adjustment', () async {
    expect(await submit(cash), isA<AccountSaved>());
    expect(await submit(cash), isA<AccountSaved>());
    final rows = await snapshot();
    expect(rows.txs.where((t) => t.note == 'Difference'), hasLength(1));
    expect(balances(rows.txs)['cash'], 500);
  });

  test('current group currency and payment references are required before changing fields', () async {
    for (final draft in [
      cash.copyWith(groupId: 'gone'),
      cash.copyWith(currency: 'gone'),
      cash.copyWith(payFromAccountId: 'gone'),
    ]) {
      expect(await submit(draft), isA<AccountFailed>());
    }
    expect((await snapshot()).accounts.firstWhere((a) => a.id == 'cash'), cash);
    expect((await snapshot()).txs, [expense()]);
  });

  test('real Goals saver preserves reserved currency and nullable clears with one successful notice', () async {
    await OrbitDao(db).upsertAccount(
      cash.copyWith(
        note: 'Old note',
        statementDay: 10,
        paymentDay: 15,
        payFromAccountId: 'bank',
      ),
    );
    await db
        .into(db.goals)
        .insert(
          const GoalRow(
            id: 'goal',
            name: 'Synthetic goal',
            kind: 'saving',
            currency: 'INR',
            targetMinor: 1000,
            dueDate: null,
            nextContributionDate: '2026-11-08',
            archived: 0,
            cycle: 1,
            revision: 0,
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.goalAllocations)
        .insert(
          const GoalAllocationRow(goalId: 'goal', accountId: 'cash', amountMinor: 50),
        );
    goals = GoalsRepository.of(runtime);
    final guard = _AccountGuard();
    store.guards = CompositeGuards([
      guard,
      moreGuards(runtime),
    ], accountSaver: moreAccountSaver(runtime));
    await runtime.boundary.mutate(store.guards.onStartupLocked);
    final messages = <String>[];
    final sub = store.messages.listen(messages.add);
    addTearDown(sub.cancel);
    final draft = cash.copyWith(
      name: 'Renamed',
      currency: 'EUR',
      note: null,
      statementDay: null,
      paymentDay: null,
      payFromAccountId: null,
    );
    expect((await submit(draft) as AccountSaved).currencyKept, isTrue);
    await Future<void>.delayed(Duration.zero);
    final saved = (await snapshot()).accounts.firstWhere((a) => a.id == 'cash');
    expect(saved, draft.copyWith(currency: 'INR'));
    expect(guard.checks, 1);
    expect(messages, [
      'Currency not changed: money in this account is reserved for goals.',
    ]);
    await db.customStatement(
      "CREATE TRIGGER reject_difference BEFORE INSERT ON txs WHEN NEW.note = 'Difference' BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END",
    );
    expect(
      await submit(draft.copyWith(name: 'Must roll back'), target: 800),
      isA<AccountFailed>(),
    );
    await Future<void>.delayed(Duration.zero);
    expect(
      (await snapshot()).accounts.firstWhere((a) => a.id == 'cash'),
      saved,
    );
    expect(messages, hasLength(1));
  });

  test('adjustment write failure rolls back account fields and exposes only a safe error', () async {
    await db.customStatement(
      "CREATE TRIGGER reject_difference BEFORE INSERT ON txs WHEN NEW.note = 'Difference' BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END",
    );
    final result = await submit(cash.copyWith(name: 'Must roll back'));
    expect(
      (result as AccountFailed).message,
      'Could not save. Review the account and try again.',
    );
    final rows = await snapshot();
    expect(rows.accounts.firstWhere((a) => a.id == 'cash'), cash);
    expect(rows.txs, [expense()]);
  });

  test('unrepresentable adjustment and pending recovery refuse without partial fields', () async {
    final result = await submit(
      cash.copyWith(name: 'Overflow'),
      target: 9223372036854775807,
    );
    expect((result as AccountFailed).message, contains('supported range'));
    expect(
      await submit(fresh('min'), isNew: true, target: -9223372036854775807 - 1),
      isA<AccountFailed>(),
    );
    runtime.startup.value = const StartupRecovering();
    expect(await submit(cash.copyWith(name: 'Recovery')), isA<AccountFailed>());
    final rows = await snapshot();
    expect(rows.accounts.firstWhere((a) => a.id == 'cash'), cash);
    expect(rows.accounts.any((a) => a.id == 'min'), isFalse);
    expect(rows.txs, [expense()]);
  });
}
