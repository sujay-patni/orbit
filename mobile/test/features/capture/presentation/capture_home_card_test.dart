// DESIGN-OVERHAUL §3.6 (F7 step 3b): Capture's Home card, its lines, the one-time quick-action offer, and
// contrast at 360 dp and text scale 1.3. Synthetic data only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/capture/data/capture_reads.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_home_card.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/home/presentation/home_catalogue.dart';
import 'package:orbit/features/home/presentation/home_layout.dart';
import 'package:orbit/features/home/presentation/home_screen.dart';

import '../../transactions/money_harness.dart';

final _now = DateTime(2026, 12, 4, 15);

ParsedPayment _payment(String? merchant, int minor, {PaymentDirection direction = PaymentDirection.debit}) =>
    ParsedPayment(
      providerId: 'hdfc',
      direction: direction,
      kind: direction == PaymentDirection.debit ? PaymentKind.expense : PaymentKind.income,
      amount: minor,
      account: const AccountHint(issuer: 'hdfc', kind: AccountKind.card, last4: '4321'),
      counterparty: merchant,
      occurredAt: _now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
    );

CaptureHomeSummary _pending({int open = 3}) => CaptureHomeSummary(
  open: open,
  unread: 1,
  savedThisMonth: 12,
  lastCaptureAt: _now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
  latest: [
    _payment('Sample Mart', 45000),
    _payment(null, 120000, direction: PaymentDirection.credit),
  ].take(open).toList(),
);

const _caughtUp = CaptureHomeSummary(open: 0, unread: 0, savedThisMonth: 0);

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

HomeCardSource _source(ValueNotifier<HomeCardState> state) =>
    HomeCardSource(id: 'capture', title: 'Capture', open: const PushRoute('capture'), watch: (_) => state);

HomeQuickActionEntry _review(HomeCardSource source) => HomeQuickActionEntry(
  const HomeQuickAction(
    id: 'capture.review',
    label: 'Review captures',
    icon: Icons.move_to_inbox_outlined,
    target: PushRoute('capture'),
  ),
  byDefault: true,
  requiresReadySource: source,
  offerOnce: true,
);

const _income = HomeQuickActionEntry(
  HomeQuickAction(id: 'money.income', label: 'Income', icon: Icons.south_west, target: PushRoute('edit/new')),
  byDefault: true,
);

HomeQuickActionEntry _plain(String id) =>
    HomeQuickActionEntry(HomeQuickAction(id: id, label: id, icon: Icons.circle_outlined, target: PushRoute(id)));

const HomeCardState _off = HomeCardNotSetUp(prompt: 'Set up Capture', target: PushRoute('capture/setup'));

