import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/transactions/presentation/transaction_calendar.dart';
import 'package:orbit/features/transactions/presentation/transaction_lists.dart';
import 'package:orbit/features/transactions/presentation/transaction_monthly.dart';
import 'package:orbit/features/transactions/presentation/transaction_total.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../money_harness.dart';

final now = DateTime.now();
Tx tx(
  String id, {
  String type = TxType.expense,
  String account = 'cash',
  String category = 'food',
  int amount = 12345,
}) => Tx(
  id: id,
  type: type,
  date: DateTime(now.year, now.month, now.day, 13, 45).millisecondsSinceEpoch,
  accountId: account,
  categoryId: category,
  amount: amount,
  note: id,
  createdAt: 1,
  updatedAt: 1,
);
OrbitData data({
  List<Tx> txs = const [],
  List<Memo> memos = const [],
  List<Budget> budgets = const [],
}) => OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  currencies: [],
  recurring: [],
  txs: txs,
  memos: memos,
  budgets: budgets,
);

class RefuseBulk extends LedgerGuards {
  @override
  Future<String?> bulkIssue(List<Tx> rows) async => 'Linked entries cannot change here.';
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Money follows $brightness across the four views while preserving results', (t) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final theme = orbitTheme(brightness: brightness);
      final h = MoneyHarness();
      await h.boot(
        t,
        'txs',
        textScale: 1.3,
        theme: theme,
        data: data(txs: [tx('Coffee', amount: 450)]),
      );

