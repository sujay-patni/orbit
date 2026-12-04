import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_engine.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

final today = LocalDate(2026, 11, 13);
final trip = Goal(
  id: 'trip',
  name: 'Trip',
  kind: Goal.planned,
  currency: 'INR',
  targetMinor: 60000,
  dueDate: '2026-12-20',
  nextContributionDate: '2026-11-13',
  createdAt: today.startOfDayEpochMs,
  updatedAt: 1,
);
const bank = Account(
  id: 'bank',
  name: 'Bank',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const card = Account(
  id: 'card',
  name: 'Card',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 2,
  paymentDay: 10,
);
Tx entry({
  String id = 'entry',
  String type = TxType.expense,
  int amount = 12000,
  String account = 'bank',
  int? date,
  String? category,
  String tags = '',
}) => Tx(
  id: id,
  type: type,
  amount: amount,
  accountId: account,
  date: date ?? today.startOfDayEpochMs,
  createdAt: 1,
  updatedAt: 1,
  categoryId: category,
  tags: tags,
);
GoalLink link({
  String id = 'link',
  String tx = 'entry',
  int amount = 5000,
  int hold = 0,
  String role = GoalLink.purchase,
  int cycle = 1,
}) => GoalLink(
  id: id,
  goalId: 'trip',
  cycle: cycle,
  txId: tx,
  amountMinor: amount,
  role: role,
  holdMinor: hold,
  holdAccountId: hold > 0 ? 'bank' : null,
  createdAt: 1,
  updatedAt: 1,
);
GoalsSnapshot snapshot({
  List<GoalLink> links = const [],
  List<Tx> entries = const [],
  bool useCard = false,
  Map<String, GoalOptions> options = const {},
}) => GoalsSnapshot(
  goals: [trip],
  allocations: const [
    GoalAllocation(goalId: 'trip', accountId: 'bank', amountMinor: 30000),
    GoalAllocation(goalId: 'trip', accountId: 'other', amountMinor: 10000),
  ],
  accounts: [
    bank,
    if (useCard) card,
    const Account(
      id: 'other',
      name: 'Other',
      groupId: 'g',
      currency: 'INR',
      hidden: false,
      sortOrder: 1,
    ),
  ],
  groups: const [
    AccountGroup(id: 'g', name: 'Bank', kind: GroupKind.bank, sortOrder: 0),
  ],
  balances: const {'bank': 100000, 'other': 100000},
  links: links,
  entries: entries,
  options: options,
);
void main() {
  test('same account first, then largest reservation; excess spend releases nothing extra', () {
    final tx = entry(account: 'other', amount: 50000);
    final p = GoalLinkEngine.defaultPlan(snapshot(), trip, tx, tx.amount);
    expect(p.sources, {'other': 10000, 'bank': 30000});
    GoalLinkEngine.validateLink(snapshot(), trip, tx, p, today);
  });
  test('default skips retained ineligible reservations and fresh validation refuses choosing them', () {
    final s = snapshot();
    final changed = GoalsSnapshot(
      goals: s.goals,
      allocations: s.allocations,
      accounts: [
        bank.copyWith(hidden: true),
        ...s.accounts.where((a) => a.id != bank.id),
      ],
      groups: s.groups,
      balances: s.balances,
    );
    final plan = GoalLinkEngine.defaultPlan(changed, trip, entry(), 12000);
    expect(plan.sources, {'other': 10000});
    GoalLinkEngine.validateLink(changed, trip, entry(), plan, today);
    expect(
      () => GoalLinkEngine.validateLink(
        changed,
        trip,
        entry(),
        const LinkPlan(
          role: GoalLink.purchase,
          amount: 12000,
          sources: {'bank': 1000},
        ),
        today,
      ),
      throwsA(isA<RuleViolation>()),
    );
  });
  test('card hold stays reserved, excluded from funded double counting', () {
    final s = snapshot(useCard: true, links: [link(hold: 5000)]);
    final p = GoalLinkEngine.progress(s, trip);
    expect(
      [p.reserved, p.spent, p.held, p.funded, p.toSetAside],
      [35000, 5000, 5000, 40000, 20000],
    );
    final plan = GoalLinkEngine.defaultPlan(
      s,
      trip,
      entry(account: 'card'),
      30000,
    );
    expect(plan.hold, 25000);
    expect(plan.sources, isEmpty);
    expect(
      () => GoalEngine.validateAllocations(trip, {
        'bank': 4999,
        'other': 10000,
      }, s),
      throwsA(isA<RuleViolation>()),
    );
  });
  test('partial links cannot exceed entry across goals or consume an existing hold', () {
    final s = snapshot(links: [link(amount: 5000, hold: 5000)]);
    expect(GoalLinkEngine.linkable(s, entry()), 7000);
    expect(
      () => GoalLinkEngine.validateLink(
        s,
        trip,
        entry(),
        const LinkPlan(role: GoalLink.purchase, amount: 7001),
        today,
      ),
      throwsA(isA<RuleViolation>()),
    );
    expect(
      () => GoalLinkEngine.validateLink(
        s,
        trip,
        entry(amount: 40000),
        const LinkPlan(
          role: GoalLink.purchase,
          amount: 30000,
          sources: {'bank': 26000},
        ),
        today,
      ),
      throwsA(isA<RuleViolation>()),
    );
  });
  test('income and negative expense refunds default to no re-reservation', () {
    final s = snapshot(links: [link(amount: 12000)]);
    for (final tx in [
      entry(id: 'refund', type: TxType.income),
      entry(id: 'refund', amount: -12000),
    ]) {
      final p = GoalLinkEngine.defaultPlan(s, trip, tx, 6000);
      expect(p.role, GoalLink.refund);
      expect(p.rereserve, 0);
      GoalLinkEngine.validateLink(s, trip, tx, p, today);
    }
    expect(
      () => GoalLinkEngine.validateLink(
        s,
        trip,
        entry(id: 'refund', type: TxType.income, amount: 13000),
        const LinkPlan(role: GoalLink.refund, amount: 13000),
        today,
      ),
      throwsA(isA<RuleViolation>()),
    );
  });
  test('refund re-reservation needs eligible account and free capacity', () {
    final s = snapshot(useCard: true, links: [link(amount: 12000)]);
    expect(
      () => GoalLinkEngine.validateLink(
        s,
        trip,
        entry(id: 'refund', type: TxType.income, account: 'card'),
        const LinkPlan(role: GoalLink.refund, amount: 1000, rereserve: 1000),
        today,
      ),
      throwsA(isA<RuleViolation>()),
    );
  });
  test('emergency withdrawals create refill gap with refill-by suggestion', () {
    final goal = trip.copyWith(kind: Goal.emergency, targetMinor: 50000);
    final s = snapshot(
      links: [link(role: GoalLink.withdrawal, amount: 10000)],
      options: const {'trip': GoalOptions(refillBy: '2026-12-13')},
    );
    final p = GoalLinkEngine.progress(s, goal);
    expect(p.funded, 40000);
    expect(p.toSetAside, 10000);
    expect(GoalLinkEngine.contribution(s, goal, today).monthly, 5000);
    expect(GoalLinkEngine.roleFor(goal, entry()), GoalLink.withdrawal);
  });
  test('only saved-date same-currency expenses and refunds are candidates', () {
    final s = snapshot(
      entries: [
        entry(),
        entry(id: 'future', date: today.plusDays(1).startOfDayEpochMs),
        entry(id: 'refund', amount: -500),
        entry(id: 'transfer', type: TxType.transfer),
      ],
    );
    expect(GoalLinkEngine.candidates(s, trip, today).map((t) => t.id), [
      'entry',
    ]);
    expect(
      GoalLinkEngine.candidates(s, trip, today, refunds: true).map((t) => t.id),
      ['refund'],
    );
    expect(
      GoalLinkEngine.linkableIssue(
        s,
        trip.copyWith(currency: 'USD'),
        entry(),
        today,
      ),
      isNotNull,
    );
    expect(
      GoalLinkEngine.linkableIssue(
        s,
        trip,
        entry(amount: -9223372036854775808),
        today,
      ),
      isNotNull,
    );
  });
  test('suggestions match category or tags inside date window, never link automatically', () {
    final s = snapshot(
      entries: [
        entry(category: 'travel'),
        entry(id: 'tagged', tags: 'holiday'),
        entry(id: 'plain'),
      ],
      options: const {
        'trip': GoalOptions(categoryIds: ['travel'], tagIds: ['holiday']),
      },
    );
    expect(GoalLinkEngine.suggestions(s, trip, today).map((t) => t.id), [
      'entry',
      'tagged',
    ]);
    expect(s.links, isEmpty);
  });
  test('repayment hint only uses transfer from backing account to card after purchase', () {
    final l = link(hold: 5000);
    final purchase = entry(account: 'other');
    Tx pay(String id, int amount, {int? date}) => entry(
      id: id,
      type: TxType.transfer,
      amount: amount,
      date: date,
    ).copyWith(toAccountId: 'other');
    expect(
      GoalLinkEngine.repaymentRecorded(
        snapshot(
          links: [l],
          entries: [purchase, pay('a', 2000), pay('b', 3000)],
        ),
        l,
      ),
      isTrue,
    );
    expect(
      GoalLinkEngine.repaymentRecorded(
        snapshot(
          links: [l],
          entries: [
            purchase,
            pay('old', 5000, date: today.minusDays(1).startOfDayEpochMs),
          ],
        ),
        l,
      ),
      isFalse,
    );
  });
  test('overflow in combined linked amounts is refused', () {
    expect(
      () => GoalLinkEngine.linkedFrom(
        snapshot(
          links: [
            link(amount: 9223372036854775807),
            link(id: 'two', amount: 1),
          ],
        ),
        'entry',
      ),
      throwsA(isA<OverflowError>()),
    );
  });
}
