// Independent expected results for deterministic synthetic ledgers.
// Run with TZ=Asia/Kolkata. This compares observable results, not the Dart implementation to itself.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/domain/budgets.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/domain/recurring_planner.dart';

List<Map<String, dynamic>> rows(Map<String, dynamic> c, String key) => (c[key] as List).cast<Map<String, dynamic>>();
String sortedBalances(Map<String, int> b) => (b.keys.toList()..sort()).map((k) => '$k=${b[k]}').join(',');

LedgerView view(Map<String, dynamic> c) {
  // Fixed labels and tree accompany the randomized state stored in ledger.json.
  const groups = [
    AccountGroup(id: 'cash', name: 'Cash', kind: GroupKind.cash, sortOrder: 0),
    AccountGroup(
      id: 'bank',
      name: 'Accounts',
      kind: GroupKind.bank,
      sortOrder: 1,
    ),
    AccountGroup(id: 'card', name: 'Card', kind: GroupKind.card, sortOrder: 2),
    AccountGroup(
      id: 'inv',
      name: 'Investments',
      kind: GroupKind.investment,
      sortOrder: 3,
    ),
    AccountGroup(
      id: 'sav',
      name: 'Savings',
      kind: GroupKind.savings,
      sortOrder: 4,
    ),
  ];
  const categories = [
    Category(
      id: 'food',
      name: 'Food',
      type: TxType.expense,
      parentId: null,
      sortOrder: 0,
      archived: false,
    ),
    Category(
      id: 'lunch',
      name: 'Lunch',
      type: TxType.expense,
      parentId: 'food',
      sortOrder: 0,
      archived: false,
    ),
    Category(
      id: 'dinner',
      name: 'Dinner',
      type: TxType.expense,
      parentId: 'food',
      sortOrder: 1,
      archived: true,
    ),
    Category(
      id: 'travel',
      name: 'Travel',
      type: TxType.expense,
      parentId: null,
      sortOrder: 1,
      archived: false,
    ),
    Category(
      id: 'salary',
      name: 'Salary',
      type: TxType.income,
      parentId: null,
      sortOrder: 0,
      archived: false,
    ),
    Category(
      id: 'bonus',
      name: 'Bonus',
      type: TxType.income,
      parentId: 'salary',
      sortOrder: 0,
      archived: false,
    ),
  ];
  final txs = [
    for (final t in rows(c, 'txs'))
      Tx(
        id: t['id'] as String,
        type: t['type'] as String,
        date: t['date'] as int,
        accountId: t['accountId'] as String,
        toAccountId: t['toAccountId'] as String?,
        amount: t['amount'] as int,
        toAmount: t['toAmount'] as int?,
        categoryId: t['categoryId'] as String?,
        note: t['note'] as String,
        splitId: t['splitId'] as String?,
        createdAt: 1,
        updatedAt: 1,
      ),
  ];
  return LedgerView(
    groups: groups,
    categories: categories,
    txs: txs,
    loaded: true,
    accounts: [
      for (final a in rows(c, 'accounts'))
        Account(
          id: a['id'] as String,
          name: a['name'] as String,
          groupId: a['groupId'] as String,
          currency: a['currency'] as String,
          hidden: a['hidden'] == 1,
          sortOrder: a['sortOrder'] as int,
          statementDay: a['statementDay'] as int?,
          paymentDay: a['paymentDay'] as int?,
          payFromAccountId: a['payFromAccountId'] as String?,
          transferAsExpense: a['transferAsExpense'] == 1,
          deleted: a['deleted'] == 1,
          includeInTotals: a['includeInTotals'] == 1,
        ),
    ],
    currencies: [
      const Currency(
        code: 'INR',
        name: 'Rupee',
        symbol: '₹',
        rate: 1,
        main: true,
      ),
      Currency(
        code: 'USD',
        name: 'Dollar',
        symbol: r'$',
        rate: double.parse(c['usdRate'] as String),
        main: false,
      ),
    ],
    recurring: [
      for (final r in rows(c, 'recurring'))
        Recurring(
          id: r['id'] as String,
          type: r['type'] as String,
          accountId: r['accountId'] as String,
          toAccountId: r['toAccountId'] as String?,
          amount: r['amount'] as int,
          categoryId: r['categoryId'] as String?,
          note: r['note'] as String,
          frequency: r['frequency'] as String,
          nextDate: r['nextDate'] as int,
          endDate: r['endDate'] as int?,
          active: r['active'] == 1,
          currency: r['currency'] as String?,
          tags: r['tags'] as String,
        ),
    ],
    budgets: [
      for (final b in rows(c, 'budgetRows'))
        Budget(
          id: b['id'] as String,
          categoryId: b['categoryId'] as String?,
          amount: b['amount'] as int,
          sortOrder: b['sortOrder'] as int,
          periods: b['periods'] as String,
        ),
    ],
    settings: const Settings().copyWith(
      monthStartDay: c['monthStartDay'] as int?,
      monthStartWeekend: c['monthStartWeekend'] as String?,
      weekStart: c['weekStart'] as int?,
      carryOver: c['carryOver'] == 1,
      cardDisplay: c['cardDisplay'] as String?,
      repeatTiming: c['repeatTiming'] as String?,
    ),
    balances: balances(txs),
  );
}

