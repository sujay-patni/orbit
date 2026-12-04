import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/transactions/presentation/transaction_calendar.dart';
import 'package:orbit/features/transactions/presentation/transaction_monthly.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../money_harness.dart' show cash, bank, food;

final day = LocalDate(2026, 11, 5);
Tx tx(String id, LocalDate day, int amount, {String type = TxType.expense}) => Tx(
  id: id,
  type: type,
  date: day.startOfDayEpochMs,
  accountId: 'cash',
  categoryId: 'food',
  amount: amount,
  toAccountId: type == TxType.transfer ? 'bank' : null,
  note: id,
  createdAt: 1,
  updatedAt: 1,
);
LedgerView view({
  List<Tx> txs = const [],
  List<Memo> memos = const [],
  Settings settings = const Settings(),
}) => LedgerView(
  loaded: true,
  accounts: const [cash, bank],
  categories: const [food],
  txs: txs,
  memos: memos,
  settings: settings,
);
Widget host(Widget body, {bool hidden = false}) => MaterialApp(
  theme: orbitTheme(),
  builder: (context, child) => AmountPrivacy(
    hidden: hidden,
    enabled: true,
    toggle: () {},
    child: child!,
  ),
  home: Scaffold(body: body),
);

void main() {
  testWidgets(
    'open day sheet refreshes with ledger data and closes when period changes',
    (t) async {
      final initial = view(txs: [tx('Before', day, 100)]);
      final input = ValueNotifier((
        initial,
        monthPeriod(YearMonth(2026, 11), initial.settings),
      ));
      await t.pumpWidget(
        host(
          ValueListenableBuilder<(LedgerView, Period)>(
            valueListenable: input,
            builder: (context, value, _) => CalendarTransactionView(
              s: value.$1,
              period: value.$2,
              txs: value.$1.txs,
              onOpen: (_) {},
              onNew: (_) {},
              onMemo: (_) {},
            ),
          ),
        ),
      );
      await t.tap(find.byKey(ValueKey('day:$day')));
      await t.pumpAndSettle();
      expect(find.text('Before'), findsOneWidget);
      input.value = (view(txs: [tx('After', day, 500)]), input.value.$2);
      await t.pumpAndSettle();
      expect(find.text('Before'), findsNothing);
      expect(find.text('After'), findsOneWidget);
      input.value = (
        input.value.$1,
        monthPeriod(YearMonth(2026, 12), initial.settings),
      );
      await t.pumpAndSettle();
      expect(find.byType(CalendarDaySheet), findsNothing);
      await t.pumpWidget(const SizedBox());
      input.dispose();
    },
  );

  testWidgets(
    'calendar at narrow width and large fonts clips cells without layout overflow',
    (t) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final s = view(
        txs: [
          tx('Income', day, 12345678, type: TxType.income),
          tx('Expense', day, 4000000),
        ],
      );
      await t.pumpWidget(
        MaterialApp(
          theme: orbitTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(3)),
            child: AmountPrivacy(
              hidden: false,
              enabled: true,
              toggle: () {},
              child: child!,
            ),
          ),
          home: Scaffold(
            body: CalendarTransactionView(
              s: s,
              period: monthPeriod(YearMonth(2026, 11), s.settings),
              txs: s.txs,
              onOpen: (_) {},
              onNew: (_) {},
              onMemo: (_) {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byKey(ValueKey('day:$day')), findsOneWidget);
    },
  );

  test('calendar covers neighboring weeks, at least six, configured week start, and extended periods', () {
    final s = view(settings: const Settings(weekStart: sunday));
    final period = monthPeriod(YearMonth(2026, 11), s.settings);
    final days = transactionCalendarDays(period, s);
    expect(days.length, 42);
    expect(days.first.dayOfWeek, sunday);
    expect(days.last.isBefore(period.endInclusive), isFalse);
    final long = transactionCalendarDays(Period(day, day.plusDays(60)), s);
    expect(long.length, greaterThan(42));
    expect(long.length % 7, 0);
    expect(long.last.isBefore(day.plusDays(59)), isFalse);
  });

  testWidgets(
    'calendar displays income/expense/net and transfer-only zero, hides amounts',
    (t) async {
      final rows = [
        tx('Income', day, 10000, type: TxType.income),
        tx('Expense', day, 4000),
        tx('Transfer', day.plusDays(1), 1000, type: TxType.transfer),
      ];
      final s = view(txs: rows);
      Widget calendar() => CalendarTransactionView(
        s: s,
        period: monthPeriod(YearMonth(2026, 11), s.settings),
        txs: rows,
        onOpen: (_) {},
        onNew: (_) {},
        onMemo: (_) {},
      );
      await t.pumpWidget(host(calendar()));
      final cell = find.byKey(ValueKey('day:$day'));
      for (final label in ['100.00', '40.00', '60.00']) {
        expect(
          find.descendant(of: cell, matching: find.text(label)),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(
          of: find.byKey(ValueKey('day:${day.plusDays(1)}')),
          matching: find.text('0.00'),
        ),
        findsOneWidget,
      );
      final daySemantics = find
          .ancestor(
            of: cell,
            matching: find.byWidgetPredicate((w) => w is Semantics && w.excludeSemantics),
          )
          .first;
      expect(t.widget<Semantics>(daySemantics).properties.value, contains('INR'));
      await t.pumpWidget(host(calendar(), hidden: true));
      expect(t.widget<Semantics>(daySemantics).properties.value, 'Amounts hidden');
      expect(find.text('100.00'), findsNothing);
      expect(
        find.descendant(of: cell, matching: find.text('••••')),
        findsNWidgets(3),
      );
    },
  );

  testWidgets('Calendar day sheet honours Remove animations and keeps the grid in place', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final s = view();
    await t.pumpWidget(
      host(
        CalendarTransactionView(
          s: s,
          period: monthPeriod(YearMonth(2026, 11), s.settings),
          txs: const [],
          onOpen: (_) {},
          onNew: (_) {},
          onMemo: (_) {},
        ),
      ),
    );
    final cell = find.byKey(ValueKey('day:$day'));
    final before = t.getRect(cell);
    await t.tap(cell);
    await t.pump();
    final sheet = find.byType(CalendarDaySheet);
    expect(sheet, findsOneWidget);
    final route = ModalRoute.of(t.element(sheet))! as TransitionRoute<void>;
    expect(route.transitionDuration, Duration.zero);
    expect(t.getRect(cell), before);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(t.getRect(cell), before);
  });

  testWidgets('calendar sheet previous/next, local day presets and Close', (
    t,
  ) async {
    final s = view();
    String? newPreset, memoPreset;
    await t.pumpWidget(
      host(
        CalendarTransactionView(
          s: s,
          period: monthPeriod(YearMonth(2026, 11), s.settings),
          txs: const [],
          onOpen: (_) {},
          onNew: (p) => newPreset = p,
          onMemo: (p) => memoPreset = p,
        ),
      ),
    );
    await t.tap(find.byKey(ValueKey('day:$day')));
    await t.pumpAndSettle();
    expect(find.text('No data available.'), findsOneWidget);
    expect(t.widget<DayHeader>(find.byType(DayHeader)).day, day);
    await t.tap(find.bySemanticsLabel('Previous day'));
    await t.pumpAndSettle();
    expect(t.widget<DayHeader>(find.byType(DayHeader)).day, day.minusDays(1));
    await t.tap(find.bySemanticsLabel('Next day'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Add transaction'));
    await t.pumpAndSettle();
    expect(newPreset, 'day:${day.epochDay}');
    expect(find.byType(CalendarDaySheet), findsNothing);
    await t.tap(find.byKey(ValueKey('day:$day')));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Add note'));
    await t.pumpAndSettle();
    expect(memoPreset, 'day:${day.epochDay}');
    await t.tap(find.byKey(ValueKey('day:$day')));
    await t.pumpAndSettle();
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.byType(CalendarDaySheet), findsNothing);
  });

  testWidgets(
    'day sheet filters entries/notes, signed carry, privacy and entry open',
    (t) async {
      final start = LocalDate(2026, 11, 1);
      final rows = [tx('First', start, 100), tx('Other day', day, 300)];
      final s = view(
        txs: rows,
        memos: [
          Memo(id: 'memo', date: start.startOfDayEpochMs, title: 'Due note'),
          Memo(id: 'other', date: day.startOfDayEpochMs, title: 'Other note'),
        ],
      );
      String? opened;
      await t.pumpWidget(
        host(
          CalendarTransactionView(
            s: s,
            period: monthPeriod(YearMonth(2026, 11), s.settings),
            txs: rows,
            carry: -5000,
            onOpen: (id) => opened = id,
            onNew: (_) {},
            onMemo: (_) {},
          ),
          hidden: true,
        ),
      );
      await t.tap(find.byKey(ValueKey('day:$start')));
      await t.pumpAndSettle();
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Due note'), findsOneWidget);
      expect(find.text('Other day'), findsNothing);
      expect(find.text('Other note'), findsNothing);
      expect(find.text('Carry-over'), findsOneWidget);
      expect(find.textContaining('50.00'), findsNothing);
      expect(t.widget<DayHeader>(find.byType(DayHeader)).expense, 5100);
      await t.tap(find.text('First'));
      await t.pumpAndSettle();
      expect(opened, 'First');
      expect(find.byType(CalendarDaySheet), findsNothing);
    },
  );

  testWidgets(
    'monthly expansion full edge-week totals, picks month, masks summary amounts',
    (t) async {
      final rows = [
        tx('Inside', day, 10000),
        tx('Next month', LocalDate(2026, 12, 1), 7500),
      ];
      final s = view(txs: rows);
      YearMonth? picked;
      Widget list() => MonthlyTransactionList(
        s: s,
        year: 2026,
        pool: rows,
        onPick: (m) => picked = m,
      );
      await t.pumpWidget(host(list()));
      final month = find.byKey(const ValueKey('month:2026-11'));
      if (!t.widget<PeriodSummaryRow>(month).expanded) {
        await t.tap(month);
        await t.pumpAndSettle();
      }
      expect(t.widget<PeriodSummaryRow>(month).expense, 10000);
      final lastWeek = find.byKey(const ValueKey('week:2026-11:2026-11-30'));
      expect(t.widget<PeriodSummaryRow>(lastWeek).expense, 7500);
      expect(t.widget<PeriodSummaryRow>(lastWeek).showTotalLabel, isTrue);
      await t.tap(lastWeek);
      expect(picked, YearMonth(2026, 11));
      await t.pumpWidget(host(list(), hidden: true));
      expect(find.textContaining('100.00'), findsNothing);
      expect(find.textContaining('75.00'), findsNothing);
      await t.tap(find.byKey(const ValueKey('month:2026-11')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('week:2026-11:2026-11-30')),
        findsNothing,
      );
    },
  );

  testWidgets('current year omits future months; other year starts December', (
    t,
  ) async {
    final now = LocalDate.today();
    final s = view();
    await t.pumpWidget(
      host(
        MonthlyTransactionList(
          s: s,
          year: now.year,
          pool: const [],
          onPick: (_) {},
        ),
      ),
    );
    final first = t.widgetList<PeriodSummaryRow>(find.byType(PeriodSummaryRow)).first;
    expect(first.label, transactionMonthLabels[now.month - 1]);
    await t.pumpWidget(
      host(
        MonthlyTransactionList(
          key: const ValueKey('old-year'),
          s: s,
          year: now.year - 1,
          pool: const [],
          onPick: (_) {},
        ),
      ),
    );
    expect(
      t.widgetList<PeriodSummaryRow>(find.byType(PeriodSummaryRow)).first.label,
      'Dec',
    );
  });
}
