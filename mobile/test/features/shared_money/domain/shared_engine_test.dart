// Ported from app/src/test/java/app/orbit/shared/SharedEngineTest.kt.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const maxLong = 9223372036854775807;

void main() {
  const bank = Account(id: 'bank', name: 'Test bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
  const person = SharedParty(id: 'friend', name: 'Test friend', kind: PartyKind.person);
  const org = SharedParty(id: 'org', name: 'Test employer', kind: PartyKind.organisation);
  Tx tx({String id = 'expense', int amount = 300000, String type = TxType.expense, int date = 10}) =>
      Tx(id: id, type: type, date: date, accountId: bank.id, amount: amount, createdAt: date, updatedAt: date);
  SharedSnapshot bill() => const SharedSnapshot(
    parties: [person],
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
      SharedDebt(id: 'debt', itemId: 'bill', partyId: 'friend', direction: DebtDirection.receive, principal: 200000),
    ],
  );
  SharedSnapshot claim() => const SharedSnapshot(
    parties: [org],
    items: [
      SharedItem(
        id: 'claim',
        title: 'Travel',
        kind: SharedKind.claim,
        date: 10,
        currency: 'INR',
        total: 250000,
        ownShare: 50000,
        sourceTxId: 'expense',
      ),
    ],
    debts: [
      SharedDebt(id: 'debt', itemId: 'claim', partyId: 'org', direction: DebtDirection.receive, principal: 200000),
    ],
  );
  void valid(SharedSnapshot s, List<Tx> txs) => SharedEngine.validate(s, txs, [bank]);
  void rejects(void Function() block) => expect(block, throwsA(isA<RuleViolation>()));
  SharedSettlement receipt(String party) => SharedSettlement(
    id: 'p',
    txId: 'receipt',
    partyId: party,
    direction: DebtDirection.receive,
    currency: 'INR',
    date: 20,
  );

  test('equal split retains every minor unit, including large totals', () {
    expect(SharedEngine.equalShares(101, 3), [34, 34, 33]);
    expect(SharedEngine.equalShares(maxLong, 3).fold(0, addExact), maxLong);
    rejects(() => SharedEngine.equalShares(1, 2));
  });

  test('self-paid bill separates own share without changing the actual payment', () {
    final s = bill();
    final actual = [tx()];
    valid(s, actual);
    expect(SharedEngine.outstanding(s).single.recoverable, 200000);
    expect(SharedEngine.personalProjection(s, actual).amountByTxId['expense'], 100000);
    expect(actual.single.amount, 300000);
  });

  test('other payer creates a payable and a report expense without a ledger row', () {
    final s = bill().copyWith(
      items: const [
        SharedItem(
          id: 'bill',
          title: 'Dinner',
          kind: SharedKind.bill,
          date: 10,
          currency: 'INR',
          total: 300000,
          ownShare: 100000,
          payerPartyId: 'friend',
        ),
      ],
      debts: const [
        SharedDebt(id: 'debt', itemId: 'bill', partyId: 'friend', direction: DebtDirection.pay, principal: 100000),
      ],
    );
    valid(s, []);
    expect(SharedEngine.outstanding(s).single.direction, DebtDirection.pay);
    expect(SharedEngine.personalProjection(s, []).extraExpenses.single.amount, 100000);
    expect(SharedEngine.personalProjection(s, []).amountByTxId, isEmpty);
  });

  test('partial settlement preserves unallocated income and historical debt', () {
    final s = bill().copyWith(
      settlements: [receipt(person.id)],
      applications: const [
        SharedApplication(id: 'a', settlementId: 'p', debtId: 'debt', amount: 60000),
      ],
    );
    final ts = [tx(), tx(id: 'receipt', amount: 70000, type: TxType.income, date: 20)];
    valid(s, ts);
    expect(SharedEngine.outstanding(s).single.recoverable, 140000);
    expect(SharedEngine.outstanding(s, through: 19).single.recoverable, 200000);
    expect(SharedEngine.personalProjection(s, ts).amountByTxId['receipt'], 10000);
  });

  test('one receipt can settle several items, but not twice its capacity', () {
    final first = bill();
    const secondItem = SharedItem(
      id: 'bill2',
      title: 'Dinner',
      kind: SharedKind.bill,
      date: 10,
      currency: 'INR',
      total: 300000,
      ownShare: 100000,
      sourceTxId: 'expense2',
    );
    const secondDebt = SharedDebt(
      id: 'debt2',
      itemId: 'bill2',
      partyId: 'friend',
      direction: DebtDirection.receive,
      principal: 200000,
    );
    final s = first.copyWith(
      items: [...first.items, secondItem],
      debts: [...first.debts, secondDebt],
      settlements: [receipt(person.id)],
      applications: const [
        SharedApplication(id: 'a', settlementId: 'p', debtId: 'debt', amount: 60000),
        SharedApplication(id: 'b', settlementId: 'p', debtId: 'debt2', amount: 80000),
      ],
    );
    final ts = [tx(), tx(id: 'expense2'), tx(id: 'receipt', amount: 150000, type: TxType.income, date: 20)];
    valid(s, ts);
    expect(SharedEngine.personalProjection(s, ts).amountByTxId['receipt'], 10000);
    rejects(() => valid(s, ts.map((t) => t.id == 'receipt' ? t.copyWith(amount: 130000) : t).toList()));
  });

  test('claim status alone does not recognise money', () {
    final s = claim().copyWith(items: claim().items.map((i) => i.copyWith(claimStatus: ClaimStatus.approved)).toList());
    valid(s, [tx(amount: 250000)]);
    expect(SharedEngine.outstanding(s).single.pending, 200000);
    expect(SharedEngine.outstanding(s).single.recoverable, 0);
    expect(SharedEngine.personalProjection(s, [tx(amount: 250000)]).extraExpenses, isEmpty);
  });

  test('claim recognition, receipt and next-month write-off stay dated', () {
    final s = claim().copyWith(
      adjustments: const [
        SharedAdjustment(id: 'r', debtId: 'debt', date: 15, kind: AdjustmentKind.recognise, amount: 200000),
        SharedAdjustment(id: 'w', debtId: 'debt', date: 40, kind: AdjustmentKind.writeOff, amount: 80000),
      ],
      settlements: [receipt(org.id)],
      applications: const [SharedApplication(id: 'a', settlementId: 'p', debtId: 'debt', amount: 120000)],
    );
    final ts = [tx(amount: 250000), tx(id: 'receipt', amount: 120000, type: TxType.income, date: 20)];
    valid(s, ts);
    expect(SharedEngine.outstanding(s, through: 30).single.recoverable, 80000);
    expect(SharedEngine.outstanding(s).single.recoverable, 0);
    final events = SharedEngine.personalProjection(s, ts).extraExpenses;
    expect(events.map((e) => e.amount), [-200000, 80000]);
    expect(events.map((e) => e.date), [15, 40]);
  });

  test('future recognition cannot retroactively fund an earlier repayment', () {
    final s = claim().copyWith(
      adjustments: const [
        SharedAdjustment(id: 'r', debtId: 'debt', date: 30, kind: AdjustmentKind.recognise, amount: 200000),
      ],
      settlements: [receipt(org.id)],
      applications: const [SharedApplication(id: 'a', settlementId: 'p', debtId: 'debt', amount: 100)],
    );
    rejects(() => valid(s, [tx(amount: 250000), tx(id: 'receipt', amount: 100, type: TxType.income, date: 20)]));
  });

  test('a reversal cannot erase money already settled', () {
    final s = claim().copyWith(
      adjustments: const [
        SharedAdjustment(id: 'r', debtId: 'debt', date: 15, kind: AdjustmentKind.recognise, amount: 200000),
        SharedAdjustment(
          id: 'rev',
          debtId: 'debt',
          date: 30,
          kind: AdjustmentKind.reverseRecognition,
          amount: 200000,
          reversesId: 'r',
        ),
      ],
      settlements: [receipt(org.id)],
      applications: const [SharedApplication(id: 'a', settlementId: 'p', debtId: 'debt', amount: 100)],
    );
    rejects(() => valid(s, [tx(amount: 250000), tx(id: 'receipt', amount: 100, type: TxType.income, date: 20)]));
  });

  test('source change, duplicate attachment and foreign account are rejected', () {
    rejects(() => valid(bill(), [tx(amount: 299999)]));
    rejects(
      () => valid(bill().copyWith(items: [...bill().items, bill().items.single.copyWith()._withId('other')]), [tx()]),
    );
    rejects(() => SharedEngine.validate(bill(), [tx()], [bank.copyWith(currency: 'USD')]));
    rejects(() => SharedEngine.validate(bill(), [tx()], [bank], unavailableTxIds: {'expense'}));
  });

  test('total overflow cannot wrap into valid shares', () {
    final s = bill().copyWith(
      items: bill().items.map((i) => i.copyWith(total: maxLong, ownShare: maxLong)).toList(),
    );
    expect(() => valid(s, [tx(amount: maxLong)]), throwsA(isA<OverflowError>()));
  });

  test('reversing a write-off at the same timestamp is deterministic', () {
    final s = bill().copyWith(
      adjustments: const [
        SharedAdjustment(id: 'w', debtId: 'debt', date: 20, kind: AdjustmentKind.writeOff, amount: 100),
        SharedAdjustment(
          id: 'reverse',
          debtId: 'debt',
          date: 20,
          kind: AdjustmentKind.reverseWriteOff,
          amount: 100,
          reversesId: 'w',
        ),
      ],
    );
    valid(s, [tx()]);
    expect(SharedEngine.outstanding(s).single.recoverable, 200000);
  });
}

extension on SharedItem {
  SharedItem _withId(String id) => SharedItem(
    id: id,
    title: title,
    kind: kind,
    date: date,
    currency: currency,
    total: total,
    ownShare: ownShare,
    payerPartyId: payerPartyId,
    sourceTxId: sourceTxId,
    categoryId: categoryId,
    claimStatus: claimStatus,
    dueDate: dueDate,
    note: note,
    tagId: tagId,
    sourceCreatedHere: sourceCreatedHere,
  );
}