void main() {
  final golden = jsonDecode(
    File('test/golden/ledger.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final cases = rows(golden, 'ledgers');
  setUpAll(
    () => expect(
      DateTime(2026, 11, 5).timeZoneOffset,
      const Duration(hours: 5, minutes: 30),
      reason: 'Run with TZ=Asia/Kolkata',
    ),
  );

  test('200 randomized budget edit histories match reference results', () {
    for (final c in rows(golden, 'budgets')) {
      var b = Budget(
        id: 'b',
        categoryId: null,
        amount: c['amount'] as int,
        sortOrder: 0,
      );
      for (final op in (c['ops'] as String).split(';')) {
        final parts = op.split(':');
        final ym = YearMonth.parse(parts[1]);
        final amount = int.parse(parts[2]);
        b = parts[0] == 'm' ? b.withMonthAmount(ym, amount) : b.withDefaultAmount(amount, ym);
      }
      expect(b.amount, c['amount']);
      expect(b.periods, c['periods'], reason: c['ops'] as String?);
      expect(b.defaultAmount, c['default']);
      expect([
        for (var i = 0; i < 30; i++) b.amountFor(YearMonth(2025, 1).plusMonths(i)),
      ], c['months']);
    }
  });
  for (var i = 0; i < cases.length; i++) {
    final c = cases[i];
    group('synthetic reference ledger $i', () {
      late LedgerView s;
      setUp(() => s = view(c));
      test('balances, flows, groups and totals', () {
        expect(s.balances, {
          for (final b in rows(c, 'balances')) b['id']: b['v'],
        });
        expect(s.totals.assets, c['assets']);
        expect(s.totals.liabilities, c['liabilities']);
        for (final e in rows(c, 'flows')) {
          final t = s.txs.singleWhere((t) => t.id == e['id']);
          final f = s.flowOf(t), stat = s.flowOf(t, lump: false);
          expect(
            [f.income, f.expense, stat.income, stat.expense],
            [e['i'], e['e'], e['si'], e['se']],
            reason: t.id,
          );
          final g = s.statGroup(t), gs = s.statGroup(t, sub: true);
          expect('${g.$1}|${g.$2}', e['g']);
          expect('${gs.$1}|${gs.$2}', e['gs']);
          expect(s.categoryLabel(t.categoryId), e['label']);
        }
      });
      test('24 month summaries, budgets, carryover and upcoming entries', () {
        for (final e in rows(c, 'months')) {
          final ym = YearMonth.parse(e['ym'] as String);
          final m = s.monthSummary(ym);
          final p = monthPeriod(ym, s.settings);
          final sums = s.sums(s.inPeriod(p)), stats = s.statSums(s.inPeriod(p));
          expect(
            [
              m.comparedToLastMonth,
              m.cashAccountExpense,
              m.cardExpense,
              m.cardDeposits,
              m.transferOut,
              sums.$1,
              sums.$2,
              stats.$1,
              stats.$2,
              s.carryOverBefore(p),
            ],
            [
              e['cmp'],
              e['cash'],
              e['card'],
              e['cardIn'],
              e['out'],
              e['inc'],
              e['exp'],
              e['statInc'],
              e['statExp'],
              e['carry'],
            ],
            reason: '${e['ym']}',
          );
          expect([
            for (final b in s.budgetLines(ym))
              {
                'id': b.id,
                'label': b.label,
                'budget': b.budget,
                'used': b.used,
                'entries': b.entries.map((t) => t.id).join(','),
              },
          ], e['budget']);
          expect(
            s.upcomingIn(p, now: LocalDate(2025, 9, 15).startOfDayEpochMs).map((u) => '${u.r.id}@${u.date}').join(','),
            e['upcoming'],
          );
        }
      });
      test('credit card debt, cycle and payable match', () {
        for (final e in rows(c, 'cards')) {
          final st = s.cardStatus(
            s.accounts.singleWhere((a) => a.id == e['id']),
            LocalDate.parse(e['today'] as String),
          );
          expect(
            [st.owed, st.outstanding, st.payable],
            [e['owed'], e['outstanding'], e['payable']],
          );
          expect('${st.cycle.start}..${st.cycle.endExclusive}', e['cycle']);
          expect('${st.dueDate}', e['due']);
        }
      });
      test('note ordering, usual-entry suggestions and recurring amounts', () {
        expect(s.noteHistory.join('|'), c['noteHistory']);
        for (final e in rows(c, 'usual')) {
          final u = s.usualFor(e['q'] as String);
          expect(
            u == null ? null : '${u.type}|${u.accountId}|${u.toAccountId}|${u.categoryId}|${u.amount}',
            e['v'],
          );
        }
        for (final e in rows(c, 'recurringAmount')) {
          expect(
            s.recurringAmount(s.recurring.singleWhere((r) => r.id == e['id'])),
            e['v'],
          );
        }
      });
      test('dated balance snapshots and valuations', () {
        for (final e in rows(c, 'through')) {
          final date = LocalDate.parse(e['date'] as String);
          expect(sortedBalances(balancesThrough(s.txs, date)), e['bal']);
          final snap = balanceSnapshot(
            s.txs,
            s.accounts,
            date,
            LedgerReadiness.ready,
          );
          expect(switch (snap) {
            SnapshotReady() => 'ready',
            SnapshotInvalid(:final reason) => 'invalid:$reason',
            _ => 'pending',
          }, e['snapshot']);
          final v = snap is SnapshotReady ? aggregateBalances(snap.snapshot, s.accounts, s.currencies) : null;
          expect(switch (v) {
            ValuationComplete() => 'complete:${v.currency}:${v.assets}:${v.liabilities}',
            ValuationIncomplete() => 'incomplete',
            ValuationInvalid(:final reason) => 'invalid:$reason',
            null => 'none',
          }, e['valuation']);
        }
      });
      test('recurring catch-up rows and schedule updates', () {
        var nextId = 0;
        final data = OrbitData(
          groups: s.groups,
          accounts: s.accounts,
          categories: s.categories,
          txs: s.txs,
          recurring: s.recurring,
          currencies: s.currencies,
        );
        final plan = planDueRecurring(
          data,
          LocalDate(2026, 11, 6).startOfDayEpochMs - 1,
          DateTime(2026, 11, 5, 10).millisecondsSinceEpoch,
          idFactory: () => 'g${nextId++}',
        );
        final expected = rows(c, 'planTxs');
        expect(plan.transactions, hasLength(expected.length));
        for (var j = 0; j < expected.length; j++) {
          final t = plan.transactions[j], e = expected[j];
          expect(
            [
              t.id,
              t.type,
              t.date,
              t.accountId,
              t.toAccountId,
              t.amount,
              t.toAmount,
              t.currency,
              t.originalAmount,
              t.recurringId,
              t.tags,
            ],
            [
              e['id'],
              e['type'],
              e['date'],
              e['accountId'],
              e['toAccountId'],
              e['amount'],
              e['toAmount'],
              e['currency'],
              e['originalAmount'] == null ? null : double.parse(e['originalAmount'] as String),
              e['recurringId'],
              e['tags'],
            ],
          );
        }
        expect([
          for (final r in plan.schedules) {'id': r.id, 'nextDate': r.nextDate, 'active': r.active ? 1 : 0},
        ], c['planSchedules']);
      });
    });
  }
}