      final switchLabel = t.widget<Text>(find.text('Transactions'));
      expect(switchLabel.style?.color, theme.colorScheme.onPrimaryContainer);
      expect(t.widget<Text>(find.text('Coffee')).style?.color, theme.colorScheme.onSurface);
      expect(t.widget<SummaryStrip>(find.byType(SummaryStrip)).expense, 450);
      final tabs = find.byType(OrbitTabStrip);
      for (final (label, view) in [
        ('Calendar', CalendarTransactionView),
        ('Monthly', MonthlyTransactionList),
        ('Total', TransactionTotalView),
      ]) {
        await h.tap(t, find.descendant(of: tabs, matching: find.text(label)));
        await t.pumpAndSettle();
        final screen = find.byType(view);
        expect(screen, findsOneWidget);
        expect(Theme.of(t.element(screen)).brightness, brightness);
        expect(h.store.state.txs.single.amount, 450);
      }
      final budgetSettings = find.text('Budget settings');
      expect(t.widget<Text>(budgetSettings).style?.color, theme.colorScheme.onSurfaceVariant);
      expect(t.takeException(), isNull);
      await h.close(t);
    });
  }

  testWidgets(
    'bulk save uses latest row version; account choices refresh while dialog is open',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'txs', data: data(txs: [tx('Coffee')]));
      await t.longPress(find.text('Coffee'));
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('Edit selected'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Edit All Notes'));
      await t.pumpAndSettle();
      await t.runAsync(
        () => h.store.updateTxs([h.store.state.txs.single.copyWith(amount: 999)]),
      );
      await h.settle(t);
      await t.enterText(find.byType(TextField), 'Updated note');
      await h.tap(t, find.text('Save'));
      await h.settle(t);
      expect(
        (h.store.state.txs.single.amount, h.store.state.txs.single.note),
        (999, 'Updated note'),
      );
      await t.longPress(find.text('Updated note'));
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('Edit selected'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Edit All Assets'));
      await t.pumpAndSettle();
      expect(find.text('Bank'), findsOneWidget);
      await t.runAsync(() => h.store.saveAccount(bank.copyWith(hidden: true)));
      await h.settle(t);
      expect(find.text('Bank'), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(h.store.state.txs.single.accountId, 'cash');
      await h.close(t);
    },
  );

  testWidgets(
    'bulk confirmation does not resurrect an entry removed while dialog is open',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'txs', data: data(txs: [tx('Coffee')]));
      await t.longPress(find.text('Coffee'));
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('Edit selected'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Edit All Notes'));
      await t.pumpAndSettle();
      await t.runAsync(() => h.store.deleteTx('Coffee'));
      await h.settle(t);
      await t.enterText(find.byType(TextField), 'Do not recreate');
      await h.tap(t, find.text('Save'));
      await h.settle(t);
      expect(h.store.state.txs, isEmpty);
      expect(h.store.trash.single.id, 'Coffee');
      expect(h.store.transactionSelection.value, isFalse);
      await h.close(t);
    },
  );

  testWidgets(
    'calendar start preference, carry exclusion for filters, yearly navigation',
    (t) async {
      final h = MoneyHarness();
      final prior = tx('Prior income', type: TxType.income, amount: 20000).copyWith(
        date: DateTime(now.year, now.month - 1, 5).millisecondsSinceEpoch,
      );
      await h.boot(
        t,
        'txs',
        settings: const Settings(startInCalendar: true, carryOver: true),
        data: data(txs: [tx('Coffee'), prior]),
      );
      expect(find.byType(CalendarTransactionView), findsOneWidget);
      expect(t.widget<SummaryStrip>(find.byType(SummaryStrip)).income, 20000);
      await h.tap(t, find.text('Daily'));
      await t.pumpAndSettle();
      expect(find.byType(CarryOverRow), findsOneWidget);
      h.store.filter.value = const TxFilter(categories: {'food'});
      await t.pumpAndSettle();
      expect(find.byType(CarryOverRow), findsNothing);
      expect(t.widget<SummaryStrip>(find.byType(SummaryStrip)).income, 0);
      await h.tap(t, find.text('Monthly'));
      await t.pumpAndSettle();
      expect(
        t.widget<MonthlyTransactionList>(find.byType(MonthlyTransactionList)).year,
        now.year,
      );
      await h.tap(t, find.bySemanticsLabel('Previous'));
      await t.pumpAndSettle();
      expect(
        t.widget<MonthlyTransactionList>(find.byType(MonthlyTransactionList)).year,
        now.year - 1,
      );
      await h.close(t);
    },
  );

  testWidgets(
    'Total CSV cancellation is silent and provider failure replaces status',
    (t) async {
      var outcome = 0;
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => AmountPrivacy(
            hidden: false,
            enabled: true,
            toggle: () {},
            child: child!,
          ),
          home: Scaffold(
            body: TransactionTotalView(
              s: LedgerView(),
              month: YearMonth(now.year, now.month),
              onBudgets: () {},
              onBudget: (_) {},
              onExport: (name, csv) async {
                if (outcome == 0) return false;
                if (outcome == 1) return true;
                throw PlatformException(
                  code: 'document',
                  message: 'Synthetic provider refused',
                );
              },
            ),
          ),
        ),
      );
      await t.tap(find.text('Export data (CSV for Excel)'));
      await t.pumpAndSettle();
      expect(find.text('Exported.'), findsNothing);
      expect(find.textContaining('Export failed:'), findsNothing);
      outcome = 1;
      await t.tap(find.text('Export data (CSV for Excel)'));
      await t.pumpAndSettle();
      expect(find.text('Exported.'), findsOneWidget);
      outcome = 2;
      await t.tap(find.text('Export data (CSV for Excel)'));
      await t.pumpAndSettle();
      expect(
        find.text('Export failed: Synthetic provider refused'),
        findsOneWidget,
      );
      expect(find.text('Exported.'), findsNothing);
    },
  );

  testWidgets(
    'bulk category applies first non-transfer type, account and date preserve time',
    (t) async {
      final h = MoneyHarness();
      final expense = tx(
        'Expense',
        category: 'missing',
      ).copyWith(date: tx('unused').date + 1000);
      final income = tx('Income', category: 'missing', type: TxType.income);
      await h.boot(t, 'txs', data: data(txs: [expense, income]));
      await t.longPress(find.text('Expense'));
      await t.pumpAndSettle();
      await h.tap(t, find.byKey(const ValueKey('Income')));
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('Edit selected'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Edit All Categories'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Food'));
      await h.settle(t);
      expect(
        h.store.state.txs.firstWhere((t) => t.id == 'Expense').categoryId,
        'food',
      );
      expect(
        h.store.state.txs.firstWhere((t) => t.id == 'Income').categoryId,
        'missing',
      );
      await t.longPress(find.text('Expense'));
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('Edit selected'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Edit All Assets'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Bank'));
      await h.settle(t);
      expect(
        h.store.state.txs.firstWhere((t) => t.id == 'Expense').accountId,
        'bank',
      );
      await t.longPress(find.text('Expense'));
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('Edit selected'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Edit All Dates'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('1').last);
      await h.tap(t, find.text('OK'));
      await h.settle(t);
      final changed = DateTime.fromMillisecondsSinceEpoch(
        h.store.state.txs.firstWhere((t) => t.id == 'Expense').date,
      );
      expect(
        (changed.day, changed.hour, changed.minute, changed.second),
        (1, 13, 45, 1),
      );
      await h.close(t);
    },
  );

  test('budget label uses single precision and ties-to-even rounding', () {
    expect(budgetUsage(1, 8).$2, 12);
    expect(budgetUsage(3, 8).$2, 38);
    expect(budgetUsage(-1, 8).$2, -12);
    expect(budgetUsage(5, 0), (0.0, 0));
    expect(budgetUsage(9223372036854775807, 1).$2, 2147483647);
  });

  testWidgets('empty daily screen, month picker, period arrows and Back', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'txs');
    expect(find.text('No data available.'), findsOneWidget);
    for (final tab in ['Daily', 'Calendar', 'Monthly', 'Total', 'Note']) {
      expect(
        find.descendant(of: find.byType(OrbitTabStrip), matching: find.text(tab)),
        findsOneWidget,
      );
    }
    await h.tap(t, find.bySemanticsLabel('Next'));
    await t.pumpAndSettle();
    final future = YearMonth(now.year, now.month).plusMonths(1);
    expect(find.textContaining('${future.year}'), findsOneWidget);
    await h.tap(t, find.bySemanticsLabel('Previous'));
    await t.pumpAndSettle();
    // The title opens the month and year picker.
    await h.tap(t, find.textContaining('${now.year}').first);
    await t.pumpAndSettle();
    expect(find.text('THIS MONTH'), findsOneWidget);
    await h.tap(t, find.byTooltip('Previous year'));
    await t.pumpAndSettle();
    expect(find.text('${now.year - 1}'), findsOneWidget);
    await h.tap(t, find.text('THIS MONTH'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await h.settle(t);
    expect(h.nav.current, 'home');
    await h.close(t);
  });

  testWidgets(
    'selection owns bar and Back; bulk blank note and guarded refusal',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'txs', data: data(txs: [tx('Coffee')]));
      await t.longPress(find.text('Coffee'));
      await t.pumpAndSettle();
      expect(h.store.transactionSelection.value, isTrue);
      expect(find.text('1(s) selected'), findsOneWidget);
      expect(find.bySemanticsLabel('Money'), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(h.nav.current, 'txs');
      expect(h.store.transactionSelection.value, isFalse);
      await t.longPress(find.text('Coffee'));
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('Edit selected'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Edit All Notes'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Save'));
      await h.settle(t);
      expect(h.store.state.txs.single.note, '');
      expect(h.store.transactionSelection.value, isFalse);
      h.store.guards = RefuseBulk();
      await t.longPress(find.text('Cash').first);
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('Edit selected'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Edit All Notes'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Refused');
      await h.tap(t, find.text('Save'));
      await h.settle(t);
      expect(h.store.state.txs.single.note, '');
      expect(h.store.transactionSelection.value, isFalse);
      await h.close(t);
    },
  );

  testWidgets('delete selection confirm cancel/delete and privacy summary', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'txs', data: data(txs: [tx('Coffee')]));
    h.hidden.value = true;
    await t.pumpAndSettle();
    expect(find.textContaining('123.45'), findsNothing);
    await t.longPress(find.text('Coffee'));
    await t.pumpAndSettle();
    await h.tap(t, find.byTooltip('Delete selected'));
    await t.pumpAndSettle();
    await h.tap(t, find.text('Cancel'));
    await t.pumpAndSettle();
    expect(h.store.state.txs, hasLength(1));
    await h.tap(t, find.byTooltip('Delete selected'));
    await t.pumpAndSettle();
    await h.tap(t, find.text('Delete'));
    await h.settle(t);
    expect(h.store.state.txs, isEmpty);
    expect(h.store.trash.single.id, 'Coffee');
    await h.close(t);
  });

  testWidgets(
    'filter uses accounts OR categories and removes Total/Note; clear restores tabs',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'txs',
        data: data(
          txs: [
            tx('By account', category: 'missing'),
            tx('By category', account: 'bank'),
            tx('Neither', account: 'bank', category: 'missing'),
          ],
        ),
      );
      await h.tap(t, find.text('Note'));
      await t.pumpAndSettle();
      h.store.filter.value = const TxFilter(
        accounts: {'cash'},
        categories: {'food'},
      );
      await t.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(OrbitTabStrip), matching: find.text('Total')),
        findsNothing,
      );
      expect(find.text('Note'), findsNothing);
      expect(find.text('By account'), findsOneWidget);
      expect(find.text('By category'), findsOneWidget);
      expect(find.text('Neither'), findsNothing);
      expect(
        find.text('Accounts OR categories · 1 account · 1 category'),
        findsOneWidget,
      );
      await h.tap(t, find.byTooltip('Clear filter'));
      await t.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(OrbitTabStrip), matching: find.text('Total')),
        findsOneWidget,
      );
      expect(find.text('Note'), findsOneWidget);
      expect(find.text('Neither'), findsOneWidget);
      await h.close(t);
    },
  );

  testWidgets(
    'note tab add memo, daily day preset, bookmark/search/filter links',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'txs', data: data(txs: [tx('Coffee')]));
      expect(find.byTooltip('Bookmarks'), findsNothing);
      await h.tap(t, find.byTooltip('More options'));
      await t.pumpAndSettle();
      expect(find.text('Help'), findsNothing, reason: 'No article resolver in this harness.');
      await h.tap(t, find.text('Bookmarks'));
      await h.settle(t);
      expect(h.nav.current, 'bookmarks');
      h.nav.key.currentState!.pop();
      await t.pumpAndSettle();
      for (final (tooltip, path) in [
        ('Search', 'search'),
        ('Filter', 'filter'),
      ]) {
        await h.tap(t, find.byTooltip(tooltip));
        await h.settle(t);
        expect(Uri.parse(h.nav.current).path.split('/').first, path);
        h.nav.key.currentState!.pop();
        await t.pumpAndSettle();
      }
      await h.tap(t, find.text('Note'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Add transaction'), findsNothing);
      await h.tap(t, find.byTooltip('Add note'));
      await h.settle(t);
      expect(h.nav.current, 'memo/new');
      await h.tap(t, find.byTooltip('Back'));
      await h.settle(t);
      await h.tap(t, find.text('Daily'));
      await t.pumpAndSettle();
      // Daily header opens a day-specific entry preset.
      await h.tap(t, find.text('${now.day}').first);
      await h.settle(t);
      expect(
        Uri.parse(h.nav.current).queryParameters['preset'],
        'day:${LocalDate.today().epochDay}',
      );
      await h.close(t);
    },
  );

  testWidgets('total view budget links/privacy and CSV exports whole ledger', (
    t,
  ) async {
    final h = MoneyHarness();
    final rows = [
      tx('This month'),
      tx('Other month').copyWith(
        date: DateTime(now.year, now.month - 1, 5).millisecondsSinceEpoch,
      ),
    ];
    await h.boot(
      t,
      'txs',
      data: data(
        txs: rows,
        budgets: const [
          Budget(
            id: 'foodBudget',
            categoryId: 'food',
            amount: 20000,
            sortOrder: 0,
          ),
        ],
      ),
    );
    MethodCall? call;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app.orbit/platform'),
      (value) async {
        call = value;
        return true;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('app.orbit/platform'),
        null,
      ),
    );
    await h.tap(
      t,
      find.descendant(of: find.byType(OrbitTabStrip), matching: find.text('Total')),
    );
    await t.pumpAndSettle();
    expect(find.byType(TransactionTotalView), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    await h.tap(t, find.text('Budget settings'));
    await h.settle(t);
    expect(h.nav.current, 'budgets');
    h.nav.key.currentState!.pop();
    await t.pumpAndSettle();
    h.hidden.value = true;
    await t.pumpAndSettle();
    expect(find.textContaining('62%'), findsNothing);
    expect(find.text('Amounts hidden'), findsWidgets);
    await t.scrollUntilVisible(
      find.text('Export data (CSV for Excel)'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(TransactionTotalView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.drag(
      find
          .descendant(
            of: find.byType(TransactionTotalView),
            matching: find.byType(Scrollable),
          )
          .first,
      const Offset(0, -160),
    );
    await t.pumpAndSettle();
    await h.tap(t, find.text('Export data (CSV for Excel)'));
    await h.settle(t);
    expect(call?.method, 'createDocument');
    final args = call!.arguments as Map;
    expect(args['mimeType'], 'text/csv');
    expect(
      String.fromCharCodes(args['data'] as List<int>),
      contains('Other month'),
    );
    expect(find.text('Exported.'), findsOneWidget);
    await h.close(t);
  });

  testWidgets('Money keeps three direct actions; More options holds Bookmarks and the tab article', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'txs',
      data: data(txs: [tx('Coffee')]),
      helpTopics: (route) => route == 'txs' ? 'money-views' : null,
    );
    expect(find.byTooltip('More options'), findsOneWidget);
    expect(find.byTooltip('Search'), findsOneWidget);
    expect(find.byTooltip('Filter'), findsOneWidget);
    expect(find.byTooltip('Help'), findsNothing);
    await h.tap(t, find.byTooltip('More options'));
    await t.pumpAndSettle();
    await h.tap(t, find.text('Help'));
    await h.settle(t);
    expect(h.nav.current, 'help/money-views');
    h.nav.key.currentState!.pop();
    await t.pumpAndSettle();
    await h.tap(t, find.text('Note'));
    await t.pumpAndSettle();
    await h.tap(t, find.byTooltip('More options'));
    await t.pumpAndSettle();
    await h.tap(t, find.text('Help'));
    await h.settle(t);
    expect(h.nav.current, 'help/money-memos');
    await h.close(t);
  });
}
