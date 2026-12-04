// Ported from SharedEntryGuardTest.kt. Synthetic 3,000 dinner; own share 1,000; friend owes 2,000.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/shared_money/domain/shared_entry_guard.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

void main() {
  const bank = Account(
    id: 'bank',
    name: 'Test bank',
    groupId: 'g',
    currency: 'INR',
    hidden: false,
    sortOrder: 0,
  );
  const dinner = Tx(
    id: 'expense',
    type: TxType.expense,
    date: 10,
    accountId: 'bank',
    amount: 300000,
    createdAt: 10,
    updatedAt: 10,
  );
  const other = Tx(
    id: 'other',
    type: TxType.expense,
    date: 20,
    accountId: 'bank',
    amount: 5000,
    createdAt: 20,
    updatedAt: 20,
  );
  const ledger = OrbitData(
    groups: [
      AccountGroup(id: 'g', name: 'Bank', kind: GroupKind.bank, sortOrder: 0),
    ],
    accounts: [bank],
    categories: [],
    txs: [dinner, other],
    recurring: [],
    currencies: [
      Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true),
    ],
  );
  const shared = SharedSnapshot(
    parties: [
      SharedParty(id: 'friend', name: 'Test friend', kind: PartyKind.person),
    ],
    items: [
      SharedItem(
        id: 'bill',
        title: 'Dinner',
        kind: SharedKind.bill,
        date: 10,
        currency: 'INR',
        total: 300000,
        ownShare: 100000,
        sourceTxId: 'expense',
      ),
    ],
    debts: [
      SharedDebt(
        id: 'debt',
        itemId: 'bill',
        partyId: 'friend',
        direction: DebtDirection.receive,
        principal: 200000,
      ),
    ],
  );
  var reads = 0;
  setUp(() => reads = 0);
  Future<OrbitData> read() async {
    reads++;
    return ledger;
  }

  Future<String?> issue(SharedSnapshot s, EntryWriteRequest r) => SharedEntryGuard.issue(s, r, read);
  test('unlinked entries save without reading the ledger', () async {
    expect(await issue(shared, SingleEntry(other.copyWith(amount: 1))), isNull);
    expect(
      await issue(
        const SharedSnapshot(),
        SingleEntry(dinner.copyWith(amount: 1)),
      ),
      isNull,
    );
    expect(reads, 0);
  });
  test(
    'linked note edit is allowed',
    () async => expect(
      await issue(
        shared,
        SingleEntry(dinner.copyWith(note: 'Birthday dinner')),
      ),
      isNull,
    ),
  );
  test('amount and account changes breaking the split are refused', () async {
    expect(
      await issue(shared, SingleEntry(dinner.copyWith(amount: 250000))),
      SharedEntryGuard.message,
    );
    expect(
      await issue(shared, SingleEntry(dinner.copyWith(accountId: 'gone'))),
      SharedEntryGuard.message,
    );
  });
  test(
    'linked entry cannot turn into instalments',
    () async => expect(
      await issue(shared, const InstallmentEntry(dinner, 3)),
      SharedEntryGuard.message,
    ),
  );
  test('linked trash is refused while ordinary trash is allowed', () {
    expect(
      SharedEntryGuard.trashIssue(shared, ['other', 'expense']),
      SharedEntryGuard.deleteMessage,
    );
    expect(SharedEntryGuard.trashIssue(shared, ['other']), isNull);
  });
  test('bulk edit reads only when linked rows are touched', () async {
    expect(
      await SharedEntryGuard.bulkIssue(shared, [
        other.copyWith(categoryId: 'x'),
      ], read),
      isNull,
    );
    expect(reads, 0);
    expect(
      await SharedEntryGuard.bulkIssue(shared, [
        dinner.copyWith(note: 'kept'),
      ], read),
      isNull,
    );
    expect(
      await SharedEntryGuard.bulkIssue(shared, [
        dinner.copyWith(categoryId: 'x'),
        other,
      ], read),
      SharedEntryGuard.message,
    );
  });
  test('linked account can rename but cannot change currency', () async {
    expect(
      await SharedEntryGuard.accountIssue(shared, [
        bank.copyWith(name: 'Renamed'),
      ], read),
      isNull,
    );
    expect(
      await SharedEntryGuard.accountIssue(shared, [
        bank.copyWith(currency: 'USD'),
      ], read),
      SharedEntryGuard.accountMessage,
    );
  });
  test('categories and tags used by shared bills are retained', () {
    final tagged = shared.copyWith(
      items: [shared.items.single.copyWith(tagId: 'trip')],
    );
    expect(
      SharedEntryGuard.tagIssue(tagged, 'trip'),
      SharedEntryGuard.tagMessage,
    );
    expect(SharedEntryGuard.tagIssue(tagged, 'other'), isNull);
    expect(SharedEntryGuard.usesCategory(shared, 'food'), isFalse);
    expect(
      SharedEntryGuard.usesCategory(
        shared.copyWith(
          items: [shared.items.single.copyWith(categoryId: 'food')],
        ),
        'food',
      ),
      isTrue,
    );
  });
}
