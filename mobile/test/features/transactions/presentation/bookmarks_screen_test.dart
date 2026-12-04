import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../money_harness.dart';

const bookmark = Bookmark(
  id: 'template',
  type: TxType.expense,
  accountId: 'cash',
  amount: 12345,
  categoryId: 'food',
  sortOrder: 0,
);

void main() {
  testWidgets('empty bookmark help and Back', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'bookmarks');
    expect(find.text('How to register Bookmark?'), findsOneWidget);
    expect(find.byTooltip('Remove bookmark'), findsNothing);
    await h.tap(t, find.byTooltip('Back'));
    await h.settle(t);
    expect(h.nav.current, 'home');
    await h.close(t);
  });

  testWidgets(
    'data masks amount; selection from entry returns chosen bookmark',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'bookmarks',
        previous: 'edit/new',
        data: const OrbitData(
          groups: [],
          accounts: [],
          categories: [],
          recurring: [],
          currencies: [],
          txs: [],
          bookmarks: [bookmark],
        ),
      );
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Cash'), findsOneWidget);
      expect(find.textContaining('123.45'), findsOneWidget);
      h.hidden.value = true;
      await t.pumpAndSettle();
      expect(find.text('••••'), findsOneWidget);
      expect(find.textContaining('123.45'), findsNothing);
      await h.tap(t, find.text('Food'));
      await h.settle(t);
      // The real editor beneath consumes the hand-off once and fills its draft.
      expect(h.store.chosenBookmark.value, isNull);
      expect(h.nav.current, 'edit/new');
      h.hidden.value = false;
      await h.settle(t);
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Cash'), findsOneWidget);
      expect(find.textContaining('123.45'), findsOneWidget);
      await h.close(t);
    },
  );

  testWidgets('selection outside entry opens encoded template preset', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'bookmarks',
      data: const OrbitData(
        groups: [],
        accounts: [],
        categories: [],
        recurring: [],
        currencies: [],
        txs: [],
        bookmarks: [bookmark],
      ),
    );
    await h.tap(t, find.text('Food'));
    await h.settle(t);
    expect(Uri.parse(h.nav.current).path, 'edit/new');
    expect(Uri.parse(h.nav.current).queryParameters['preset'], 'bm:template');
    expect(h.store.chosenBookmark.value, isNull);
    await h.close(t);
  });

  testWidgets(
    'remove confirmation cancels or deletes; nullable amount omitted',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'bookmarks',
        data: const OrbitData(
          groups: [],
          accounts: [],
          categories: [],
          recurring: [],
          currencies: [],
          txs: [],
          bookmarks: [
            Bookmark(
              id: 'blank',
              type: TxType.income,
              accountId: null,
              amount: null,
              note: 'Template',
              sortOrder: 0,
            ),
          ],
        ),
      );
      h.hidden.value = true;
      await t.pump();
      expect(find.text('••••'), findsNothing);
      await h.tap(t, find.byTooltip('Remove bookmark'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Cancel'));
      await t.pumpAndSettle();
      expect(h.store.state.bookmarks, hasLength(1));
      await h.tap(t, find.byTooltip('Remove bookmark'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Delete'));
      await h.settle(t);
      expect(h.store.state.bookmarks, isEmpty);
      await h.close(t);
    },
  );
}
