// Ported from app/src/androidTest/java/app/orbit/search/TransactionQueryTest.kt (codec cases move to P3).
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';

void main() {
  const accounts = [
    Account(id: 'bank', name: 'Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0),
    Account(id: 'usd', name: 'Dollars', groupId: 'g', currency: 'USD', hidden: false, sortOrder: 1),
    Account(id: 'old', name: 'Old account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2, deleted: true),
  ];
  const categories = [
    Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false),
    Category(id: 'lunch', name: 'Lunch', type: TxType.expense, parentId: 'food', sortOrder: 1, archived: true),
  ];
  const currencies = [
    Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1.0, main: true),
    Currency(code: 'USD', name: 'Dollar', symbol: r'$', rate: 80.0, main: false),
  ];
  const tags = [Tag(id: 't1', name: 'Work', sortOrder: 0), Tag(id: 't10', name: 'Other', sortOrder: 1)];
  QueryContext context({List<Account> a = accounts, List<Currency> c = currencies}) =>
      QueryContext(accounts: a, categories: categories, tags: tags, currencies: c, mainCurrency: 'INR');
  final day = LocalDate(2026, 10, 29);
  Tx tx(
    String id, {
    String account = 'bank',
    String type = TxType.expense,
    int amount = 100,
    String? category = 'lunch',
    String? to,
  }) => Tx(
    id: id,
    type: type,
    date: day.startOfDayEpochMs,
    accountId: account,
    toAccountId: to,
    amount: amount,
    categoryId: category,
    note: 'Lunch',
    tags: 't10',
    createdAt: 0,
    updatedAt: 0,
  );
  List<String> ids(TransactionQuery q, List<Tx> rows, [QueryContext? ctx]) {
    final r = TransactionQueryEvaluator.evaluate(q, rows, ctx ?? context());
    expect(r.issues, isEmpty);
    return r.rows.map((t) => t.id).toList();
  }

  test('legacy OR and search AND remain different', () {
    final rows = [
      tx('category', account: 'usd'),
      tx('account', category: null),
      tx('both'),
      tx('neither', account: 'usd', category: null),
    ];
    const q = TransactionQuery(accounts: {'bank'}, categories: {'food'});
    expect(ids(q, rows), ['both']);
    expect(ids(q.copyWith(selectionMode: SelectionMode.anyAccountOrCategory), rows), ['category', 'account', 'both']);
    expect(ids(const TransactionQuery(), rows), rows.map((t) => t.id).toList());
  });

  test('transfers match either account but not category, and use the source amount', () {
    final t = tx(
      'transfer',
      account: 'usd',
      type: TxType.transfer,
      amount: 100,
      category: null,
      to: 'bank',
    ).copyWith(toAmount: 123456);
    expect(ids(const TransactionQuery(accounts: {'bank'}), [t]), ['transfer']);
    expect(ids(const TransactionQuery(categories: {'food'}), [t]), isEmpty);
    expect(ids(const TransactionQuery(amount: AmountRange(currency: 'INR', minimum: 8000, maximum: 8000)), [t]), [
      'transfer',
    ]);
    expect(
      ids(const TransactionQuery(amount: AmountRange(currency: 'INR', minimum: 123456, maximum: 123456)), [t]),
      isEmpty,
    );
  });

  test('signed refund, zero and type are independent', () {
    final rows = [
      tx('refund', amount: -500),
      tx('zero', amount: 0),
      tx('expense', amount: 500),
      tx('reversed-income', type: TxType.income, amount: -500),
    ];
    expect(
      ids(
        const TransactionQuery(
          types: {TxType.expense},
          amount: AmountRange(currency: 'INR', minimum: -500, maximum: 0),
        ),
        rows,
      ),
      ['refund', 'zero'],
    );
  });

  test('parent, child and archived history', () {
    expect(ids(const TransactionQuery(categories: {'food'}), [tx('child')]), ['child']);
    expect(ids(const TransactionQuery(categories: {'lunch'}), [tx('child')]), ['child']);
    expect(ids(const TransactionQuery(accounts: {'old'}), [tx('old', account: 'old')]), ['old']);
    expect(ids(const TransactionQuery(categories: {'lunch'}), [tx('parent', category: 'food')]), isEmpty);
  });

  test('tag ids are exact and text fields remain searchable', () {
    expect(ids(const TransactionQuery(tags: {'t1'}), [tx('a')]), isEmpty);
    expect(ids(const TransactionQuery(text: '  WORK  '), [tx('a').copyWith(tags: 't1')]), ['a']);
    expect(ids(const TransactionQuery(text: 'food/lunch'), [tx('a')]), ['a']);
  });

  test('dates are inclusive and reverse bounds are rejected', () {
    expect(ids(TransactionQuery(start: day, end: day), [tx('a')]), ['a']);
    expect(ids(TransactionQuery(start: day.plusDays(1)), [tx('a')]), isEmpty);
    expect(
      TransactionQueryEvaluator.evaluate(TransactionQuery(start: day.plusDays(1), end: day), [
        tx('a'),
      ], context()).issues,
      isNotEmpty,
    );
  });

  test('a missing reference never broadens an OR query', () {
    final result = TransactionQueryEvaluator.evaluate(
      const TransactionQuery(
        accounts: {'missing'},
        categories: {'food'},
        selectionMode: SelectionMode.anyAccountOrCategory,
      ),
      [tx('a')],
      context(),
    );
    expect(result.rows, isEmpty);
    expect(result.issues, isNotEmpty);
  });

  test('bad rates block amount search, and renamed metadata refreshes text', () {
    final ctx = context(c: currencies.where((c) => c.code != 'USD').toList());
    final result = TransactionQueryEvaluator.evaluate(
      const TransactionQuery(amount: AmountRange(currency: 'INR', minimum: 0)),
      [tx('a', account: 'usd')],
      ctx,
    );
    expect(result.rows, isEmpty);
    expect(result.issues, isNotEmpty);
    final renamed = context(a: accounts.map((a) => a.copyWith(name: 'Renamed')).toList());
    expect(
      TransactionQueryEvaluator.evaluate(const TransactionQuery(text: 'renamed'), [tx('a')], renamed).rows.length,
      1,
    );
  });

  test('query totals use exact rows without mutating balances', () {
    final rows = [tx('refund', amount: -500), tx('expense', amount: 1000)];
    final s = LedgerView(accounts: accounts, categories: categories, currencies: currencies, txs: rows);
    final before = balances(rows);
    final hits = TransactionQueryEvaluator.evaluate(
      const TransactionQuery(amount: AmountRange(currency: 'INR', minimum: -500, maximum: 0)),
      rows,
      context(),
    ).rows;
    expect(s.sums(hits), (0, -500));
    expect(balances(rows), before);
    expect(rows.length, 2);
  });

  test('strict money parser accepts zero, negatives and valid grouping', () {
    expect(QueryInput.minorUnits('0').value, 0);
    expect(QueryInput.minorUnits('-1,234.50').value, -123450);
    expect(QueryInput.minorUnits('1,23,456.78').value, 12345678);
    for (final invalid in ['1.234', '1..2', '1e3', 'NaN', '12,34', '+1', '92233720368547758.08']) {
      expect(QueryInput.minorUnits(invalid).error, isNotNull, reason: invalid);
    }
    expect(QueryInput.amount('2', '1', 'INR').$2, isNotEmpty);
    expect(QueryInput.amount('', '', 'INR').$1, isNull);
  });

  test('conversion rejects missing, invalid and overflow rates', () {
    expect(CurrentQueryConversion(currencies).convert(100, 'MISSING', 'INR'), isNull);
    expect(
      CurrentQueryConversion([
        currencies[0],
        const Currency(code: 'USD', name: 'Dollar', symbol: r'$', rate: double.nan, main: false),
      ]).convert(100, 'USD', 'INR'),
      isNull,
    );
    expect(CurrentQueryConversion(currencies).convert(9223372036854775807, 'USD', 'INR'), isNull);
  });
}
