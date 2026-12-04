import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/home/presentation/home_card_view.dart';
import 'package:orbit/features/home/presentation/home_catalogue.dart';
import 'package:orbit/features/home/presentation/home_layout.dart';
import 'package:orbit/features/home/presentation/home_screen.dart';

import '../../transactions/money_harness.dart';

class TrackedState extends ValueNotifier<HomeCardState> {
  TrackedState(super.value);
  var subscriptions = 0;
  var stops = 0;

  /// Public view of the protected [hasListeners].
  bool get listening => hasListeners;
  @override
  void addListener(VoidCallback listener) {
    subscriptions++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) stops++;
  }
}

HomeCardSource source(
  String id,
  ValueNotifier<HomeCardState> state, {
  bool practice = false,
  bool hasCard = true,
}) => HomeCardSource(
  id: id,
  title: id,
  open: PushRoute('destination/$id'),
  practice: practice,
  hasCard: hasCard,
  watch: (_) => state,
);

HomeAttention alert(String id, int severity) => HomeAttention(
  id: id,
  text: '$id {amount}',
  severity: severity,
  amount: const HomeAmount(minor: 123456, currency: 'INR'),
  target: PushRoute('fix/$id'),
);

void main() {
  testWidgets('Home opens Edit Home and the chosen built-in quick actions', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'preview',
      preview: const HomeScreen(
        snapshot: GoalsSnapshot(loaded: true),
        ledgerReady: true,
      ),
    );
    for (final type in ['income', 'transfer']) {
      final button = find.byKey(ValueKey('quick:money.$type'));
      await t.ensureVisible(button);
      await t.tap(button);
      await h.settle(t);
      final route = Uri.parse(h.nav.current);
      expect(route.path, 'edit/new');
      expect(route.queryParameters['type'], type);
      h.nav.key.currentState!.pop();
      await h.settle(t);
    }
    await t.tap(find.byTooltip('Edit Home'));
    await h.settle(t);
    expect(h.nav.current, 'home/edit');
    await h.close(t);
  });

  Future<void> body(
    WidgetTester t,
    HomeCardState state, {
    bool hidden = false,
    VoidCallback? retry,
    ValueChanged<HomeTarget>? setup,
    double scale = 1,
  }) => t.pumpWidget(
    MaterialApp(
      theme: orbitTheme(),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: AmountPrivacy(
          hidden: hidden,
          enabled: true,
          toggle: () {},
          child: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: HomeCardBody(
                  state: state,
                  today: LocalDate(2026, 11, 13),
                  onRetry: retry ?? () {},
                  onSetUp: setup ?? (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('loading, unavailable and setup states never invent a zero', (
    t,
  ) async {
    await body(t, const HomeCardLoading());
    expect(find.text('Loading…'), findsOneWidget);
    expect(find.textContaining('0'), findsNothing);
    var retries = 0;
    await body(
      t,
      const HomeCardUnavailable('Figures are unavailable'),
      retry: () => retries++,
    );
    expect(find.text('Figures are unavailable'), findsOneWidget);
    await t.tap(find.text('Retry'));
    expect(retries, 1);
    HomeTarget? opened;
    await body(
      t,
      const HomeCardNotSetUp(
        prompt: 'Set a budget',
        target: PushRoute('budgets'),
      ),
      setup: (v) => opened = v,
    );
    await t.tap(find.text('Set a budget'));
    expect((opened as PushRoute).route, 'budgets');
    expect(find.textContaining('0'), findsNothing);
  });

  testWidgets(
    'three lines, currencies separate, count visible, footer and privacy',
    (t) async {
      final state = HomeCardReady(
        asOf: LocalDate(2026, 10, 31),
        coverage: 'Covers 3 of 4 accounts',
        lines: const [
          HomeLine(
            label: 'To receive',
            value: HomeAmount(minor: 123456, currency: 'INR'),
          ),
          HomeLine(
            label: 'To pay',
            value: HomeAmount(minor: 78901, currency: 'USD'),
          ),
          HomeLine(label: 'Used', value: HomePercent(61)),
          HomeLine(label: 'Fourth line must be dropped', value: HomeCount(7)),
        ],
      );
      await body(t, state);
      expect(find.text('₹1,234.56'), findsOneWidget);
      expect(find.textContaining('789.01'), findsOneWidget);
      expect(find.text('61%'), findsOneWidget);
      expect(find.textContaining('Fourth line'), findsNothing);
      expect(
        find.text('As of 31 Oct · Covers 3 of 4 accounts'),
        findsOneWidget,
      );
      await body(t, state, hidden: true);
      expect(find.text('••••'), findsNWidgets(3));
      expect(find.textContaining('1,234.56'), findsNothing);
      expect(find.textContaining('789.01'), findsNothing);
      expect(find.text('61%'), findsNothing);
      await body(
        t,
        HomeCardReady(
          asOf: LocalDate(2026, 11, 13),
          freshness: 'Synced earlier',
          lines: const [HomeLine(label: 'Pending', value: HomeCount(7))],
        ),
        hidden: true,
      );
      expect(find.text('7'), findsOneWidget);
      expect(find.textContaining('As of'), findsNothing);
      expect(find.textContaining('Synced earlier'), findsNothing);
    },
  );

  testWidgets('paired amounts retain currency and mask both values', (t) async {
    final state = HomeCardReady(
      asOf: LocalDate.today(),
      lines: const [
        HomeLine(
          label: 'Used',
          value: HomeAmountRatio(
            minor: 123456,
            ofMinor: 250000,
            currency: 'INR',
          ),
        ),
      ],
    );
    await body(t, state);
    expect(find.text('₹1,234.56 of ₹2,500.00'), findsOneWidget);
    await body(t, state, hidden: true);
    expect(find.text('•••• of ••••'), findsOneWidget);
    expect(find.textContaining('1,234.56'), findsNothing);
    expect(find.textContaining('2,500'), findsNothing);
  });

  testWidgets(
    'ready destination follows current owner state and falls back to source',
    (t) async {
      final h = MoneyHarness();
      final owner = TrackedState(
        HomeCardReady(
          asOf: LocalDate.today(),
          open: const PushRoute('budgetSetup'),
          lines: const [
            HomeLine(
              label: 'My spending this month',
              value: HomeAmount(minor: 123456, currency: 'INR'),
            ),
          ],
        ),
      );
      await h.boot(
        t,
        'preview',
        preview: HomeScreen(
          snapshot: const GoalsSnapshot(loaded: true),
          ledgerReady: true,
          cards: [HomeCatalogueCard.of(source('test-budget', owner), slot: 10)],
        ),
      );
      await t.ensureVisible(find.text('My spending this month'));
      await t.tap(find.text('My spending this month'));
      await h.settle(t);
      expect(h.nav.current, 'budgetSetup');
      h.nav.key.currentState!.pop();
      await h.settle(t);
      owner.value = HomeCardReady(
        asOf: LocalDate.today(),
        lines: const [HomeLine(label: 'Budget configured')],
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Budget configured'));
      await t.tap(find.text('Budget configured'));
      await h.settle(t);
      expect(h.nav.current, 'destination/test-budget');
      await h.close(t);
      owner.dispose();
    },
  );

  testWidgets(
    'hidden cards still alert; practice is separate; cap, View all and masking',
    (t) async {
      final h = MoneyHarness();
      final real = TrackedState(
        HomeCardReady(
          asOf: LocalDate.today(),
          lines: const [HomeLine(label: 'Hidden private line')],
          attention: [
            alert('real.one', 1),
            alert('real.two', 2),
            alert('real.three', 3),
            alert('real.four', 2),
          ],
        ),
      );
      final paper = TrackedState(
        HomeCardReady(
          asOf: LocalDate.today(),
          lines: const [
            HomeLine(
              label: 'Paper balance',
              value: HomeAmount(minor: 999999, currency: 'INR'),
            ),
          ],
          attention: [alert('paper.should-not-show', 3)],
        ),
      );
      final capture = TrackedState(
        HomeCardReady(
          asOf: LocalDate.today(),
          attention: [alert('capture.review', 3)],
        ),
      );
      final ignored = TrackedState(
        HomeCardReady(
          asOf: LocalDate.today(),
          attention: [alert('paper-only.should-not-show', 3)],
        ),
      );
      await h.boot(
        t,
        'preview',
        preview: HomeScreen(
          snapshot: const GoalsSnapshot(loaded: true),
          ledgerReady: true,
          cards: [
            HomeCatalogueCard.of(source('real', real), slot: 10),
            HomeCatalogueCard.of(
              source('paper', paper, practice: true),
              slot: 60,
            ),
          ],
          attentionSources: [
            source('capture', capture, hasCard: false),
            source('paper-only', ignored, practice: true, hasCard: false),
          ],
        ),
        settings: Settings(
          homeLayout: const HomeLayout(
            cards: ['real', 'paper'],
            hidden: {'real'},
          ).encode(),
        ),
      );
      expect(find.text('Hidden private line'), findsNothing);
      expect(find.text('Practice · not real money'), findsOneWidget);
      expect(find.textContaining('should-not-show'), findsNothing);
      expect(ignored.listening, false);
      expect(find.text('View all (5)'), findsOneWidget);
      expect(find.textContaining('real.one'), findsNothing);
      final texts = t
          .widgetList<Text>(
            find.descendant(
              of: find.byType(HomeAttentionSection),
              matching: find.byType(Text),
            ),
          )
          .map((v) => v.data)
          .whereType<String>()
          .toList();
      expect(texts.take(4), [
        'Needs attention',
        'real.three ₹1,234.56',
        'capture.review ₹1,234.56',
        'real.two ₹1,234.56',
      ]);
      h.hidden.value = true;
      await t.pumpAndSettle();
      expect(find.textContaining('1,234.56'), findsNothing);
      expect(find.textContaining('9,999.99'), findsNothing);
      await t.ensureVisible(find.text('View all (5)'));
      await t.tap(find.text('View all (5)'));
      await t.pumpAndSettle();
      expect(find.text('real.one ••••'), findsOneWidget);
      await t.ensureVisible(find.text('real.three ••••'));
      await t.tap(find.text('real.three ••••'));
      await h.settle(t);
      expect(h.nav.current, 'fix/real.three');
      h.nav.key.currentState!.pop();
      await h.settle(t);
      real.value = HomeCardReady(asOf: LocalDate.today());
      capture.value = HomeCardReady(asOf: LocalDate.today());
      await t.pumpAndSettle();
      expect(find.text('Needs attention'), findsNothing);
      await h.close(t);
      expect(real.listening, false);
      expect(paper.listening, false);
      expect(capture.listening, false);
      for (final state in [real, paper, capture, ignored]) {
        state.dispose();
      }
    },
  );

  testWidgets(
    'source changes refresh one card; Retry resubscribes and tap opens owner',
    (t) async {
      final h = MoneyHarness();
      final first = TrackedState(const HomeCardUnavailable('Try again later'));
      final second = TrackedState(const HomeCardLoading());
      await h.boot(
        t,
        'preview',
        preview: HomeScreen(
          snapshot: const GoalsSnapshot(loaded: true),
          ledgerReady: true,
          cards: [
            HomeCatalogueCard.of(source('first', first), slot: 10),
            HomeCatalogueCard.of(source('second', second), slot: 20),
          ],
        ),
      );
      final before = first.subscriptions;
      final stopped = first.stops;
      final other = second.subscriptions;
      await t.ensureVisible(find.text('Retry'));
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(first.subscriptions, before + 1);
      expect(
        first.stops,
        stopped + 1,
        reason: 'Retry must detach the owner even while attention listens',
      );
      expect(second.subscriptions, other);
      first.value = HomeCardReady(
        asOf: LocalDate.today(),
        lines: const [HomeLine(label: 'Fresh figures')],
      );
      await t.pumpAndSettle();
      expect(find.text('Fresh figures'), findsOneWidget);
      expect(second.subscriptions, other);
      await t.ensureVisible(find.text('Fresh figures'));
      await t.tap(find.text('Fresh figures'));
      await h.settle(t);
      expect(h.nav.current, 'destination/first');
      await h.close(t);
      first.dispose();
      second.dispose();
    },
  );

  testWidgets('card amounts fit 320dp at 200% text', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await body(
      t,
      HomeCardReady(
        asOf: LocalDate(2026, 11, 13),
        lines: const [
          HomeLine(
            label: 'My spending this month',
            value: HomeAmount(minor: 123456789, currency: 'INR'),
          ),
        ],
      ),
      scale: 2,
    );
    expect(t.takeException(), isNull);
  });
}
