// F3 PLAN §9 unit tests: the picker sequence and the field checks, without widgets.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/transactions/presentation/entry/entry_sequence.dart';
import 'package:orbit/features/transactions/presentation/entry/entry_validation.dart';
import 'package:orbit/shared/ledger/domain/entry_draft.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

EntryDraft _draft({
  String type = TxType.expense,
  String expr = '',
  String? account,
  String? to,
  String? category,
  Set<DraftField> fixed = const {},
}) => EntryDraft(
  generation: 0,
  type: type,
  whenMs: 0,
  txId: 't',
  recurringId: 'r',
  expr: expr,
  accountId: account,
  toAccountId: to,
  categoryId: category,
  fixed: fixed,
);

const _food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
const _old = Category(id: 'old', name: 'Old', type: TxType.expense, parentId: null, sortOrder: 1, archived: true);
const _salary = Category(id: 'pay', name: 'Pay', type: TxType.income, parentId: null, sortOrder: 0, archived: false);

Map<EntryField, String> _check(
  EntryDraft d, {
  int? amount = 100,
  String? feeExpr,
  String? feeCurrency,
  Tx? existing,
  bool requireCategory = true,
}) => validateEntry(
  type: d.type,
  accountId: d.accountId,
  toAccountId: d.toAccountId,
  categoryId: d.categoryId,
  amountMinor: amount,
  feeExpr: feeExpr,
  feeCurrency: feeCurrency,
  accountCurrency: 'EUR',
  categories: const [_food, _old, _salary],
  existing: existing,
  requireCategory: requireCategory,
);

void main() {
  group('firstEmptyPanel', () {
    for (final (name, draft, amountFirst, panel) in [
      ('plain new, account first', _draft(), false, EntryPanel.account),
      ('plain new, amount first', _draft(), true, EntryPanel.amount),
      ('account preset goes to category', _draft(account: 'a'), false, EntryPanel.category),
      ('account preset, amount first', _draft(account: 'a'), true, EntryPanel.amount),
      ('fixed account counts as filled', _draft(fixed: {DraftField.account}), false, EntryPanel.category),
      ('transfer asks for the destination', _draft(type: TxType.transfer, account: 'a'), false, EntryPanel.toAccount),
      ('only the amount is missing', _draft(account: 'a', category: 'food'), false, EntryPanel.amount),
      ('complete draft opens nothing', _draft(account: 'a', category: 'food', expr: '5'), true, EntryPanel.none),
    ]) {
      test(name, () => expect(firstEmptyPanel(draft, amountFirst: amountFirst), panel));
    }
  });

  test('afterAmount asks for what is still missing and never for Note', () {
    expect(afterAmount(_draft()), EntryPanel.category);
    expect(afterAmount(_draft(category: 'food')), EntryPanel.account);
    expect(afterAmount(_draft(category: 'food', account: 'a')), EntryPanel.none);
    expect(afterAmount(_draft(type: TxType.transfer)), EntryPanel.account);
    expect(afterAmount(_draft(type: TxType.transfer, account: 'a')), EntryPanel.toAccount);
    expect(afterAmount(_draft(type: TxType.transfer, account: 'a', to: 'b')), EntryPanel.none);
  });

  test('afterCategory and afterAccount follow "Input from amount"', () {
    expect(afterCategory(_draft(category: 'food'), fresh: true), EntryPanel.account);
    expect(afterCategory(_draft(account: 'a', category: 'food'), fresh: true), EntryPanel.amount);
    expect(afterCategory(_draft(account: 'a', category: 'food'), fresh: false), EntryPanel.none);
    expect(afterAccount(_draft(account: 'a'), from: true, fresh: true), EntryPanel.category);
    expect(afterAccount(_draft(account: 'a', category: 'food'), from: true, fresh: true), EntryPanel.amount);
    expect(afterAccount(_draft(account: 'a'), from: true, fresh: false), EntryPanel.none);
    expect(afterAccount(_draft(type: TxType.transfer, account: 'a'), from: true, fresh: false), EntryPanel.toAccount);
    expect(
      afterAccount(_draft(type: TxType.transfer, account: 'a', to: 'b'), from: false, fresh: true),
      EntryPanel.amount,
    );
  });

  group('validateEntry', () {
    test('a complete expense is valid', () => expect(_check(_draft(account: 'a', category: 'food')), isEmpty));

    test('every missing field has its message, in visual order', () {
      final errors = _check(_draft(), amount: null);
      expect(errors.keys, [EntryField.account, EntryField.category, EntryField.amount]);
      expect(errors[EntryField.account], EntryMessages.account);
      expect(errors[EntryField.amount], EntryMessages.amount);
    });

    test('the category message is F2 categoryIssue text', () {
      final d = _draft(account: 'a');
      expect(_check(d)[EntryField.category], categoryIssue(TxType.expense, null, const [_food]));
      expect(
        _check(_draft(account: 'a', category: 'old'))[EntryField.category],
        isNotNull,
        reason: 'archived',
      );
      expect(
        _check(_draft(account: 'a', category: 'pay'))[EntryField.category],
        isNotNull,
        reason: 'wrong type',
      );
    });

    test(
      'a bookmark may leave the category open',
      () => expect(_check(_draft(account: 'a'), requireCategory: false), isEmpty),
    );

    test('transfers need two different accounts and no category', () {
      expect(_check(_draft(type: TxType.transfer, account: 'a', to: 'b')), isEmpty);
      expect(_check(_draft(type: TxType.transfer, account: 'a', to: 'a')).keys, [EntryField.toAccount]);
      expect(_check(_draft(type: TxType.transfer, account: 'a'))[EntryField.toAccount], EntryMessages.toAccount);
    });

    test('a fee typed in another currency must be re-entered', () {
      final d = _draft(type: TxType.transfer, account: 'a', to: 'b');
      expect(_check(d, feeExpr: '5', feeCurrency: 'EUR'), isEmpty);
      expect(_check(d, feeExpr: '5', feeCurrency: 'INR')[EntryField.fee], 'Re-enter the fee in EUR, or remove it.');
      expect(
        _check(d, feeExpr: '', feeCurrency: 'INR'),
        isEmpty,
        reason: 'an empty fee is no fee',
      );
    });

    test(
      'zero is not an amount',
      () => expect(_check(_draft(account: 'a', category: 'food'), amount: 0).keys, [EntryField.amount]),
    );

    test('a saved entry keeps its system category and an old uncategorised entry stays valid', () {
      const system = Tx(
        id: 'x',
        type: TxType.expense,
        date: 0,
        accountId: 'a',
        categoryId: SystemCategories.unaccountedExpense,
        amount: 1,
        createdAt: 0,
        updatedAt: 0,
      );
      const systemCategory = Category(
        id: SystemCategories.unaccountedExpense,
        name: 'System',
        type: TxType.expense,
        parentId: null,
        sortOrder: 9,
        archived: false,
      );
      expect(
        validateEntry(
          type: TxType.expense,
          accountId: 'a',
          toAccountId: null,
          categoryId: system.categoryId,
          amountMinor: 1,
          feeExpr: null,
          feeCurrency: null,
          accountCurrency: 'EUR',
          categories: const [systemCategory],
          existing: system,
        ),
        isEmpty,
      );
      const legacy = Tx(
        id: 'y',
        type: TxType.expense,
        date: 0,
        accountId: 'a',
        amount: 1,
        createdAt: 0,
        updatedAt: 0,
      );
      expect(_check(_draft(account: 'a'), existing: legacy), isEmpty);
    });
  });
}
