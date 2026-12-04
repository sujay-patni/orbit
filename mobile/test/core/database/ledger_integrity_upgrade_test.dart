import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/ledger_integrity_upgrade.dart';
import 'package:orbit/core/database/orbit_database.dart' show CategoryRow, TxRow;
import 'package:orbit/core/database/system_categories.dart';

TxRow _row(String id, String account, int time) => TxRow(
  id: id,
  type: 'income',
  accountId: account,
  amount: 100,
  date: time,
  createdAt: time,
  updatedAt: time,
  note: 'Difference',
  description: '',
  tags: '',
);

void main() {
  test('classifies adjustments using live and trashed history and conserves exact balances', () {
    final live = [
      _row('opening', 'bank', 10),
      _row('correction', 'bank', 20).copyWith(type: 'expense'),
      _row('after-trash', 'cash', 20),
      _row('after-transfer', 'savings', 20),
      _row('transfer', 'bank', 15).copyWith(
        type: 'transfer',
        toAccountId: const Value('savings'),
        toAmount: const Value(123),
      ),
    ];
    final trash = [_row('trashed-opening', 'cash', 5)];
    final changes = LedgerIntegrityUpgrade.classify(live, trash: trash, ownedIds: {});
    expect(changes, {
      'opening': SystemCategories.openingIncome,
      'correction': SystemCategories.unaccountedExpense,
      'after-trash': SystemCategories.unaccountedIncome,
      'after-transfer': SystemCategories.unaccountedIncome,
      'trashed-opening': SystemCategories.openingIncome,
    });
    final updated = LedgerIntegrityUpgrade.applyCategories(live, changes);
    expect(updated[0].copyWith(categoryId: const Value(null)), live[0]);
    expect(updated.last, live.last);
    LedgerIntegrityUpgrade.verifyBalances(live, updated);
    expect(() => LedgerIntegrityUpgrade.verifyBalances(live, updated.skip(1).toList()), throwsStateError);
    expect(
      LedgerIntegrityUpgrade.classify(
        updated,
        trash: LedgerIntegrityUpgrade.applyCategories(trash, changes),
        ownedIds: {},
      ),
      isEmpty,
    );
  });

  test('leaves ties and ambiguous rows alone and uses the earliest surviving row', () {
    final live = [
      _row('tie-a', 'tied', 10),
      _row('tie-b', 'tied', 10),
      _row('owned', 'owned', 20),
      _row('edited', 'edited', 20).copyWith(updatedAt: 21),
      _row('imported', 'imported', 20).copyWith(date: 19),
      _row('tagged', 'tagged', 20).copyWith(tags: 'tag'),
      _row('negative', 'negative', 20).copyWith(amount: -1),
      _row('manual', 'manual', 20).copyWith(categoryId: const Value('existing')),
      // The purged predecessor is unavailable to the classifier.
      _row('purged-predecessor', 'purged', 20),
    ];
    final expected = {'purged-predecessor': SystemCategories.openingIncome};
    expect(LedgerIntegrityUpgrade.classify(live, ownedIds: {'owned'}), expected);
    expect(LedgerIntegrityUpgrade.classify(live.reversed, ownedIds: {'owned'}), expected);
  });

  test('seeds only missing IDs and rejects a reserved-ID collision', () {
    const user = CategoryRow(
      id: 'user-unaccounted',
      name: 'Unaccounted',
      type: 'expense',
      sortOrder: 12,
      archived: 0,
    );
    final categories = LedgerIntegrityUpgrade.seedCategories([user]);
    expect(categories.first, user);
    expect(categories.skip(1).map((row) => row.id), SystemCategories.definitions.keys);
    expect(categories.skip(1).every(LedgerIntegrityUpgrade.isCanonicalCategory), isTrue);
    expect(LedgerIntegrityUpgrade.seedCategories(categories), categories);
    expect(
      () => LedgerIntegrityUpgrade.seedCategories([categories.last.copyWith(name: 'Changed')]),
      throwsStateError,
    );
  });
}