void main() {
  group('lines', () {
    test('pending: count line, then the newest two payments with signed amounts', () {
      final card = CaptureHomeCard.ready(_pending(), _now);
      expect(card.lines.length, 3);
      final count = card.lines[0];
      expect((count.label, (count.value! as HomeCount).count, count.note), ('To review', 3, '12 saved this month'));
      final mart = card.lines[1];
      expect((mart.label, mart.tone, mart.note), ('Sample Mart', HomeTone.bad, 'Card · Today'));
      expect(((mart.value! as HomeAmount).minor, (mart.value! as HomeAmount).currency), (-45000, 'INR'));
      final credit = card.lines[2];
      expect(
        (credit.label, credit.tone, (credit.value! as HomeAmount).minor),
        ('Money received', HomeTone.good, 120000),
      );
      // Labels never carry a figure; Home formats and masks the values.
      for (final line in card.lines) {
        expect(line.label, isNot(contains('₹')));
      }
      expect(card.attention.map((a) => a.id), ['capture.review', 'capture.unread']);
      expect(card.attention.first.text, '3 captured payments to review');
    });

    test('one pending payment', () {
      final card = CaptureHomeCard.ready(_pending(open: 1), _now);
      expect(card.lines.length, 2);
      expect(card.attention.first.text, '1 captured payment to review');
    });

    test('nothing pending: all caught up with the last capture time', () {
      final card = CaptureHomeCard.ready(
        CaptureHomeSummary(
          open: 0,
          unread: 0,
          savedThisMonth: 4,
          lastCaptureAt: _now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
        ),
        _now,
      );
      expect(card.lines.single.label, 'All caught up');
      expect(card.lines.single.note, 'Last capture 2 h ago · 4 saved this month');
      expect(card.attention, isEmpty);
      expect(CaptureHomeCard.ready(_caughtUp, _now).lines.single.note, 'Nothing captured yet');
    });

    test('relative times and days', () {
      int ms(Duration d) => _now.subtract(d).millisecondsSinceEpoch;
      expect(CaptureHomeCard.ago(ms(const Duration(seconds: 20)), _now), 'just now');
      expect(CaptureHomeCard.ago(ms(const Duration(minutes: 5)), _now), '5 min ago');
      expect(CaptureHomeCard.ago(ms(const Duration(days: 1, hours: 1)), _now), '1 day ago');
      expect(CaptureHomeCard.ago(ms(const Duration(days: 3)), _now), '3 days ago');
      expect(CaptureHomeCard.ago(ms(const Duration(days: 10)), _now), 'on 24 Nov');
      expect(CaptureHomeCard.day(ms(const Duration(hours: 20)), _now), 'Yesterday');
      expect(CaptureHomeCard.day(DateTime(2025, 12, 30).millisecondsSinceEpoch, _now), '30 Dec 2025');
    });
  });

  test('the catalogue has the Capture card at slot 3, only when ready, in the Capture module', () {
    final card = HomeCatalogue.cards.singleWhere((c) => c.id == 'capture');
    expect((card.slot, card.onlyWhenReady, card.module?.id, card.source), (3, true, 'capture', CaptureHomeCard.source));
    expect(HomeCatalogue.cards.where((c) => c.id != 'capture').every((c) => c.slot > card.slot), isTrue);
    expect(HomeCatalogue.attentionOnly, isEmpty, reason: 'attention now comes with the card');
    final action = HomeCatalogue.actions.singleWhere((a) => a.action.id == 'capture.review');
    expect((action.byDefault, action.offerOnce, action.requiresReadySource), (true, true, CaptureHomeCard.source));
  });

  Future<MoneyHarness> home(
    WidgetTester t,
    ValueNotifier<HomeCardState> state, {
    Settings settings = const Settings(),
    ThemeData? theme,
    double textScale = 1,
    List<HomeQuickActionEntry>? actions,
  }) async {
    final source = _source(state);
    final h = MoneyHarness();
    await h.boot(
      t,
      'preview',
      theme: theme,
      textScale: textScale,
      settings: settings,
      preview: HomeScreen(
        snapshot: const GoalsSnapshot(loaded: true),
        ledgerReady: true,
        cards: [HomeCatalogueCard.of(source, slot: 3, onlyWhenReady: true)],
        actions: actions ?? [_income, _review(source)],
        attentionSources: const [],
      ),
    );
    return h;
  }

  final card = find.byKey(const ValueKey('home.card:capture'));
  Finder inCard(String text) => find.descendant(of: card, matching: find.text(text));

  testWidgets('Capture off or loading: no card, no quick action; on: the card, attention and tap to the inbox', (
    t,
  ) async {
    final state = ValueNotifier<HomeCardState>(_off);
    addTearDown(state.dispose);
    final h = await home(t, state);
    expect(find.text('Capture'), findsNothing);
    expect(find.text('Set up Capture'), findsNothing);
    expect(find.byKey(const ValueKey('quick:capture.review')), findsNothing);

    state.value = const HomeCardLoading();
    await t.pumpAndSettle();
    expect(find.text('Capture'), findsNothing);
    expect(find.text('Loading…'), findsNothing);

    state.value = CaptureHomeCard.ready(_caughtUp, _now);
    await t.pumpAndSettle();
    expect(inCard('Capture'), findsOneWidget);
    expect(inCard('All caught up'), findsOneWidget);
    expect(find.text('Needs attention'), findsNothing);
    expect(find.byKey(const ValueKey('quick:capture.review')), findsOneWidget);

    state.value = CaptureHomeCard.ready(_pending(), _now);
    await t.pumpAndSettle();
    expect(inCard('To review'), findsOneWidget);
    expect(inCard('3'), findsOneWidget);
    expect(inCard('Sample Mart'), findsOneWidget);
    expect(inCard('−₹450.00'), findsOneWidget);
    expect(inCard('₹1,200.00'), findsOneWidget);
    expect(find.text('3 captured payments to review'), findsOneWidget);
    expect(find.text("1 message Orbit couldn't read"), findsOneWidget);

    // Home's privacy mask covers the amounts; counts stay.
    h.hidden.value = true;
    await t.pumpAndSettle();
    expect(find.textContaining('450'), findsNothing);
    expect(find.textContaining('1,200'), findsNothing);
    expect(inCard('3'), findsOneWidget);

    await t.ensureVisible(inCard('Capture'));
    await t.tap(inCard('Capture'));
    await h.settle(t);
    expect(h.nav.current, 'capture');
    await h.close(t);
  });

  testWidgets('Home net worth is unchanged and above the Capture card', (t) async {
    final state = ValueNotifier<HomeCardState>(CaptureHomeCard.ready(_pending(), _now));
    addTearDown(state.dispose);
    final h = await home(t, state);
    expect(find.text('Net worth'), findsOneWidget);
    expect(t.getRect(inCard('Capture')).top, greaterThan(t.getRect(find.text('Net worth')).bottom));
    await h.close(t);
  });

  for (final brightness in Brightness.values) {
    testWidgets('card text keeps 4.5:1 at 360 dp and text scale 1.3 (${brightness.name})', (t) async {
      t.view.physicalSize = const Size(360, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      final state = ValueNotifier<HomeCardState>(CaptureHomeCard.ready(_pending(), _now));
      addTearDown(state.dispose);
      final h = await home(t, state, theme: theme, textScale: 1.3);
      expect(t.takeException(), isNull);
      final texts = t.widgetList<Text>(find.descendant(of: card, matching: find.byType(Text))).toList();
      expect(
        texts.map((x) => x.data),
        containsAll(['Capture', 'To review', 'Sample Mart', '−₹450.00', 'Card · Today']),
      );
      for (final text in texts) {
        final color = text.style?.color ?? DefaultTextStyle.of(t.element(find.byWidget(text))).style.color!;
        for (final background in [scheme.surface, scheme.surfaceContainerLow]) {
          expect(_contrast(color, background), greaterThanOrEqualTo(4.5), reason: '"${text.data}" on $background');
        }
      }
      expect(t.getRect(card).right, lessThanOrEqualTo(360));
      await h.close(t);
    });
  }

  group('quick action offered once to a saved list', () {
    String saved(List<String> actions, {Set<String> offered = const {}}) =>
        HomeLayout(actions: actions, offered: offered).encode();

    testWidgets('added to a saved list with room when Capture is ready, then never again', (t) async {
      final state = ValueNotifier<HomeCardState>(_off);
      addTearDown(state.dispose);
      final h = await home(t, state, settings: Settings(homeLayout: saved(['money.income'])));
      expect(HomeLayout.decode(h.runtime.settings.value.homeLayout).actions, ['money.income'], reason: 'not while off');

      state.value = CaptureHomeCard.ready(_caughtUp, _now);
      await h.settle(t);
      var layout = HomeLayout.decode(h.runtime.settings.value.homeLayout);
      expect(layout.actions, ['money.income', 'capture.review']);
      expect(layout.offered, {'capture.review'});
      expect(find.byKey(const ValueKey('quick:capture.review')), findsOneWidget);

      // The person removes it in Edit Home: it stays removed.
      await t.runAsync(
        () => h.store.updateSettings(
          h.runtime.settings.value.copyWith(homeLayout: saved(['money.income'], offered: {'capture.review'})),
        ),
      );
      await h.settle(t);
      state.value = CaptureHomeCard.ready(_pending(), _now);
      await h.settle(t);
      layout = HomeLayout.decode(h.runtime.settings.value.homeLayout);
      expect(layout.actions, ['money.income']);
      expect(find.byKey(const ValueKey('quick:capture.review')), findsNothing);
      await h.close(t);
    });

    testWidgets('a full saved list is never changed', (t) async {
      final state = ValueNotifier<HomeCardState>(CaptureHomeCard.ready(_caughtUp, _now));
      addTearDown(state.dispose);
      final full = ['money.income', 'a', 'b', 'c'];
      final actions = [_income, _plain('a'), _plain('b'), _plain('c'), _review(_source(state))];
      final h = await home(
        t,
        state,
        settings: Settings(homeLayout: saved(full)),
        actions: actions,
      );
      await h.settle(t);
      final layout = HomeLayout.decode(h.runtime.settings.value.homeLayout);
      expect(layout.actions, full);
      expect(layout.offered, {'capture.review'}, reason: 'offered once, even when there was no room');
      await h.close(t);
    });

    testWidgets('the default list is left alone and already shows the action', (t) async {
      final state = ValueNotifier<HomeCardState>(CaptureHomeCard.ready(_caughtUp, _now));
      addTearDown(state.dispose);
      final h = await home(t, state);
      await h.settle(t);
      expect(h.runtime.settings.value.homeLayout, '');
      expect(find.byKey(const ValueKey('quick:capture.review')), findsOneWidget);
      await h.close(t);
    });
  });
}
