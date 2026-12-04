import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/data/budget_read_surfaces.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/budgets/presentation/budgets_home_card.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import 'budget_monthly_detail_test.dart' as fx;

void main() {
  final today = LocalDate(2026, 11, 10);
  final ledger = fx.data([fx.expense('ordinary', '2026-11-10', 12000)]);
  test('valid Int64 extreme summary keeps exact percent and signed remaining; overflow is unavailable', () {
    BudgetSummary summary(int limit, int used) => BudgetSummary(
      budgetId: 'b',
      label: 'B',
      categoryId: null,
      kind: BudgetPeriodKind.monthly,
      basis: BudgetBasis.ledger,
      period: Period(LocalDate(2026, 11, 1), LocalDate(2026, 12, 1)),
      periodKey: '202611',
      limit: limit,
      carried: 0,
      used: used,
      status: BudgetStatus.ok,
      daysLeft: 1,
      alertsOn: false,
      firedThresholds: [],
    );
    const max = 9223372036854775807;
    expect(summary(max, max).percent, 100);
    expect(summary(max, max - 1).signedRemaining, 1);
    expect(summary(10000, 12000).signedRemaining, -2000);
    expect(summary(1, max).percent, isNull);
    expect(summary(max, -1).signedRemaining, isNull);
  });
  test('Home typed used/limit, attention opt-in, exact target and no monetary note text', () {
    final plan = const BudgetPlan.legacy('b').copyWith(alertsOn: true);
    final engine = fx.canonicalEngine(ledger);
    final card = BudgetsHomeCard.stateOf(
      engine.inputs.personal,
      today,
      records: BudgetRecords(plans: {'b': plan}),
    ) as HomeCardReady;
    expect((card.lines.first.value as HomeAmount).minor, 12000);
    final ratio = card.lines[1].value as HomeAmountRatio;
    expect((ratio.minor, ratio.ofMinor), (12000, 10000));
    expect(card.lines[1].note, contains('Monthly · Ledger'));
    expect(
      card.lines.every(
        (l) => !(l.note ?? '').contains('12000') && !(l.note ?? '').contains('10000'),
      ),
      isTrue,
    );
    expect(card.attention.single.id, 'budgets.over.b');
    expect(
      (card.attention.single.target as PushRoute).route,
      'budget/b/2026-11',
    );
    expect((card.attention.single.amount as HomeAmount).minor, 2000);
    final off = BudgetsHomeCard.stateOf(
      engine.inputs.personal,
      today,
      records: BudgetRecords.empty,
    ) as HomeCardReady;
    expect(off.attention, isEmpty);
  });
  test('no budgets keeps known spending and opens existing setup; unavailable is never zero', () {
    final report = fx.canonicalEngine(ledger.copyWith(budgets: [])).inputs.personal;
    final ready = BudgetsHomeCard.stateOf(
      report,
      today,
      records: BudgetRecords.empty,
    ) as HomeCardReady;
    expect(ready.lines.map((l) => l.label), [
      'My spending this month',
      'No budget yet',
    ]);
    expect((ready.open as PushRoute).route, 'budgetSetup');
    expect((ready.lines.first.value as HomeAmount).minor, 12000);
    expect(
      BudgetsHomeCard.stateOf(const PersonalUnavailable('Review data'), today),
      isA<HomeCardUnavailable>(),
    );
    expect(
      BudgetsHomeCard.stateOf(const PersonalLoading(), today),
      isA<HomeCardLoading>(),
    );
    final bad = BudgetsHomeCard.stateOf(
      fx.canonicalEngine(ledger).inputs.personal,
      today,
      recordsError: true,
    ) as HomeCardReady;
    expect(bad.lines.first.value, isA<HomeAmount>());
    expect(bad.lines[1].label, 'Budgets unavailable');
    expect(bad.attention, isEmpty);
  });
  test('mixed weekly/monthly bases have separate Total periods and no invented overall sum', () {
    const rows = [
      Budget(id: 'food', categoryId: 'food', amount: 10000, sortOrder: 0),
      Budget(id: 'travel', categoryId: 'travel', amount: 5000, sortOrder: 1),
    ];
    final e = fx.canonicalEngine(
      ledger.copyWith(budgets: rows),
      plans: {
        'food': const BudgetPlan.legacy('food').copyWith(kind: BudgetPeriodKind.weekly),
        'travel': const BudgetPlan.forNewBudget('travel').copyWith(monthStartDay: 14),
      },
    );
    final total = totalBudgetSummaries(e, YearMonth(2026, 11), today);
    expect(total.where((r) => r.isImpliedTotal), isEmpty);
    expect(total.where((r) => r.budgetId == 'food'), hasLength(6));
    expect(total.where((r) => r.budgetId == 'travel'), hasLength(2));
    expect(
      total.every(
        (r) => r.detailRoute.endsWith(
          r.kind == BudgetPeriodKind.weekly
              ? r.periodKey
              : '${r.periodKey.substring(0, 4)}-${r.periodKey.substring(4)}',
        ),
      ),
      isTrue,
    );
    final home = BudgetsHomeCard.stateOf(
      e.inputs.personal,
      today,
      records: BudgetRecords(plans: e.inputs.plans),
    ) as HomeCardReady;
    expect(home.lines.length, lessThanOrEqualTo(3));
    expect(home.lines.where((l) => l.label == 'Total Budget'), isEmpty);
  });
  test('compatible implied monthly total is the existing engine projection, not all ledger spending', () {
    const b = Budget(
      id: 'food',
      categoryId: 'food',
      amount: 10000,
      sortOrder: 0,
    );
    final e = fx.canonicalEngine(ledger.copyWith(budgets: [b]));
    final total = totalBudgetSummaries(e, YearMonth(2026, 11), today);
    expect(total.first.isImpliedTotal, isTrue);
    expect((total.first.limit, total.first.used), (10000, 12000));
    expect(
      total.first.used,
      e.monthlyDetail('total', YearMonth(2026, 11), today)!.summary.used,
    );
    final home = BudgetsHomeCard.stateOf(
      e.inputs.personal,
      today,
      records: BudgetRecords.empty,
    ) as HomeCardReady;
    expect(home.lines, hasLength(3));
  });
}
