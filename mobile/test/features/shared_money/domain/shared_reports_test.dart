// Ported from SharedReportsTest.kt, synthetic records only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/shared_summary.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../report_test_inputs.dart';

void main() {
  int date(String day) => LocalDate.parse(day).startOfDayEpochMs;
  const bank = Account(
    id: 'bank',
    name: 'Synthetic bank',
    groupId: 'g',
    currency: 'INR',
    hidden: false,
    sortOrder: 0,
  );
  const card = Account(
    id: 'card',
    name: 'Synthetic card',
    groupId: 'cards',
    currency: 'INR',
    hidden: false,
    sortOrder: 1,
    paymentDay: 5,
  );
  const rates = [
    Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true),
  ];
  const friend = SharedParty(
    id: 'p',
    name: 'Synthetic friend',
    kind: PartyKind.person,
  );
  Tx tx(
    String id,
    String type,
    String account,
    int amount,
    String day, [
    String? to,
  ]) => Tx(
    id: id,
    type: type,
    date: date(day),
    accountId: account,
    toAccountId: to,
    amount: amount,
    createdAt: 1,
    updatedAt: 1,
  );
  OrbitData ledger(LedgerView s) => OrbitData(
    groups: s.groups,
    accounts: s.accounts,
    categories: s.categories,
    txs: s.txs,
    recurring: s.recurring,
    currencies: s.currencies,
    tags: s.tags,
    budgets: s.budgets,
    bookmarks: s.bookmarks,
    memos: s.memos,
  );
  SharedReady load(LedgerView s, SharedSnapshot shared) => SharedReady(shared, 0, {}, ledger(s));
  PersonalReport report(LedgerView s, SharedSnapshot shared) => personalWithEmptyOwners(s, load(s, shared));
  SharedSnapshot otherPaid([String currency = 'INR']) => SharedSnapshot(
    parties: [friend],
    items: [
      SharedItem(
        id: 'i',
        title: 'Dinner',
        kind: SharedKind.bill,
        date: date('2026-10-05'),
        currency: currency,
        total: 300000,
        ownShare: 100000,
        payerPartyId: 'p',
      ),
    ],
    debts: [
      const SharedDebt(
        id: 'd',
        itemId: 'i',
        partyId: 'p',
        direction: DebtDirection.pay,
        principal: 100000,
      ),
    ],
  );
  test(
    'personal card spending counts own share once in both display modes',
    () {
      final purchase = tx('buy', TxType.expense, 'card', 300000, '2026-10-05');
      final payment = tx(
        'pay',
        TxType.transfer,
        'bank',
        300000,
        '2026-11-05',
        'card',
      );
      final receipt = tx(
        'receipt',
        TxType.income,
        'bank',
        200000,
        '2026-11-02',
      );
      final shared = SharedSnapshot(
        parties: [friend],
        items: [
          SharedItem(
            id: 'i',
            title: 'Dinner',
            kind: SharedKind.bill,
            date: purchase.date,
            currency: 'INR',
            total: 300000,
            ownShare: 100000,
            sourceTxId: purchase.id,
          ),
        ],
        debts: [
          const SharedDebt(
            id: 'd',
            itemId: 'i',
            partyId: 'p',
            direction: DebtDirection.receive,
            principal: 200000,
          ),
        ],
        settlements: [
          SharedSettlement(
            id: 's',
            txId: receipt.id,
            partyId: 'p',
            direction: DebtDirection.receive,
            currency: 'INR',
            date: receipt.date,
          ),
        ],
        applications: [
          const SharedApplication(
            id: 'a',
            settlementId: 's',
            debtId: 'd',
            amount: 200000,
          ),
        ],
      );
      for (final mode in [Settings.cardAtTime, Settings.cardLumpSum]) {
        final s = LedgerView(
          accounts: [bank, card],
          txs: [purchase, payment, receipt],
          currencies: rates,
          settings: const Settings().copyWith(cardDisplay: mode),
          budgets: [
            const Budget(
              id: 'b',
              categoryId: null,
              amount: 400000,
              sortOrder: 0,
            ),
          ],
          loaded: true,
        );
        final r = report(s, shared) as PersonalReady;
        final oct = monthPeriod(YearMonth(2026, 10), s.settings), nov = monthPeriod(YearMonth(2026, 11), s.settings);
        expect(
          SharedReports.sums(r.entries.where((e) => oct.containsEpoch(e.date))).expense,
          100000,
        );
        expect(
          SharedReports.sums(r.entries.where((e) => nov.containsEpoch(e.date))),
          Flow.none,
        );
        expect(
          s.budgetLines(YearMonth(2026, 10)).single.used,
          mode == Settings.cardAtTime ? 300000 : 0,
        );
        expect(
          s.budgetLines(YearMonth(2026, 11)).single.used,
          mode == Settings.cardAtTime ? 0 : 300000,
        );
      }
    },
  );
  test('other payer produces a typed expense without a fabricated account', () {
    final s = LedgerView(accounts: [bank], currencies: rates, loaded: true);
    final r = report(s, otherPaid()) as PersonalReady;
    expect(SharedReports.sums(r.entries).expense, 100000);
    expect(r.entries.single.itemId, 'i');
    expect(r.entries.single.sourceTxId, isNull);
    expect(s.accounts, [bank]);
    expect(s.txs, isEmpty);
  });
  test('missing FX never yields a partial spending or net-worth total', () {
    final s = LedgerView(accounts: [bank], currencies: rates, loaded: true);
    expect(report(s, otherPaid('USD')), isA<PersonalUnavailable>());
    expect(
      SharedReports.valuation(
        [],
        [bank],
        rates,
        otherPaid('USD'),
        LocalDate(2026, 10, 30),
        LedgerReadiness.ready,
      ),
      isA<ValuationIncomplete>(),
    );
  });
  test('external payable follows its date and readiness', () {
    expect(
      SharedReports.valuation(
        [],
        [bank],
        rates,
        otherPaid(),
        LocalDate(2026, 10, 30),
        LedgerReadiness.loading,
      ),
      isNull,
    );
    int net(int day) => (SharedReports.valuation(
      [],
      [bank],
      rates,
      otherPaid(),
      LocalDate(2026, 10, day),
      LedgerReadiness.ready,
    ) as ValuationComplete).net;
    expect(net(4), 0);
    expect(net(5), -100000);
  });
  test('claim recognition obeys historical cutoff and account inclusion', () {
    const org = SharedParty(
      id: 'p',
      name: 'Synthetic friend',
      kind: PartyKind.organisation,
    );
    final expense = tx('e', TxType.expense, 'bank', 250000, '2026-10-05');
    final shared = SharedSnapshot(
      parties: [org],
      items: [
        SharedItem(
          id: 'i',
          title: 'Work travel',
          kind: SharedKind.claim,
          date: expense.date,
          currency: 'INR',
          total: 250000,
          ownShare: 50000,
          sourceTxId: expense.id,
        ),
      ],
      debts: [
        const SharedDebt(
          id: 'd',
          itemId: 'i',
          partyId: 'p',
          direction: DebtDirection.receive,
          principal: 200000,
        ),
      ],
      adjustments: [
        SharedAdjustment(
          id: 'r',
          debtId: 'd',
          date: date('2026-10-10'),
          kind: AdjustmentKind.recognise,
          amount: 200000,
        ),
      ],
    );
    int net(int day, [List<Account> accounts = const [bank]]) => (SharedReports.valuation(
      [expense],
      accounts,
      rates,
      shared,
      LocalDate(2026, 10, day),
      LedgerReadiness.ready,
    ) as ValuationComplete).net;
    expect(net(5), -250000);
    expect(net(10), -50000);
    expect(net(10, [bank.copyWith(includeInTotals: false)]), 0);
  });
  test('changed actual ledger invalidates a stale personal projection', () {
    final old = LedgerView(accounts: [bank], currencies: rates, loaded: true);
    final changed = LedgerView(
      accounts: [bank],
      currencies: rates,
      txs: [tx('new', TxType.income, 'bank', 100, '2026-10-06')],
      loaded: true,
    );
    expect(
      personalWithEmptyOwners(changed, load(old, otherPaid())),
      isA<PersonalUnavailable>(),
    );
  });
  test('summary keeps directions, currencies and unknown states separate', () {
    final s = LedgerView(accounts: [bank], currencies: rates, loaded: true);
    final ready = load(s, otherPaid());
    final day = LocalDate(2026, 10, 30);
    expect(
      SharedSummary.from(ready, day, LedgerReadiness.catchingUp),
      isA<SummaryLoading>(),
    );
    expect(
      (SharedSummary.from(
        ready,
        day,
        LedgerReadiness.ready,
      ) as SummaryReady).currencies,
      [const SharedCurrencySummary('INR', 0, 100000, 0)],
    );
    expect(
      SharedSummary.from(
        const SharedInvalid('damaged'),
        day,
        LedgerReadiness.ready,
      ),
      isA<SummaryUnavailable>(),
    );
  });
}
