import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_summary.dart';
import 'package:orbit/features/goals/presentation/goals_home_card.dart';
import 'package:orbit/features/home/domain/home_summary.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

final day = LocalDate(2026, 11, 16);
Goal goal(String id, {String currency = 'INR', String kind = Goal.planned}) => Goal(
  id: id,
  name: 'Synthetic $id',
  kind: kind,
  currency: currency,
  targetMinor: 10000,
  dueDate: '2026-12-16',
  nextContributionDate: '2026-11-16',
  createdAt: 1,
  updatedAt: 1,
);
const bank = Account(
  id: 'bank',
  name: 'Private account',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const spare = Account(
  id: 'spare',
  name: 'Spare',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 1,
);
const card = Account(
  id: 'card',
  name: 'Card',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 2,
  paymentDay: 20,
);
Tx tx(
  String id,
  int amount, {
  String type = TxType.expense,
  LocalDate? date,
  String account = 'bank',
  String? to,
}) => Tx(
  id: id,
  type: type,
  date: (date ?? day).startOfDayEpochMs,
  accountId: account,
  toAccountId: to,
  amount: amount,
  createdAt: 1,
  updatedAt: 1,
);
GoalLink link(
  String id, {
  String goalId = 'a',
  String entry = 'buy',
  int amount = 2000,
  int hold = 0,
  String role = GoalLink.purchase,
  int cycle = 1,
}) => GoalLink(
  id: id,
  goalId: goalId,
  txId: entry,
  amountMinor: amount,
  role: role,
  cycle: cycle,
  holdMinor: hold,
  holdAccountId: hold > 0 ? 'bank' : null,
  createdAt: day.startOfDayEpochMs,
  updatedAt: day.startOfDayEpochMs,
);
GoalEvent event(String id, String kind, int amount, LocalDate date) => GoalEvent(
  id: id,
  goalId: 'a',
  accountId: 'bank',
  cycle: 1,
  kind: kind,
  deltaMinor: amount,
  timestamp: date.startOfDayEpochMs,
  snapshotJson: jsonEncode({
    'id': 'a',
    'currency': 'INR',
    'kind': Goal.planned,
    'cycle': 1,
  }),
);
GoalsSnapshot fixture({
  List<Goal>? goals,
  List<GoalLink> links = const [],
  List<Tx> entries = const [],
  List<GoalEvent> events = const [],
  List<GoalAllocation>? allocations,
  Map<String, int>? balances,
  Map<String, GoalOptions> options = const {},
}) => GoalsSnapshot(
  loaded: true,
  goals: goals ?? [goal('a')],
  allocations: allocations ?? const [GoalAllocation(goalId: 'a', accountId: 'bank', amountMinor: 6000)],
  links: links,
  entries: entries,
  events: events,
  accounts: const [bank, spare, card],
  groups: const [
    AccountGroup(id: 'g', name: 'Bank', kind: GroupKind.bank, sortOrder: 0),
  ],
  balances: balances ?? const {'bank': 10000, 'spare': 100000, 'card': -2000},
  options: options,
);
void main() {
  test('canonical progress holds and emergency refill, immutable outputs', () {
    final s = fixture(
      goals: [goal('a', kind: Goal.emergency)],
      links: [link('l', hold: 2000, role: GoalLink.withdrawal)],
      entries: [tx('buy', 2000, account: 'card')],
    );
    final value = (GoalSummaries.current(s, day) as GoalsReady<GoalsOverview>).value;
    final row = value.goals.single;
    expect(
      [
        row.progress.reserved,
        row.progress.spent,
        row.progress.held,
        row.totalReserved,
        row.refillGap,
      ],
      [4000, 2000, 2000, 6000, 6000],
    );
    expect(value.currencies['INR']!.reserved, 6000);
    expect(value.goals.clear, throwsUnsupportedError);
    expect(value.currencies.clear, throwsUnsupportedError);
    expect(() => row.progress.shortAccounts.add('x'), throwsUnsupportedError);
  });
  test('shared deficit once per account and spare cash never offsets it', () {
    final s = fixture(
      goals: [goal('a'), goal('b')],
      allocations: const [
        GoalAllocation(goalId: 'a', accountId: 'bank', amountMinor: 6000),
        GoalAllocation(goalId: 'b', accountId: 'bank', amountMinor: 4000),
      ],
      balances: const {'bank': 5000, 'spare': 100000},
    );
    final v = (GoalSummaries.current(s, day) as GoalsReady<GoalsOverview>).value;
    expect(v.shortfalls.single.minor, 5000);
    expect(v.shortfalls.single.goalIds, {'a', 'b'});
    expect(v.currencies['INR']!.shortfall, 5000);
    expect(
      v.goals.every((g) => g.progress.shortAccounts.contains('bank')),
      true,
    );
    final old = homeCash(s, 'INR'), wrapped = GoalsHomeCard.cashOf(s, 'INR');
    expect(
      [
        wrapped.total,
        wrapped.reserved,
        wrapped.unreserved,
        wrapped.shortfall,
        wrapped.shortAccounts,
      ],
      [
        old.total,
        old.reserved,
        old.unreserved,
        old.shortfall,
        old.shortAccounts,
      ],
    );
  });
  test('period entry-date attribution separate from history booking, no double use count', () {
    final earlier = day.minusDays(10);
    final s = fixture(
      links: [
        link('buy-link'),
        link(
          'refund-link',
          entry: 'refund',
          amount: 500,
          role: GoalLink.refund,
        ),
      ],
      entries: [
        tx('buy', 2000, date: earlier),
        tx('refund', 500, type: TxType.income, date: earlier),
      ],
      events: [
        event('reserve', 'reserve', 6000, day),
        event('use', 'use', -2000, day),
        event('release', 'release', -1000, day),
        event('rereserve', 'rereserve', 500, day),
      ],
    );
    final past = (GoalSummaries.period(
      s,
      earlier,
      earlier,
      asOf: day,
    ) as GoalsReady<GoalPeriodOverview>).value;
    expect(
      [
        past.goals.single.totals.used,
        past.goals.single.totals.refunded,
        past.goals.single.totals.contributed,
      ],
      [2000, 500, 0],
    );
    expect(past.paidFromGoal, {'buy': 2000, 'refund': -500});
    expect(past.links.first.bookedAt, day.startOfDayEpochMs);
    expect(
      past.goals.single.progressAtEnd,
      isA<GoalsUnavailable<GoalSummary>>(),
    );
    final booked = (GoalSummaries.period(
      s,
      day,
      day,
      asOf: day,
    ) as GoalsReady<GoalPeriodOverview>).value.goals.single;
    expect(
      [
        booked.totals.contributed,
        booked.totals.used,
        booked.totals.released,
        booked.totals.rereserved,
      ],
      [6000, 0, 1000, 500],
    );
    expect(booked.progressAtEnd, isA<GoalsReady<GoalSummary>>());
    expect(past.paidFromGoal.clear, throwsUnsupportedError);
    expect(past.links.clear, throwsUnsupportedError);
  });
  test('loading, missing provenance, corrupted history, future range, checked overflow never zero success', () {
    expect(
      GoalSummaries.current(const GoalsSnapshot(), day),
      isA<GoalsLoading<GoalsOverview>>(),
    );
    expect(
      GoalSummaries.current(const GoalsSnapshot(error: 'raw SQL'), day),
      isA<GoalsUnavailable<GoalsOverview>>(),
    );
    expect(
      GoalSummaries.current(fixture(links: [link('l')]), day),
      isA<GoalsUnavailable<GoalsOverview>>(),
    );
    expect(
      GoalSummaries.period(fixture(), day, day.plusDays(1), asOf: day),
      isA<GoalsUnavailable<GoalPeriodOverview>>(),
    );
    expect(
      GoalSummaries.period(
        fixture(events: [event('bad', 'reserve', -2, day)]),
        day,
        day,
        asOf: day,
      ),
      isA<GoalsUnavailable<GoalPeriodOverview>>(),
    );
    final huge = fixture(
      goals: [goal('a'), goal('b')],
      allocations: const [
        GoalAllocation(
          goalId: 'a',
          accountId: 'bank',
          amountMinor: 9223372036854775807,
        ),
        GoalAllocation(goalId: 'b', accountId: 'spare', amountMinor: 1),
      ],
    );
    expect(
      GoalSummaries.current(huge, day),
      isA<GoalsUnavailable<GoalsOverview>>(),
    );
    expect(
      GoalSummaries.current(fixture(balances: const {}), day),
      isA<GoalsUnavailable<GoalsOverview>>(),
    );
  });
  test('structured card states, holds count as reserved, stable attention and cash delegation', () {
    expect(
      GoalsHomeCard.stateOf(const GoalsSnapshot(), day),
      isA<HomeCardLoading>(),
    );
    expect(
      GoalsHomeCard.stateOf(const GoalsSnapshot(loaded: true), day),
      isA<HomeCardNotSetUp>(),
    );
    final s = fixture(
      goals: [goal('a', kind: Goal.sinking).copyWith(dueDate: '2026-11-01')],
      links: [link('held', hold: 2000)],
      entries: [
        tx('buy', 2000, account: 'card'),
        tx('pay', 2000, type: TxType.transfer, to: 'card'),
      ],
      balances: const {'bank': 1000, 'spare': 100000},
    );
    final card = GoalsHomeCard.stateOf(s, day) as HomeCardReady;
    expect((card.lines.first.value as HomeAmount).minor, 6000);
    expect(card.lines.length, lessThanOrEqualTo(3));
    expect(
      card.attention.map((a) => a.id),
      containsAll(['goals.short.bank', 'goals.hold.held', 'goals.renew.a']),
    );
    expect(
      card.attention.map((a) => a.text).join(),
      isNot(contains('Private account')),
    );
    expect((card.attention.first.target as PushRoute).route, 'goals');
    expect(GoalsHomeCard.source.id, 'goals');
    expect((GoalsHomeCard.source.open as PushRoute).route, 'goals');
  });
  test('multiple currencies separate and reserved lines take priority', () {
    final goals = [
      for (final c in ['INR', 'USD', 'EUR', 'GBP']) goal(c, currency: c),
    ];
    final s = GoalsSnapshot(loaded: true, goals: goals);
    final card = GoalsHomeCard.stateOf(s, day) as HomeCardReady;
    expect(card.lines.length, 3);
    expect(card.lines.every((l) => l.label == 'Reserved'), true);
    expect(card.lines.map((l) => (l.value as HomeAmount).currency).toSet(), {
      'EUR',
      'GBP',
      'INR',
    });
    expect(card.coverage, isNotNull);
  });
}
