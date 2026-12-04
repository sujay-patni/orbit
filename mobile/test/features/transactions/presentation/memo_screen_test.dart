import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/transactions/presentation/memo_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../money_harness.dart';

void main() {
  final date = DateTime(2026, 10, 2, 13, 45).millisecondsSinceEpoch;

  testWidgets(
    'memo draft survives tab recreation and Back discards its bucket',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'memo/day:${LocalDate(2026, 10, 2).epochDay}',
        previous: 'txs',
      );
      await t.enterText(find.byType(TextField).at(0), 'Uncommitted title');
      await t.enterText(find.byType(TextField).at(1), 'Uncommitted body');
      await h.tap(t, find.byTooltip('Pin note'));
      await h.tap(t, find.byTooltip('More options'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Note colour'));
      await t.pumpAndSettle();
      await h.tap(t, find.bySemanticsLabel('Colour 2'));
      await t.pumpAndSettle();
      final bucket = OrbitRouteUiState.of(
        t.element(find.byType(MemoEditScreen)),
      );
      final id = bucket.read<String>('memo.newId');
      final draftDate = bucket.read<int>('memo.date');
      h.nav.openTab('more');
      await t.pumpAndSettle();
      expect(h.store.state.memos, isEmpty);
      h.nav.openTab('money');
      await t.pumpAndSettle();
      expect(find.text('Uncommitted title'), findsOneWidget);
      expect(find.text('Uncommitted body'), findsOneWidget);
      expect(find.text('02.10 (Fri)'), findsOneWidget);
      expect(
        t
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Pin note',
              ),
            )
            .isSelected,
        isTrue,
      );
      final restored = OrbitRouteUiState.of(
        t.element(find.byType(MemoEditScreen)),
      );
      expect(restored.read<String>('memo.newId'), id);
      expect(restored.read<int>('memo.date'), draftDate);
      await h.tap(t, find.byTooltip('Back'));
      await h.settle(t);
      final memo = h.store.state.memos.single;
      expect(
        (memo.id, memo.date, memo.title, memo.text, memo.pinned, memo.color),
        (
          id,
          draftDate,
          'Uncommitted title',
          'Uncommitted body',
          true,
          0xFF5B8DEF.toSigned(32),
        ),
      );
      unawaited(h.nav.push<void>('memo/new'));
      await t.pumpAndSettle();
      expect(find.text('Uncommitted title'), findsNothing);
      expect(
        t
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Pin note',
              ),
            )
            .isSelected,
        isFalse,
      );
      expect(
        OrbitRouteUiState.of(t.element(find.byType(MemoEditScreen))).read<String>('memo.newId'),
        isNot(id),
      );
      await h.close(t);
    },
  );

  testWidgets('new blank note Back does not create a memo; no bottom bar', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'memo/new');
    expect(find.text('Title'), findsOneWidget);
    expect(find.bySemanticsLabel('Money'), findsNothing);
    await h.tap(t, find.byTooltip('Back'));
    await h.settle(t);
    expect(h.store.state.memos, isEmpty);
    expect(h.nav.current, 'home');
    await h.close(t);
  });

  testWidgets(
    'toolbar Back saves trimmed fields with pin and colour, even while amounts hidden',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'memo/new');
      h.hidden.value = true;
      await t.pump();
      await t.enterText(find.byType(TextField).at(0), '  Shopping  ');
      await t.enterText(find.byType(TextField).at(1), '  Bring bags  ');
      await h.tap(t, find.byTooltip('Pin note'));
      await h.tap(t, find.byTooltip('More options'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Note colour'));
      await t.pumpAndSettle();
      await h.tap(t, find.bySemanticsLabel('Colour 2'));
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('Back'));
      await h.settle(t);
      final memo = h.store.state.memos.single;
      expect(
        (memo.title, memo.text, memo.pinned, memo.color),
        ('Shopping', 'Bring bags', true, 0xFF5B8DEF.toSigned(32)),
      );
      expect(h.nav.current, 'home');
      await h.close(t);
    },
  );

  testWidgets(
    'system Back saves existing note with original date; emptying it deletes',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'memo/one',
        data: OrbitData(
          groups: [],
          accounts: [],
          categories: [],
          recurring: [],
          currencies: [],
          txs: [],
          memos: [Memo(id: 'one', date: date, title: 'Old', text: 'Body')],
        ),
      );
      expect(find.text('02.10 (Fri)'), findsOneWidget);
      await t.enterText(find.byType(TextField).at(0), 'Changed');
      await t.binding.handlePopRoute();
      await h.settle(t);
      expect(h.store.state.memos.single.title, 'Changed');
      expect(h.store.state.memos.single.date, date);
      unawaited(h.nav.push<void>('memo/one'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).at(0), ' ');
      await t.enterText(find.byType(TextField).at(1), ' ');
      await h.tap(t, find.byTooltip('Back'));
      await h.settle(t);
      expect(h.store.state.memos, isEmpty);
      await h.close(t);
    },
  );

  testWidgets(
    'day preset creates requested local date and delete confirmation can cancel',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'memo/day:${LocalDate(2026, 10, 2).epochDay}');
      expect(find.text('02.10 (Fri)'), findsOneWidget);
      await t.enterText(find.byType(TextField).at(1), 'Day note');
      await h.tap(t, find.byTooltip('Back'));
      await h.settle(t);
      final memo = h.store.state.memos.single;
      expect(LocalDate.fromEpochMs(memo.date), LocalDate(2026, 10, 2));
      unawaited(h.nav.push<void>('memo/${memo.id}'));
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('Delete note'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Cancel'));
      await t.pumpAndSettle();
      expect(h.store.state.memos, hasLength(1));
      await h.tap(t, find.byTooltip('Delete note'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Delete'));
      await h.settle(t);
      expect(h.store.state.memos, isEmpty);
      expect(h.nav.current, 'home');
      await h.close(t);
    },
  );

  testWidgets('date picker preserves time of existing note', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'memo/one',
      data: OrbitData(
        groups: [],
        accounts: [],
        categories: [],
        recurring: [],
        currencies: [],
        txs: [],
        memos: [Memo(id: 'one', date: date, title: 'Date')],
      ),
    );
    await h.tap(t, find.text('02.10 (Fri)'));
    await t.pumpAndSettle();
    await h.tap(t, find.text('3').last);
    await h.tap(t, find.text('OK'));
    await t.pumpAndSettle();
    await h.tap(t, find.byTooltip('Back'));
    await h.settle(t);
    expect(
      h.store.state.memos.single.date,
      DateTime(2026, 10, 3, 13, 45).millisecondsSinceEpoch,
    );
    await h.close(t);
  });

  testWidgets('memo list empty, pinned ordering and title/body fallback', (
    t,
  ) async {
    String? opened;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MemoList(memos: const [], onOpen: (_) {}),
        ),
      ),
    );
    expect(find.text('No data available.'), findsOneWidget);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MemoList(
            memos: [
              Memo(id: 'new', date: date + 1, title: 'Newest'),
              Memo(id: 'pin', date: date, text: 'Pinned body', pinned: true),
              Memo(id: 'old', date: date - 1, title: 'Old', text: 'Details'),
            ],
            onOpen: (id) => opened = id,
          ),
        ),
      ),
    );
    expect(
      t.getTopLeft(find.text('Pinned body')).dy,
      lessThan(t.getTopLeft(find.text('Newest')).dy),
    );
    expect(find.text('Details'), findsOneWidget);
    await t.tap(find.text('Pinned body'));
    expect(opened, 'pin');
  });

  for (final brightness in Brightness.values) {
    testWidgets('Memo keeps Delete and Pin direct; More options holds Note colour and Help (${brightness.name})', (
      t,
    ) async {
      final theme = orbitTheme(brightness: brightness);
      final h = MoneyHarness();
      await h.boot(
        t,
        'memo/new',
        theme: theme,
        helpTopics: (route) => route.startsWith('memo/') ? 'money-memos' : null,
      );
      expect(find.byTooltip('Note colour'), findsNothing);
      expect(find.byTooltip('Pin note'), findsOneWidget);
      // Unpinned Pin icon follows the theme text colour (white in light before r4).
      Icon pin() => t.widget<Icon>(
        find.descendant(of: find.byTooltip('Pin note'), matching: find.byIcon(Icons.push_pin_outlined)),
      );
      expect(pin().color, theme.colorScheme.onSurface);
      if (brightness == Brightness.dark) expect(pin().color, Palette.text);
      await t.enterText(find.byType(TextField).at(0), 'Draft title');
      await h.tap(t, find.byTooltip('Pin note'));
      await t.pumpAndSettle();
      await h.tap(t, find.byTooltip('More options'));
      await t.pumpAndSettle();
      expect(find.text('Note colour'), findsOneWidget);
      await h.tap(t, find.text('Help'));
      await t.pumpAndSettle();
      expect(h.nav.current, 'help/money-memos');
      h.nav.key.currentState!.pop();
      await t.pumpAndSettle();
      expect(find.text('Draft title'), findsOneWidget);
      expect(t.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.push_pin_outlined)).isSelected, isTrue);
      await h.close(t);
    });
  }
}
