import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase;
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const _food = Category(
  id: 'food',
  name: 'Food',
  type: TxType.expense,
  parentId: null,
  sortOrder: 0,
  archived: false,
);

Tx _entry(String id, {String type = TxType.expense, String? categoryId}) => Tx(
  id: id,
  type: type,
  categoryId: categoryId,
  accountId: 'bank',
  amount: 500,
  date: 15,
  createdAt: 15,
  updatedAt: 15,
);

void main() {
  late OrbitDatabase db;
  late OrbitDao dao;

  setUp(() async {
    db = OrbitDatabase(NativeDatabase.memory());
    dao = OrbitDao(db);
    await dao.upsertCategory(_food);
  });
  tearDown(() => db.close());

  test('checked direct writes roll back invalid new income and expense rows', () async {
    final good = _entry('good', categoryId: _food.id);
    for (final bad in [
      _entry('blank'),
      _entry('missing', categoryId: 'unknown'),
      _entry('wrong-type', type: TxType.income, categoryId: _food.id),
      _entry('system', categoryId: SystemCategories.openingExpense),
    ]) {
      await expectLater(dao.upsertTxs([good, bad]), throwsA(isA<LedgerInvariantViolation>()));
      expect(await dao.txsByIds([good.id, bad.id]), isEmpty);
    }
    await dao.upsertTx(good);
    await expectLater(dao.upsertTx(good.copyWith(categoryId: null)), throwsA(isA<LedgerInvariantViolation>()));
    await dao.upsertTx(_entry('transfer', type: TxType.transfer));
    expect(await dao.txsByIds(['good', 'transfer']), hasLength(2));
  });

  test('legacy entries and archived historical categories are preserved through edits and trash', () async {
    final legacy = _entry('legacy');
    final archived = _entry('binned', categoryId: _food.id);
    await db.into(db.txs).insert(OrbitDao.txRow(legacy));
    await dao.upsertTx(archived);
    await dao.moveToTrash([archived.id], 20);
    expect(await dao.categoryInUse(_food.id), isTrue);
    await dao.upsertCategory(_food.copyWith(archived: true));
    await dao.restoreFromTrash([archived.id]);
    final restored = (await dao.txsByIds([archived.id])).single;
    expect(restored.categoryId, _food.id);
    await dao.upsertTx(restored.copyWith(tags: 'historical'));
    await dao.upsertTx(legacy.copyWith(tags: 'legacy'));
    await expectLater(dao.upsertTx(_entry('new', categoryId: _food.id)), throwsA(isA<LedgerInvariantViolation>()));
  });

  test('legacy uncategorised schedules still post and new uncategorised schedules are refused', () async {
    final cutoff = DateTime(2026, 1, 3).millisecondsSinceEpoch;
    final schedule = Recurring(
      id: 'legacy-schedule',
      type: TxType.expense,
      accountId: 'bank',
      amount: 125,
      frequency: Frequency.daily,
      nextDate: DateTime(2026, 1, 2).millisecondsSinceEpoch,
    );
    await expectLater(dao.upsertRecurring(schedule), throwsA(isA<LedgerInvariantViolation>()));
    await db.into(db.recurring).insert(OrbitDao.recurringRow(schedule));
    await dao.generateDueRecurring(cutoff, cutoff);
    await dao.generateDueRecurring(cutoff, cutoff);
    final stored = await dao.snapshot();
    final ledger = LedgerView(txs: stored.txs, recurring: stored.recurring);
    expect(ledger.uncategorisedRecurringCount, 1);
    expect(ledger.uncategorisedEntries.map((row) => row.recurringId), [schedule.id, schedule.id]);
    expect(ledger.statSums(stored.txs), (0, 250));
  });

  test('only opening balances drop out of spending and reserved categories stay protected', () async {
    final opening = _entry('opening', categoryId: SystemCategories.openingExpense);
    final correction = _entry('correction', categoryId: SystemCategories.unaccountedExpense);
    for (final row in [opening, correction]) {
      await dao.upsertTx(row, origin: CategoryWriteOrigin.balanceAdjustment);
    }
    final rows = await dao.txsByIds([opening.id, correction.id]);
    final categories = await dao.allCategories();
    final ledger = LedgerView(categories: categories, txs: rows);
    expect(balanceBefore(rows, 'bank', 16), -1000);
    expect(ledger.statSums(rows), (0, 500));
    expect(ledger.budgetEntries(null, rows), [correction]);
    expect(ledger.pickableCategories(TxType.expense), [_food]);
    await expectLater(dao.deleteCategory(SystemCategories.openingExpense), throwsA(isA<LedgerInvariantViolation>()));
    await expectLater(
      dao.upsertCategory(_food.copyWith(parentId: SystemCategories.unaccountedExpense)),
      throwsA(isA<LedgerInvariantViolation>()),
    );
  });
}
