import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/presentation/budget_screens.dart';
import 'package:orbit/shared/ledger/domain/budgets.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../../more/more_test_host.dart';

const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const group = AccountGroup(
  id: 'g',
  name: 'Cash group',
  kind: GroupKind.cash,
  sortOrder: 0,
);
const food = Category(
  id: 'food',
  name: 'Food',
  type: TxType.expense,
  parentId: null,
  sortOrder: 0,
  archived: false,
);
const cafe = Category(
  id: 'cafe',
  name: 'Café',
  type: TxType.expense,
  parentId: 'food',
  sortOrder: 1,
  archived: false,
);
const travel = Category(
  id: 'travel',
  name: 'Travel',
  type: TxType.expense,
  parentId: null,
  sortOrder: 2,
  archived: false,
);
const totalBudget = Budget(
  id: 'all',
  categoryId: null,
  amount: 10000,
  sortOrder: 7,
);
const foodBudget = Budget(
  id: 'food-budget',
  categoryId: 'food',
  amount: 10000,
  sortOrder: 1,
);
const monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
String label(YearMonth month) => '${monthNames[month.month - 1]} ${month.year}';
Tx tx(
  String id,
  String category,
  int amount,
  int day, {
  String type = TxType.expense,
  int month = 11,
}) {
  final date = DateTime(2026, month, day, 12).millisecondsSinceEpoch;
  return Tx(
    id: id,
    type: type,
    date: date,
    accountId: 'cash',
    categoryId: category,
    amount: amount,
    note: id,
    createdAt: date,
    updatedAt: date,
  );
}

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());
  final currentMonth = monthOf(LocalDate.today(), const Settings());

  Future<void> amount(
    WidgetTester t,
    String value, {
    bool submitKeyboard = false,
  }) async {
    await t.enterText(find.byType(TextField), value);
    await t.pump();
    if (submitKeyboard) {
      await t.testTextInput.receiveAction(TextInputAction.done);
    } else {
      await t.tap(find.text('OK'));
    }
    await host.settle(t);
  }

  testWidgets(
    'empty Budgets keeps explanation, Add, tabs and hidden-amount Back',
    (t) async {
      await host.boot(t, route: 'budgets', hidden: true);
      expect(find.text('Budget Setting'), findsOneWidget);
      expect(
        find.text('See progress here or from Total in Money.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Add budget'), findsOneWidget);
      expect(find.text('No budgets yet'), findsOneWidget);
      expect(find.text('Add budget'), findsOneWidget);
      expect(find.text('Money'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      expect(find.byTooltip('Show amounts'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'Budgets orders total first and displays configured current-month amount, masked when hidden',
    (t) async {
      final b = foodBudget.copyWith(periods: '${currentMonth.key}:20000');
      await host.boot(
        t,
        route: 'budgets',
        hidden: true,
        categories: [food],
        budgets: [b, totalBudget],
      );
      expect(
        t.getTopLeft(find.byKey(const ValueKey('all'))).dy,
        lessThan(t.getTopLeft(find.byKey(const ValueKey('food-budget'))).dy),
      );
      expect(find.text(' · All'), findsOneWidget);
      expect(find.text('••••'), findsNWidgets(2));
      await t.tap(find.byKey(const ValueKey('food-budget')));
      await host.settle(t);
      expect(host.nav.current, 'budgetEdit/food-budget');
      expect(find.text('Amounts are visible while editing.'), findsOneWidget);
      expect(find.text('₹200.00'), findsWidgets);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(find.text('••••'), findsNWidgets(2));
      await host.close(t);
    },
  );

  testWidgets(
    'Add Budget offers untaken live expense roots and writes an original-period row with rounded amount',
    (t) async {
      const archived = Category(
        id: 'old',
        name: 'Archived',
        type: TxType.expense,
        parentId: null,
        sortOrder: 3,
        archived: true,
      );
      const income = Category(
        id: 'salary',
        name: 'Salary',
        type: TxType.income,
        parentId: null,
        sortOrder: 4,
        archived: false,
      );
      await host.boot(
        t,
        route: 'budgets',
        categories: [food, cafe, travel, archived, income],
        budgets: [foodBudget],
      );
      await t.tap(find.byTooltip('Add budget'));
      await host.settle(t);
      await t.tap(find.byType(TextFormField));
      await host.settle(t);
      expect(find.text('Travel'), findsOneWidget);
      expect(find.text('Café'), findsNothing);
      expect(find.text('Archived'), findsNothing);
      expect(find.text('Salary'), findsNothing);
      await t.tap(find.text('Travel'));
      await host.settle(t);
      await t.enterText(find.byType(TextField).last, '1.005');
      await t.tap(find.text('Save'));
      await host.settle(t);
      final added = host.store.state.budgets.firstWhere(
        (b) => b.categoryId == 'travel',
      );
      expect(added.amount, 101);
      expect(added.periods, '');
      expect(added.sortOrder, 2);
      expect(
        (await t.runAsync(host.store.dao.snapshot))!.budgets,
        contains(added),
      );
      await host.close(t);
    },
  );

  testWidgets(
    'Add Budget Cancel and invalid Save close without creating a row',
    (t) async {
      await host.boot(t, route: 'budgets');
      await t.tap(find.byTooltip('Add budget'));
      await host.settle(t);
      await t.enterText(find.byType(TextField).last, '10');
      await t.tap(find.text('Cancel'));
      await host.settle(t);
      expect(host.store.state.budgets, isEmpty);
      await t.tap(find.byTooltip('Add budget'));
      await host.settle(t);
      await t.enterText(find.byType(TextField).last, '0');
      await t.tap(find.text('Save'));
      await host.settle(t);
      expect(find.text('Add Budget'), findsNothing);
      expect(host.store.state.budgets, isEmpty);
      await host.close(t);
    },
  );

  testWidgets(
    'Budget editor default edit validates without dismissing and applies from next month only',
    (t) async {
      await host.boot(
        t,
        route: 'budgetEdit/all',
        budgets: [totalBudget],
        hidden: true,
      );
      expect(find.text('Amounts are visible while editing.'), findsOneWidget);
      await t.tap(find.text('Default Budget'));
      await host.settle(t);
      for (final invalid in ['0', '-1', 'bad']) {
        await amount(t, invalid);
        expect(find.byType(TextField), findsOneWidget);
        expect(host.store.state.budgets.single.periods, '');
      }
      await amount(t, '250', submitKeyboard: true);
      final saved = host.store.state.budgets.single;
      expect(saved.amountFor(currentMonth), 10000);
      expect(saved.amountFor(currentMonth.plusMonths(1)), 25000);
      expect(saved.periods, '${currentMonth.plusMonths(1).key}:25000');
      expect(saved.defaultAmount, 25000);
      await host.close(t);
    },
  );

  testWidgets(
    'Budget editor year arrows, month-only edit and Cancel preserve later explicit rows',
    (t) async {
      final december = YearMonth(currentMonth.year, 12);
      final nextJanuary = december.plusMonths(1);
      await host.boot(
        t,
        route: 'budgetEdit/all',
        budgets: [totalBudget.copyWith(periods: '${nextJanuary.key}:777')],
      );
      await t.tap(find.bySemanticsLabel('Next'));
      await host.settle(t);
      expect(find.text('${currentMonth.year + 1}'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Previous'));
      await host.settle(t);
      await t.tap(find.text(label(december)));
      await host.settle(t);
      await t.enterText(find.byType(TextField), '300');
      await t.tap(find.text('CANCEL'));
      await host.settle(t);
      expect(host.store.state.budgets.single.amountFor(december), 10000);
      await t.tap(find.text(label(december)));
      await host.settle(t);
      await amount(t, '123.45');
      final saved = host.store.state.budgets.single;
      expect(saved.amountFor(december), 12345);
      expect(saved.amountFor(nextJanuary), 777);
      expect(saved.periods, '${december.key}:12345,${nextJanuary.key}:777');
      await host.close(t);
    },
  );

  testWidgets(
    'Budget delete Cancel preserves it; confirmation deletes and returns once; missing editor returns',
    (t) async {
      await host.boot(t, route: 'budgetEdit/all', budgets: [totalBudget]);
      await t.tap(find.byTooltip('Delete budget'));
      await host.settle(t);
      expect(find.text('Are you sure you want to delete?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await host.settle(t);
      expect(host.store.state.budgets, hasLength(1));
      await t.tap(find.byTooltip('Delete budget'));
      await host.settle(t);
      await t.tap(find.text('Delete'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      expect(host.store.state.budgets, isEmpty);
      unawaited(host.nav.push<void>('budgetEdit/missing'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      await host.close(t);
    },
  );

  testWidgets(
    'Budget detail empty state masks summary and chart; explicit pencil opens locally revealed editor',
    (t) async {
      await host.boot(
        t,
        route: 'budget/food-budget/2026-11',
        hidden: true,
        categories: [food],
        budgets: [foodBudget],
      );
      await host.settle(t);
      expect(find.text('No data available.'), findsOneWidget);
      expect(find.text('Amounts hidden'), findsOneWidget);
      expect(find.text('••••'), findsNWidgets(3));
      await t.tap(find.byTooltip('Edit budget'));
      await host.settle(t);
      expect(host.nav.current, 'budgetEdit/food-budget');
      expect(find.text('Amounts are visible while editing.'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(find.text('Amounts hidden'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'Budget detail includes subcategory expense rows in descending days and opens the M2 transaction editor',
    (t) async {
      await host.boot(
        t,
        route: 'budget/food-budget/2026-11',
        accounts: [cash],
        groups: [group],
        categories: [food, cafe, travel],
        budgets: [foodBudget],
        txs: [
          tx('Coffee', 'cafe', 2000, 5),
          tx('Groceries', 'food', 3000, 2),
          tx('Taxi', 'travel', 4000, 5),
          tx('Income', 'food', 9999, 5, type: TxType.income),
          tx('Old', 'food', 9999, 30, month: 10),
        ],
      );
      await host.settle(t);
      expect(
        t.widgetList<SummaryCell>(find.byType(SummaryCell)).map((s) => s.value),
        ['₹100.00', '₹50.00', '₹50.00'],
      );
      final chart = t.widget<LineChart>(find.byType(LineChart));
      expect(chart.points.map((p) => p.$2), List.filled(12, 10000));
      expect(chart.hollow, 10);
      expect(chart.showValues, isFalse);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('Coffee')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('Taxi')), findsNothing);
      expect(find.byKey(const ValueKey('Income')), findsNothing);
      await t.tap(find.byKey(const ValueKey('Coffee')));
      await host.settle(t);
      expect(host.nav.current, 'edit/Coffee');
      host.nav.key.currentState!.pop();
      await host.settle(t);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('Groceries')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(
        t.widgetList<DayHeader>(find.byType(DayHeader)).map((h) => h.day.day),
        [5, 2],
      );
      await host.close(t);
    },
  );

  testWidgets(
    'implied total combines category budgets and pencil opens Budget Setting; month arrows update the chart selection',
    (t) async {
      await host.boot(
        t,
        route: 'budget/total/2026-11',
        accounts: [cash],
        groups: [group],
        categories: [food, travel],
        budgets: [
          foodBudget,
          const Budget(
            id: 'travel-budget',
            categoryId: 'travel',
            amount: 5000,
            sortOrder: 2,
          ),
        ],
        txs: [tx('Food', 'food', 5000, 2), tx('Travel', 'travel', 4000, 5)],
      );
      await host.settle(t);
      expect(
        t.widgetList<SummaryCell>(find.byType(SummaryCell)).map((s) => s.value),
        ['₹150.00', '₹90.00', '₹60.00'],
      );
      await t.tap(find.bySemanticsLabel('Next'));
      await host.settle(t);
      expect(find.text('Dec 2026'), findsOneWidget);
      expect(t.widget<LineChart>(find.byType(LineChart)).hollow, 11);
      expect(
        t.widgetList<SummaryCell>(find.byType(SummaryCell)).map((s) => s.value),
        ['₹150.00', '₹0.00', '₹150.00'],
      );
      await t.tap(find.byTooltip('Edit budget'));
      await host.settle(t);
      expect(host.nav.current, 'budgets');
      await host.close(t);
    },
  );

  testWidgets('missing budget detail leaves the route after ledger readiness', (
    t,
  ) async {
    await host.boot(t, route: 'budget/missing/2026-11');
    expect(host.nav.current, 'more');
    await host.close(t);
  });

  testWidgets(
    'budget editor restores year and scroll on a recreated tab, then retap discards them',
    (t) async {
      await host.boot(t, route: 'budgetEdit/all', budgets: [totalBudget]);
      final first = t.state(find.byType(BudgetEditScreen));
      await t.tap(find.bySemanticsLabel('Next'));
      await host.settle(t);
      await t.drag(find.byType(ListView), const Offset(0, -250));
      await t.pumpAndSettle();
      final offset = t.state<ScrollableState>(find.byType(Scrollable)).position.pixels;
      expect(offset, greaterThan(0));
      host.nav.openTab('home');
      await host.settle(t);
      expect(first.mounted, isFalse);
      host.nav.openTab('more');
      await host.settle(t);
      expect(identical(first, t.state(find.byType(BudgetEditScreen))), isFalse);
      expect(find.text('${currentMonth.year + 1}'), findsOneWidget);
      expect(
        t.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
        closeTo(offset, 0.1),
      );
      host.nav.openTab('more');
      await host.settle(t);
      unawaited(host.nav.push<void>('budgetEdit/all'));
      await host.settle(t);
      expect(find.text('${currentMonth.year}'), findsOneWidget);
      expect(
        t.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
        0,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'same-budget detail instances retain separate months across tab recreation and Back clears them',
    (t) async {
      await host.boot(t, route: 'budget/all/2026-11', budgets: [totalBudget]);
      final first = t.state(find.byType(BudgetDetailScreen));
      await t.tap(find.bySemanticsLabel('Next'));
      await host.settle(t);
      unawaited(host.nav.push<void>('budget/all/2026-11'));
      await host.settle(t);
      await t.tap(find.bySemanticsLabel('Previous'));
      await host.settle(t);
      host.nav.openTab('home');
      await host.settle(t);
      expect(first.mounted, isFalse);
      host.nav.openTab('more');
      await host.settle(t);
      expect(find.text('Oct 2026'), findsOneWidget);
      expect(t.widget<LineChart>(find.byType(LineChart)).hollow, 9);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(find.text('Dec 2026'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      unawaited(host.nav.push<void>('budget/all/2026-11'));
      await host.settle(t);
      expect(find.text('Nov 2026'), findsOneWidget);
      await host.close(t);
    },
  );

  /// Global x of the end of [finder]'s painted text.
  double textEnd(WidgetTester t, Finder finder) {
    final paragraph = t.renderObject<RenderParagraph>(finder);
    final caret = paragraph.getOffsetForCaret(
      TextPosition(offset: paragraph.text.toPlainText().length),
      Rect.zero,
    );
    return paragraph.localToGlobal(caret).dx;
  }

  Future<void> expectTrailingAmount(WidgetTester t, String id, {required bool total}) async {
    final row = find.byKey(ValueKey(id));
    final rowRect = t.getRect(row);
    final chevron = t.getRect(find.descendant(of: row, matching: find.byIcon(Icons.keyboard_arrow_right)));
    expect(chevron.right, moreOrLessEquals(rowRect.right - 23, epsilon: 1));
    final amount = find.descendant(
      of: find.descendant(of: row, matching: find.byType(FitText)),
      matching: find.byType(RichText),
    );
    expect(textEnd(t, amount), moreOrLessEquals(chevron.left, epsilon: 1));
    final title = t.getRect(find.byKey(ValueKey('budget-title:$id')));
    expect(title.left, moreOrLessEquals(rowRect.left + 23, epsilon: 1));
    if (total) {
      final all = t.getRect(find.descendant(of: row, matching: find.text(' · All')));
      expect(all.left, moreOrLessEquals(title.right, epsilon: 1));
      expect(all.right, lessThan(rowRect.center.dx));
    }
  }

  for (final brightness in Brightness.values) {
    testWidgets('budget rows keep title left and amount beside the trailing chevron (${brightness.name})', (t) async {
      await host.boot(
        t,
        route: 'budgets',
        categories: [food],
        budgets: [foodBudget, totalBudget],
        theme: orbitTheme(brightness: brightness),
      );
      await expectTrailingAmount(t, 'all', total: true);
      await expectTrailingAmount(t, 'food-budget', total: false);
      await host.close(t);
    });
  }

  testWidgets('budget rows at 360 dp and text scale 1.3 ellipsize a long title and keep the amount trailing', (
    t,
  ) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    const longFood = Category(
      id: 'food',
      name: 'Groceries, household supplies and weekend family dinners',
      type: TxType.expense,
      parentId: null,
      sortOrder: 0,
      archived: false,
    );
    await host.boot(
      t,
      route: 'budgets',
      categories: [longFood],
      budgets: [foodBudget, totalBudget],
      theme: orbitTheme(brightness: Brightness.light),
    );
    expect(t.takeException(), isNull);
    await expectTrailingAmount(t, 'all', total: true);
    await expectTrailingAmount(t, 'food-budget', total: false);
    final title = t.renderObject<RenderParagraph>(
      find.descendant(of: find.byKey(const ValueKey('budget-title:food-budget')), matching: find.byType(RichText)),
    );
    expect(title.didExceedMaxLines, isTrue);
    await host.close(t);
  });

  String? budgetHelp(String route) => route.startsWith('budget') ? 'budgets-alerts' : null;

  testWidgets('Budgets keeps two direct actions; More options holds Set up budgets and Help', (t) async {
    await host.boot(
      t,
      route: 'budgets',
      categories: [food],
      budgets: [foodBudget, totalBudget],
      helpTopics: budgetHelp,
    );
    expect(find.byTooltip('Set up budgets'), findsNothing);
    expect(find.byTooltip('Add budget'), findsOneWidget);
    expect(find.byTooltip('More options'), findsOneWidget);
    expect(find.byTooltip('Help'), findsNothing);
    await t.tap(find.byTooltip('More options'));
    await host.settle(t);
    expect(find.text('Set up budgets'), findsOneWidget);
    await t.tap(find.text('Help'));
    await host.settle(t);
    expect(host.nav.current, 'help/budgets-alerts');
    host.nav.key.currentState!.pop();
    await host.settle(t);
    expect(host.nav.current, 'budgets');
    await t.tap(find.byTooltip('More options'));
    await host.settle(t);
    await t.tap(find.text('Set up budgets'));
    await host.settle(t);
    expect(host.nav.current, 'budgetSetup');
    await host.close(t);
  });

  testWidgets('Budgets More options omits Help when the route has no article', (t) async {
    await host.boot(t, route: 'budgets', categories: [food], budgets: [foodBudget]);
    await t.tap(find.byTooltip('More options'));
    await host.settle(t);
    expect(find.text('Set up budgets'), findsOneWidget);
    expect(find.text('Help'), findsNothing);
    await host.close(t);
  });

  testWidgets('Budget edit keeps Delete direct; More options holds Budget history and Help', (t) async {
    await host.boot(
      t,
      route: 'budgetEdit/food-budget',
      categories: [food],
      budgets: [foodBudget],
      helpTopics: budgetHelp,
    );
    await host.settle(t);
    expect(find.byTooltip('Delete budget'), findsOneWidget);
    expect(find.byTooltip('Budget history'), findsNothing);
    await t.tap(find.byTooltip('More options'));
    await host.settle(t);
    await t.tap(find.text('Help'));
    await host.settle(t);
    expect(host.nav.current, 'help/budgets-alerts');
    host.nav.key.currentState!.pop();
    await host.settle(t);
    await t.tap(find.byTooltip('More options'));
    await host.settle(t);
    await t.tap(find.text('Budget history'));
    await host.settle(t);
    expect(host.nav.current, 'budgetHistory/food-budget');
    await host.close(t);
  });

  testWidgets('Budget detail keeps its toolbar and ends with a Learn more link', (t) async {
    await host.boot(
      t,
      route: 'budget/food-budget/2026-11',
      categories: [food],
      budgets: [foodBudget],
      helpTopics: budgetHelp,
    );
    await host.settle(t);
    expect(find.byTooltip('Edit budget'), findsOneWidget);
    expect(find.byTooltip('More options'), findsNothing);
    await t.scrollUntilVisible(find.text('Learn more'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.bySemanticsLabel('Learn more about budgets'), findsOneWidget);
    await t.tap(find.text('Learn more'));
    await host.settle(t);
    expect(host.nav.current, 'help/budgets-alerts');
    await host.close(t);
  });

  testWidgets('Budgets shows one card per budget, a section gap apart, with the amount trailing', (t) async {
    await host.boot(t, route: 'budgets', categories: [food], budgets: [foodBudget, totalBudget]);
    Rect card(String id) =>
        t.getRect(find.descendant(of: find.byKey(ValueKey('budget-card:$id')), matching: find.byType(Material)).first);
    final total = card('all');
    final foodCard = card('food-budget');
    expect(foodCard.top - total.bottom, moreOrLessEquals(OrbitSpacing.sectionGap, epsilon: 1));
    expect(
      find.descendant(of: find.byKey(const ValueKey('budget-card:all')), matching: find.byKey(const ValueKey('all'))),
      findsOneWidget,
    );
    await expectTrailingAmount(t, 'all', total: true);
    await host.close(t);
  });
}
