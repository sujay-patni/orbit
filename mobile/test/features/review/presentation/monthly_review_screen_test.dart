// F4 monthly review screen (PLAN.md section 6, widget tests). Synthetic data only.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/sections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_inbox_screen.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/data/investment_store.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/paper/data/paper_module.dart';
import 'package:orbit/features/paper/data/paper_repository.dart';
import 'package:orbit/features/paper/domain/paper_engine.dart';
import 'package:orbit/features/paper/domain/paper_model.dart';
import 'package:orbit/features/paper/domain/paper_summary.dart';
import 'package:orbit/features/review/data/review_repository.dart';
import 'package:orbit/features/review/presentation/review_home_card.dart';
import 'package:orbit/features/review/presentation/review_routes.dart';
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/transactions/presentation/common_routes.dart';
import 'package:orbit/features/transactions/presentation/entry_list_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../investments/fixture.dart';
import '../../more/more_test_host.dart';

const cash = Account(id: 'cash', name: 'Synthetic cash', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
const pay = Category(id: 'pay', name: 'Salary', type: TxType.income, parentId: null, sortOrder: 1, archived: false);

// The More tile shares the label; match the review page's own top bar only.
/// F9's LabelAmountRow by its label and (masked) amount, so each check still names the exact figure.
Finder row(String label, [String? amount]) => find.byWidgetPredicate(
  (w) => w is LabelAmountRow && w.label == label && (amount == null || w.amount == amount),
  description: 'LabelAmountRow($label${amount == null ? '' : ': $amount'})',
);

final reviewTitle = find.descendant(of: find.byType(OrbitTopBar), matching: find.text('Monthly review'));

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  // Noon on the 15th of the current calendar month: inside the labelled month with the default settings.
  final now = LocalDate.today();
  final month = YearMonth(now.year, now.month);
  final mid = month.atDay(15).startOfDayEpochMs + 12 * 3600 * 1000;
  final previous = month.minusMonths(1).atDay(15).startOfDayEpochMs + 12 * 3600 * 1000;
  Tx tx(String id, String type, int amount, int date, String category, String note) => Tx(
    id: id,
    type: type,
    date: date,
    accountId: 'cash',
    amount: amount,
    categoryId: category,
    note: note,
    createdAt: date,
    updatedAt: date,
  );
  final txs = [
    tx('salary', TxType.income, 1000000, mid, 'pay', 'Synthetic salary'),
    tx('lunch', TxType.expense, 120000, mid, 'food', 'Synthetic lunch'),
    tx('older', TxType.expense, 30000, previous, 'food', 'Synthetic older lunch'),
  ];

  Future<void> boot(WidgetTester t, {bool hidden = false, String? route}) async {
    await host.boot(
      t,
      route: route ?? 'monthly-review?month=$month',
      hidden: hidden,
      testRoutes: {
        ...commonRoutes,
        ...reviewRoutes,
        'capture': (_, _) => const CaptureInboxScreen(bridge: NoCaptureBridge()),
      },
      withShared: true,
      withGoals: true,
      accounts: [cash],
      categories: [food, pay],
      txs: txs,
    );
    await host.settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.runAsync(() async {
      ReviewCardModel.of(host.runtime).dispose();
      await ReviewRepository.of(host.runtime).dispose();
      await InvestmentRepository.of(host.runtime).dispose();
      await PaperRepository.of(host.runtime).dispose();
    });
    await host.close(t);
  }

  Future<void> tapText(WidgetTester t, String text) async {
    // The list builds lazily: scroll until the text exists, then tap its last match.
    await t.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.text(text).last);
    await host.settle(t);
  }

  Future<void> tapDialog(WidgetTester t, String text) async {
    await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(text)));
    await host.settle(t);
  }

  // Pump fake UI timers and real database work together; never await a queued boundary only in runAsync.
  Future<void> driveBoth(WidgetTester t, Future<void> Function() action) async {
    var done = false;
    Object? error;
    unawaited(
      action().then(
        (_) => done = true,
        onError: (Object e) {
          error = e;
          done = true;
        },
      ),
    );
    for (var i = 0; i < 200 && !done; i++) {
      await t.pump(const Duration(milliseconds: 20));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(done, isTrue, reason: 'the action must complete while both async zones advance');
    expect(error, isNull);
    await host.settle(t);
  }

  testWidgets('capture count updates for the selected month and opens the real inbox', (t) async {
    await boot(t, hidden: true);
    Future<void> drive(Future<void> Function() action) => driveBoth(t, action);
    final repo = CaptureRepository(host.db, host.runtime.boundary, host.runtime.datasetGeneration);
    CaptureMessage sms(String id, int at) => CaptureMessage(
      sourceKind: CaptureSourceKind.sms,
      sourceApp: 'sms',
      sender: 'VM-HDFCBK',
      body: 'Rs.180.00 spent on HDFC Bank Card x4321 at CAFE $id',
      receivedAt: at,
      deliveryKey: id,
    );
    await drive(() async {
      await repo.intake([sms('current', mid), sms('prior', previous)], expectedGeneration: 0);
    });
    await t.scrollUntilVisible(
      find.text('1 captured payment to review'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('₹'), findsNothing);
    await drive(() async {
      final item = (await repo.openItems()).firstWhere((i) => i.occurredAt == mid);
      await repo.dismiss(item.id, expectedRevision: item.revision, expectedGeneration: 0);
    });
    expect(find.text('1 captured payment to review'), findsNothing);
    await t.scrollUntilVisible(find.byTooltip('Previous month'), -300, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byTooltip('Previous month'));
    await host.settle(t);
    await t.scrollUntilVisible(
      find.text('1 captured payment to review'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.text('1 captured payment to review'));
    await t.pumpAndSettle();
    await t.tap(find.text('1 captured payment to review'));
    await host.settle(t);
    expect(host.nav.current, 'capture');
    expect(find.byType(CaptureInbox), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('sections render from the ledger: totals, categories, no bottom bar', (t) async {
    await boot(t);
    expect(reviewTitle, findsOneWidget);
    expect(find.text(month.toString()), findsOneWidget);
    expect(row('Income', '₹10,000.00'), findsOneWidget);
    expect(row('Your spending', '₹1,200.00'), findsOneWidget);
    expect(row('Left over', '₹8,800.00'), findsOneWidget);
    expect(row('Previous month spending', '₹300.00'), findsOneWidget);
    expect(find.byType(SectionCard), findsWidgets);
    expect(find.byType(MonthSwitcher), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await close(t);
  });

  testWidgets('privacy mode hides every amount', (t) async {
    await boot(t, hidden: true);
    expect(row('Income', AmountPrivacy.placeholder), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
    await close(t);
  });

  testWidgets('month arrows move between months', (t) async {
    await boot(t);
    await t.tap(find.byTooltip('Previous month'));
    await host.settle(t);
    expect(find.text(month.minusMonths(1).toString()), findsOneWidget);
    expect(row('Your spending', '₹300.00'), findsOneWidget);
    await close(t);
  });

  testWidgets('an entry in a drill-down list opens the editor', (t) async {
    await boot(t);
    // Whole saved entries open F9's shared entry list; an entry there opens the editor.
    await t.tap(row('Your spending', '₹1,200.00'));
    await host.settle(t);
    expect(host.nav.current, 'entries');
    expect(find.byType(EntryListScreen), findsOneWidget);
    await t.tap(find.text('Synthetic lunch').last);
    await host.settle(t);
    expect(find.text('Destination: edit/lunch'), findsOneWidget);
    await close(t);
  });

  testWidgets('a your-share line opens a sheet with the share, not the full entry, then its People item', (t) async {
    // The ₹1,200 lunch is a shared bill: your share ₹400. F9's entry list would show ₹1,200, so the sheet is used.
    final lunchBill = SharedSnapshot(
      parties: const [SharedParty(id: 'alex', name: 'Synthetic friend', kind: PartyKind.person)],
      items: [
        SharedItem(
          id: 'bill',
          title: 'Synthetic lunch',
          kind: SharedKind.bill,
          date: mid,
          currency: 'INR',
          total: 120000,
          ownShare: 40000,
          sourceTxId: 'lunch',
          categoryId: 'food',
        ),
      ],
      debts: const [
        SharedDebt(id: 'd', itemId: 'bill', partyId: 'alex', direction: DebtDirection.receive, principal: 80000),
      ],
    );
    await host.boot(
      t,
      route: 'monthly-review?month=$month',
      testRoutes: {...commonRoutes, ...reviewRoutes},
      withShared: true,
      withGoals: true,
      accounts: [cash],
      categories: [food, pay],
      txs: txs,
      seed: () => host.db.transaction(() => SharedStore(host.db).put(lunchBill)),
    );
    await host.settle(t);
    await t.tap(row('Your spending', '₹400.00'));
    await host.settle(t);
    expect(host.nav.current, isNot('entries'), reason: 'not F9\'s full-amount list');
    expect(find.byType(BottomSheet), findsOneWidget);
    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.text('Your spending')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.textContaining('Spending ₹400.00')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.textContaining('₹1,200.00')), findsNothing);
    await t.tap(find.descendant(of: sheet, matching: find.text('Synthetic lunch')));
    await host.settle(t);
    expect(find.byType(BottomSheet), findsNothing);
    // A shared-bill line belongs to its People item (as before the restyle), not to the raw entry.
    expect(host.nav.current, 'people?item=bill');
    await close(t);
  });

  testWidgets('a note is saved only with Save, and Mark as reviewed records the month', (t) async {
    await boot(t);
    await tapText(t, 'Edit note');
    await t.enterText(find.byType(TextField), 'Synthetic note');
    await tapDialog(t, 'Cancel');
    expect(find.text('No note for this month.'), findsOneWidget);
    await tapText(t, 'Edit note');
    await t.enterText(find.byType(TextField), 'Synthetic note');
    await tapDialog(t, 'Save');
    expect(find.text('Synthetic note'), findsOneWidget);
    await tapText(t, 'Mark as reviewed');
    final saved = await t.runAsync(() => ReviewRepository.of(host.runtime).load(month.toString()));
    expect(saved?.note, 'Synthetic note');
    expect(saved?.reviewedAt, isNotNull);
    expect(find.textContaining('No changes since your review'), findsOneWidget);
    await close(t);
  });

  testWidgets('the route without a month opens and Back leaves it', (t) async {
    await boot(t, route: 'monthly-review');
    expect(reviewTitle, findsOneWidget);
    await host.nav.key.currentState!.maybePop();
    await host.settle(t);
    expect(reviewTitle, findsNothing);
    await close(t);
  });

  testWidgets('large text does not overflow', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await boot(t);
    expect(t.takeException(), isNull);
    expect(reviewTitle, findsOneWidget);
    await close(t);
  });

  // Practice section WITH data (PLAN section 3, F2 row): F2's own rows, masked amounts, never in any total.
  int day(int d, [int hour = 10]) => month.atDay(d).startOfDayEpochMs + hour * 3600 * 1000;
  PaperPortfolio portfolio(String id, String name) => PaperPortfolio(
    id: id,
    name: name,
    kind: PaperPortfolioKind.investing,
    startingCashPaise: 10000000,
    defaultMarginPercent: ExactDecimal.parse('20'),
    createdAt: day(1, 9),
    archived: false,
  );
  PaperOrderRecord order(String pid, String id, Contract c, Side side, String qty, String price, int at, int charges) =>
      PaperOrderRecord(
        portfolioId: pid,
        fill: Fill(
          id: id,
          contract: c,
          product: Product.carry,
          side: side,
          at: at,
          quantity: ExactDecimal.parse(qty),
          price: ExactDecimal.parse(price),
          charges: Charges(charges),
        ),
      );
  final tcs = Contract.equity('TCS'), infy = Contract.equity('INFY');
  final practiceData = PaperCodec.build([
    // Closed TCS: gross ₹1,000.00, close charges ₹2.20. INFY stays open with no typed price.
    portfolio('p1', 'Swing practice'),
    order('p1', 'o1', tcs, Side.buy, '10', '4000', day(3), 100),
    order('p1', 'o2', tcs, Side.sell, '10', '4100', day(12), 120),
    order('p1', 'o3', infy, Side.buy, '5', '1500', day(14), 50),
    // A typed price too large to value: F2 cannot summarise this portfolio and reports it damaged.
    portfolio('p2', 'Broken practice'),
    order('p2', 'x1', infy, Side.buy, '1', '1500', day(4), 10),
    PaperMark(portfolioId: 'p2', contractKey: infy.key, price: ExactDecimal.parse('100000000000000000'), at: day(5)),
  ]);

  Future<void> bootWithPractice(WidgetTester t, {bool hidden = false}) async {
    await boot(t, hidden: hidden);
    await driveBoth(t, () => host.db.transaction(() => PaperModule.write(host.db, practiceData)));
    final paper = PaperRepository.of(host.runtime).state;
    for (var i = 0; i < 100 && (paper.value.snapshot?.portfolios.length ?? 0) < 2; i++) {
      await t.pump(const Duration(milliseconds: 20));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(paper.value.snapshot?.portfolios.length, 2, reason: 'F2 publishes the written practice data');
    await host.settle(t);
    await t.scrollUntilVisible(find.text('Practice · not real money'), 300, scrollable: find.byType(Scrollable).first);
  }

  testWidgets('practice section renders F2 rows: heading, closed result, missing price, damaged portfolio', (t) async {
    await bootWithPractice(t);
    expect(find.text('Practice · not real money'), findsOneWidget);
    expect(
      find.text('Virtual money from practice portfolios. Never counted in income, spending or investments.'),
      findsOneWidget,
    );
    await t.scrollUntilVisible(find.text('Swing practice'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Closed this month: net ₹997.80 (charges ₹2.20)'), findsOneWidget);
    expect(find.textContaining('3 orders, charges ₹2.70'), findsOneWidget);
    expect(find.textContaining('Open positions: unavailable, a price is missing'), findsOneWidget);
    expect(find.textContaining('virtual cash ₹93,497.30'), findsOneWidget);
    // F2 orders rows by name: the damaged one is above.
    await t.scrollUntilVisible(find.text('Broken practice'), -200, scrollable: find.byType(Scrollable).first);
    expect(find.text(PaperSummary.damagedMessage), findsOneWidget);
    // Never in totals: the real-money lines are exactly the no-practice ones, with no investments net line.
    await t.scrollUntilVisible(row('Income', '₹10,000.00'), -300, scrollable: find.byType(Scrollable).first);
    expect(row('Your spending', '₹1,200.00'), findsOneWidget);
    expect(row('Left over', '₹8,800.00'), findsOneWidget);
    expect(find.textContaining('Net including investments'), findsNothing);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('practice amounts are masked in privacy mode; the unavailable price stays words', (t) async {
    await bootWithPractice(t, hidden: true);
    await t.scrollUntilVisible(find.text('Swing practice'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Closed this month: net ${AmountPrivacy.placeholder}'), findsOneWidget);
    expect(find.textContaining('Open positions: unavailable, a price is missing'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
    await close(t);
  });

  testWidgets('investments section reads F8\'s period summary through the screen model; amounts are masked', (t) async {
    await boot(t);
    await t.scrollUntilVisible(
      row('Charges booked this month', '₹0.00'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Investments · real money'), findsOneWidget);
    expect(find.text('No investment sales booked this month.'), findsOneWidget);
    expect(find.textContaining('only charges entered with an investment'), findsOneWidget);
    expect(find.textContaining('Booked profit / loss before charges'), findsNothing, reason: 'F4\'s own sum is gone');
    expect(find.textContaining(RegExp('short|long|tax', caseSensitive: false)), findsNothing);
    await close(t);
    host = MoreTestHost();
    await boot(t, hidden: true);
    await t.scrollUntilVisible(
      row('Charges booked this month', AmountPrivacy.placeholder),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('₹'), findsNothing);
    await close(t);
  });

  testWidgets('investments with a sale: F8\'s booked and sale-allocated charges, labelled apart, never in the net', (
    t,
  ) async {
    // F8's fixture book: buy 10 @ ₹100 last month (₹100 charges), sell 10 @ ₹150 this month (₹20 charges).
    t.view.physicalSize = const Size(1200, 6000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, previous, '10', '100', fee: 10000),
      Fixture.units(TradeSide.sell, mid, '10', '150', fee: 2000),
    ]);
    await host.boot(
      t,
      route: 'monthly-review?month=$month',
      testRoutes: reviewRoutes,
      withShared: true,
      withGoals: true,
      groups: book.$2.groups,
      accounts: book.$2.accounts,
      categories: book.$2.categories,
      txs: book.$2.txs,
    );
    await host.settle(t);
    await driveBoth(t, () => InvestmentStore(host.db).save(book.$1));
    // The screen's investment read lands after the save: advance both async zones until F8's line is built.
    await t.scrollUntilVisible(find.text('Investments · real money'), 300, scrollable: find.byType(Scrollable).first);
    for (var i = 0; i < 100 && row('Booked profit / loss on sales', '₹500.00').evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 20));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(row('Booked profit / loss on sales', '₹500.00'), findsOneWidget);
    expect(row('Charges booked this month', '₹20.00'), findsOneWidget);
    expect(row('Charges that belong to the sales this month', '₹120.00'), findsOneWidget);
    expect(
      find.text(
        'Buying ₹100.00 · selling ₹20.00 · may include charges paid in earlier months; '
        'not added to any total',
      ),
      findsOneWidget,
    );
    expect(row('After these charges', '₹480.00'), findsOneWidget, reason: 'booked charges only, not ₹380.00');
    expect(find.textContaining(RegExp(r'\b(short|long)[- ]term\b|\btax', caseSensitive: false)), findsNothing);
    await close(t);
  });

  testWidgets('shared money comes from F5\'s month report through the screen model', (t) async {
    await boot(t);
    await t.scrollUntilVisible(find.text('Shared money'), 300, scrollable: find.byType(Scrollable).first);
    for (var i = 0; i < 100 && find.text('No shared money this month.').evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 20));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(find.text('No shared money this month.'), findsOneWidget);
    expect(find.text('No shared balances at month end.'), findsNothing, reason: 'the per-currency interim is gone');
    expect(find.textContaining('shared change'), findsNothing);
    await close(t);
  });

  testWidgets('Home card: no work before Home listens, then the same month as the screen', (t) async {
    await boot(t);
    final model = ReviewCardModel.of(host.runtime);
    expect(model.state.value, isA<HomeCardLoading>());
    await host.settle(t);
    expect(model.state.value, isA<HomeCardLoading>(), reason: 'nothing is read until a listener attaches');
    void listener() {}
    model.state.addListener(listener);
    for (var i = 0; i < 5 && model.state.value is HomeCardLoading; i++) {
      await host.settle(t);
    }
    final ready = model.state.value as HomeCardReady;
    expect(ready.lines.first.label, 'Your spending');
    model.state.removeListener(listener);
    await close(t);
  });

  testWidgets('Home card: a day rollover moves the card to the new month; stopping cancels the timer', (t) async {
    await boot(t);
    var clock = DateTime(2026, 11, 10, 23, 59, 59);
    final timers = <(Duration, void Function())>[];
    final cancelled = <int>[];
    final model = ReviewCardModel(
      host.runtime,
      now: () => clock,
      schedule: (d, f) {
        final i = timers.length;
        timers.add((d, f));
        return _FakeTimer(() => cancelled.add(i));
      },
    );
    void listener() {}
    model.state.addListener(listener);
    for (var i = 0; i < 5 && model.state.value is HomeCardLoading; i++) {
      await host.settle(t);
    }
    expect((model.state.value as HomeCardReady).lines.first.note, 'October');
    expect(timers.last.$1, const Duration(seconds: 2));
    clock = DateTime(2026, 11, 11, 0, 0, 1);
    timers.last.$2();
    final ready = model.state.value as HomeCardReady;
    expect(ready.lines.first.note, 'November');
    expect(ready.asOf, LocalDate(2026, 11, 11));
    final live = timers.length - 1;
    model.state.removeListener(listener);
    expect(cancelled, contains(live), reason: 'no timer runs once Home stops listening');
    await t.runAsync(() async => model.dispose());
    await close(t);
  });
}

class _FakeTimer implements Timer {
  _FakeTimer(this.onCancel);
  final void Function() onCancel;
  bool _active = true;
  @override
  void cancel() {
    _active = false;
    onCancel();
  }

  @override
  bool get isActive => _active;
  @override
  int get tick => 0;
}
