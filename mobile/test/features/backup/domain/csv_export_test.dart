import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/backup/domain/csv_export.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

void main() {
  test('header, oldest first, quoting, subcategory split, two-decimal amounts', () {
    const accounts = [
      Account(id: 'a', name: 'Synthetic "main"', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0),
      Account(id: 'b', name: 'Savings', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 1),
    ];
    const categories = [
      Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false),
      Category(id: 'cafe', name: 'Café', type: TxType.expense, parentId: 'food', sortOrder: 1, archived: false),
    ];
    final d1 = DateTime(2026, 11, 5, 9, 7).millisecondsSinceEpoch,
        d2 = DateTime(2026, 11, 6, 18, 30).millisecondsSinceEpoch;
    final newestFirst = [
      Tx(
        id: '2',
        type: TxType.transfer,
        date: d2,
        accountId: 'a',
        toAccountId: 'b',
        amount: 100000,
        createdAt: 0,
        updatedAt: 0,
      ),
      Tx(
        id: '1',
        type: TxType.expense,
        date: d1,
        accountId: 'a',
        amount: 1205,
        categoryId: 'cafe',
        note: 'line\nbreak, "x"',
        createdAt: 0,
        updatedAt: 0,
      ),
    ];
    expect(
      transactionsCsv(newestFirst, accounts, categories),
      'Date,Type,Account,To account,Category,Subcategory,Note,Description,Amount,Currency\n'
      '"2026-11-05 09:07","expense","Synthetic ""main""","","Food","Café","line\nbreak, ""x""","","12.05","INR"\n'
      '"2026-11-06 18:30","transfer","Synthetic ""main""","Savings","","","","","1000.00","INR"\n',
    );
  });
}
