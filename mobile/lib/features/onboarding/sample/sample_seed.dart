import 'package:orbit/features/onboarding/domain/setup_presets.dart';
import 'package:orbit/features/onboarding/sample/sample_launcher.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const sampleBankId = 'sample-bank', sampleBrokerId = 'sample-broker';

/// The sample's Shared accounts, one per default (0.6 F4 PLAN §18.12): Splitkaro holds the sample bills.
const sampleSharedId = 'sample-shared', sampleSplitwiseId = 'sample-splitwise', sampleBorrowId = 'sample-borrow';
const _cash = 'sample-cash', _card = 'sample-card', _unaccounted = 'sample-unaccounted';

/// All data is synthetic. Stable IDs and the launch day's calendar date make repeatable fixtures.
OrbitData sampleLedger(SampleProfile profile) {
  final currency = profile.currency;
  final today = profile.today;
  final categories = <Category>[];
  void addCategories(String type, CategoryTree tree) {
    for (final (name, children) in tree) {
      final id = '$type:$name';
      categories.add(
        Category(id: id, name: name, type: type, parentId: null, sortOrder: categories.length, archived: false),
      );
      for (final child in children) {
        categories.add(
          Category(
            id: '$id:$child',
            name: child,
            type: type,
            parentId: id,
            sortOrder: categories.length,
            archived: false,
          ),
        );
      }
    }
  }

  addCategories(TxType.expense, starterExpense);
  addCategories(TxType.income, starterIncome);
  // Only the five account types Orbit offers (§18.12): Accounts, Cash, Cards, Investments, Shared. "Unaccounted"
  // is an ordinary account in Accounts.
  final rows = [
    (sampleBankId, 'Everyday account', GroupKind.bank),
    (_unaccounted, 'Unaccounted', GroupKind.bank),
    (_cash, 'Cash', GroupKind.cash),
    (_card, 'Credit card', GroupKind.card),
    (sampleBrokerId, 'Investment account', GroupKind.investment),
    (sampleSplitwiseId, 'Splitwise', GroupKind.shared),
    (sampleSharedId, 'Splitkaro', GroupKind.shared),
    (sampleBorrowId, 'Borrow', GroupKind.shared),
  ];
  final kinds = <String>{for (final (_, _, kind) in rows) kind}.toList();
  final entries = <Tx>[];
  void record(
    String id,
    String type,
    String account,
    int days,
    int amount,
    String note, {
    String? category,
    String? to,
  }) {
    final at = today.minusDays(days).startOfDayEpochMs;
    entries.add(
      Tx(
        id: id,
        type: type,
        date: at,
        accountId: account,
        amount: amount,
        categoryId: category,
        toAccountId: to,
        note: note,
        createdAt: at,
        updatedAt: at,
      ),
    );
  }

  for (var month = 0; month < 3; month++) {
    final offset = month * 30;
    record(
      'sample-pay-$month',
      TxType.income,
      sampleBankId,
      offset + 25,
      270000,
      'Monthly pay',
      category: 'income:Salary',
    );
    record(
      'sample-rent-$month',
      TxType.expense,
      sampleBankId,
      offset + 24,
      92000,
      'Rent',
      category: 'expense:Home:Rent',
    );
    record('sample-cash-$month', TxType.transfer, sampleBankId, offset + 22, 12000, 'Cash withdrawal', to: _cash);
    record(
      'sample-food-$month',
      TxType.expense,
      _cash,
      offset + 20,
      5600 + month * 400,
      'Market groceries',
      category: 'expense:Food:Groceries',
    );
    record(
      'sample-transit-$month',
      TxType.expense,
      _card,
      offset + 13,
      4200,
      'Transit pass',
      category: 'expense:Transport',
    );
    record('sample-card-$month', TxType.transfer, sampleBankId, offset + 9, 4200, 'Card payment', to: _card);
    record(
      'sample-outing-$month',
      TxType.expense,
      _cash,
      offset + 3,
      1400,
      'Community event',
      category: 'expense:Entertainment',
    );
  }
  return OrbitData(
    groups: [
      for (final (i, kind) in kinds.indexed)
        AccountGroup(id: 'sample-group-$kind', name: GroupKind.labelOf(kind), kind: kind, sortOrder: i),
    ],
    accounts: [
      for (final (i, (id, name, kind)) in rows.indexed)
        Account(
          id: id,
          name: name,
          groupId: 'sample-group-$kind',
          currency: currency.code,
          hidden: false,
          sortOrder: i,
          statementDay: kind == GroupKind.card ? 15 : null,
          paymentDay: kind == GroupKind.card ? 28 : null,
        ),
    ],
    categories: categories,
    txs: entries,
    recurring: const [],
    currencies: [Currency(code: currency.code, name: currency.name, symbol: currency.symbol, rate: 1, main: true)],
    budgets: const [Budget(id: 'sample-budget', categoryId: 'expense:Food', amount: 25000, sortOrder: 0)],
  );
}
