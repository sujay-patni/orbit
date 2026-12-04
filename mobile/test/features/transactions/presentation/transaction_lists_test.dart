import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/transactions/presentation/transaction_lists.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../money_harness.dart' show cash, bank, food;

final day = LocalDate(2026, 11, 5);
Tx tx(
  String id,
  LocalDate date, {
  int amount = 100,
  String type = TxType.expense,
}) => Tx(
  id: id,
  type: type,
  date: date.startOfDayEpochMs,
  accountId: 'cash',
  categoryId: 'food',
  amount: amount,
  note: id,
  createdAt: 1,
  updatedAt: 1,
);
LedgerView view({List<Tx> txs = const [], List<Memo> memos = const []}) => LedgerView(
  loaded: true,
  accounts: const [cash, bank],
  categories: const [food],
  txs: txs,
  memos: memos,
);
Widget host(Widget body, {bool hidden = false}) => MaterialApp(
  theme: orbitTheme(),
  home: AmountPrivacy(
    hidden: hidden,
    enabled: true,
    toggle: () {},
    child: Scaffold(body: body),
  ),
);

void main() {
  testWidgets('daily list empty state', (t) async {
    await t.pumpWidget(
      host(
        DailyTransactionList(
          s: view(),
          txs: const [],
          onOpen: (_) {},
          onToggle: (_) {},
        ),
      ),
    );
    expect(find.text('No data available.'), findsOneWidget);
  });

  testWidgets(
    'day ordering includes memo-only and carry-only days; header and memo navigate',
    (t) async {
      LocalDate? createdDay;
      String? openedMemo;
      final older = day.minusDays(1), oldest = day.minusDays(2);
      final memo = Memo(
        id: 'memo',
        date: older.startOfDayEpochMs,
        title: 'Reminder',
      );
      await t.pumpWidget(
        host(
          DailyTransactionList(
            s: view(),
            txs: [tx('Coffee', day)],
            memos: [memo],
            carry: 2500,
            carryDay: oldest,
            onOpen: (_) {},
            onToggle: (_) {},
            onNewOnDay: (d) => createdDay = d,
            onMemo: (id) => openedMemo = id,
          ),
        ),
      );
      final headers = t.widgetList<DayHeader>(find.byType(DayHeader)).toList();
      expect(headers.map((h) => h.day), [day, older, oldest]);
      expect((headers.last.income, headers.last.expense), (2500, 0));
      expect(find.text('No data available.'), findsNothing);
      expect(
        t.getTopLeft(find.text('Coffee')).dy,
        lessThan(t.getTopLeft(find.text('Reminder')).dy),
      );
      await t.tap(find.text('Reminder'));
      expect(openedMemo, 'memo');
      await t.tap(find.byKey(ValueKey('h$day')));
      expect(createdDay, day);
    },
  );

  testWidgets('tap opens, selection tap toggles and long press selects', (
    t,
  ) async {
    String? opened, toggled;
    final item = tx('Coffee', day);
    DailyTransactionList list(Set<String> selected) => DailyTransactionList(
      s: view(txs: [item]),
      txs: [item],
      selected: selected,
      onOpen: (id) => opened = id,
      onToggle: (id) => toggled = id,
    );
    await t.pumpWidget(host(list({})));
    await t.tap(find.text('Coffee'));
    expect(opened, 'Coffee');
    await t.longPress(find.text('Coffee'));
    expect(toggled, 'Coffee');
    opened = null;
    toggled = null;
    await t.pumpWidget(host(list({'Coffee'})));
    await t.tap(find.text('Coffee'));
    expect(opened, isNull);
    expect(toggled, 'Coffee');
    expect(
      t.widget<TxRow>(find.byKey(const ValueKey('Coffee'))).selected,
      isTrue,
    );
  });

  testWidgets('repeat row aggregates one period row and opens repeats', (
    t,
  ) async {
    var opened = false;
    final recurring = Recurring(
      id: 'r',
      type: TxType.expense,
      accountId: 'cash',
      amount: 2500,
      frequency: Frequency.daily,
      nextDate: day.startOfDayEpochMs,
      note: 'Rent',
    );
    await t.pumpWidget(
      host(
        DailyTransactionList(
          s: view(),
          txs: const [],
          upcoming: [
            Upcoming(recurring, day.startOfDayEpochMs),
            Upcoming(recurring, day.plusDays(1).startOfDayEpochMs),
          ],
          onOpen: (_) {},
          onToggle: (_) {},
          onRepeats: () => opened = true,
        ),
      ),
    );
    expect(find.text('No data available.'), findsNothing);
    expect(find.byType(RepeatSummaryRow), findsOneWidget);
    expect(
      t.widget<RepeatSummaryRow>(find.byType(RepeatSummaryRow)).summary.totals,
      [('INR', -5000)],
    );
    await t.tap(find.text('Repeat'));
    expect(opened, isTrue);
  });

  testWidgets(
    'negative carry is expense on day header; privacy masks row and header amounts',
    (t) async {
      DailyTransactionList list() => DailyTransactionList(
        s: view(),
        txs: const [],
        carry: -12345,
        carryDay: day,
        onOpen: (_) {},
        onToggle: (_) {},
      );
      await t.pumpWidget(host(list()));
      final header = t.widget<DayHeader>(find.byType(DayHeader));
      expect((header.income, header.expense), (0, 12345));
      expect(find.textContaining('123.45'), findsNWidgets(2));
      await t.pumpWidget(host(list(), hidden: true));
      expect(find.textContaining('123.45'), findsNothing);
      expect(find.text('••••'), findsNWidgets(3));
      expect(find.text('Carry-over'), findsOneWidget);
    },
  );

  testWidgets(
    'search evaluates only supplied hits for summary/list, no extra notes or rows',
    (t) async {
      final hit = tx('Included', day, amount: 12500), other = tx('Excluded', day, amount: 7500);
      final state = view(
        txs: [hit, other],
        memos: [
          Memo(id: 'memo', date: day.startOfDayEpochMs, title: 'Excluded memo'),
        ],
      );
      String? opened;
      await t.pumpWidget(
        host(SearchResults(s: state, hits: [hit], onOpen: (id) => opened = id)),
      );
      final summary = t.widget<SummaryStrip>(find.byType(SummaryStrip));
      expect((summary.income, summary.expense), (0, 12500));
      expect(find.text('Excluded'), findsNothing);
      expect(find.text('Excluded memo'), findsNothing);
      expect(find.text('Carry-over'), findsNothing);
      await t.tap(find.text('Included'));
      expect(opened, 'Included');
    },
  );
}
