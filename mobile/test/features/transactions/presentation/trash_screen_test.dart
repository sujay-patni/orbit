import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../money_harness.dart';

Tx tx(String id, {String note = '', String type = TxType.expense}) => Tx(
  id: id,
  type: type,
  date: DateTime.now().millisecondsSinceEpoch,
  accountId: 'cash',
  toAccountId: type == TxType.transfer ? 'bank' : null,
  amount: 12345,
  categoryId: type == TxType.transfer ? null : 'food',
  note: note,
  createdAt: 1,
  updatedAt: 1,
);

class WholeTrade extends LedgerGuards {
  @override
  Future<Set<String>> restoreOnlyAsWhole() async => {'trade'};
}

void main() {
  testWidgets(
    'corrupt rows skipped; local-day expiry and title fallback retained',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'trash');
      final today = LocalDate.today();
      final fallback = Tx(
        id: 'fallback',
        type: TxType.expense,
        date: today.startOfDayEpochMs,
        accountId: 'cash',
        amount: 100,
        createdAt: 1,
        updatedAt: 1,
      );
      await t.runAsync(
        () => h.store.dao.putTrashRows([
          TrashedTx(
            id: 'broken',
            json: '{broken',
            deletedAt: today.startOfDayEpochMs,
          ),
          TrashedTx(
            id: fallback.id,
            json: jsonEncode(Backup.txJson(fallback)),
            deletedAt: today.minusDays(29).startOfDayEpochMs,
          ),
        ]),
      );
      await h.settle(t);
      // Use the configured uncategorised label when it is nonblank.
      expect(
        find.text(
          h.store.state.categoryLabel(null).isEmpty ? 'Entry' : h.store.state.categoryLabel(null),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('removed soon'), findsOneWidget);
      expect(h.store.trash, hasLength(2));
      await h.tap(t, find.text('Restore all'));
      await h.settle(t);
      expect(h.store.state.txs.single.id, fallback.id);
      expect(h.store.trash.single.id, 'broken');
      expect(find.text('The recycle bin is empty.'), findsOneWidget);
      await h.close(t);
    },
  );

  testWidgets('empty trash and Back', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'trash');
    expect(find.text('The recycle bin is empty.'), findsOneWidget);
    expect(find.text('Restore all'), findsNothing);
    await h.tap(t, find.byTooltip('Back'));
    await h.settle(t);
    expect(h.nav.current, 'home');
    await h.close(t);
  });

  testWidgets('data, hidden amounts and single restore', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'trash',
      data: OrbitData(
        groups: [],
        accounts: [],
        categories: [],
        recurring: [],
        currencies: [],
        txs: [tx('one')],
      ),
    );
    await t.runAsync(() => h.store.deleteTx('one'));
    await h.settle(t);
    expect(find.text('Food'), findsOneWidget);
    expect(find.textContaining('30 days left'), findsOneWidget);
    expect(find.textContaining('123.45'), findsOneWidget);
    h.hidden.value = true;
    await t.pumpAndSettle();
    expect(find.text('••••'), findsOneWidget);
    await h.tap(t, find.text('Food'));
    await t.pumpAndSettle();
    await h.tap(t, find.text('Restore'));
    await h.settle(t);
    expect(h.store.state.txs.single.id, 'one');
    expect(h.store.trash, isEmpty);
    await h.close(t);
  });

  testWidgets('permanent delete uses selected row and transfer title', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'trash',
      data: OrbitData(
        groups: [],
        accounts: [],
        categories: [],
        recurring: [],
        currencies: [],
        txs: [
          tx('one', type: TxType.transfer),
          tx('two', note: 'Coffee'),
        ],
      ),
    );
    await t.runAsync(() => h.store.deleteTxs(['one', 'two']));
    await h.settle(t);
    expect(find.text('Cash → Bank'), findsOneWidget);
    await h.tap(t, find.text('Cash → Bank'));
    await t.pumpAndSettle();
    await h.tap(t, find.text('Delete for good'));
    await h.settle(t);
    expect(h.store.trash.single.id, 'two');
    expect(h.store.state.txs, isEmpty);
    await h.close(t);
  });

  testWidgets('empty bin confirmation cancels and then deletes all', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'trash',
      data: OrbitData(
        groups: [],
        accounts: [],
        categories: [],
        recurring: [],
        currencies: [],
        txs: [tx('one'), tx('two')],
      ),
    );
    await t.runAsync(() => h.store.deleteTxs(['one', 'two']));
    await h.settle(t);
    await h.tap(t, find.text('Empty'));
    await t.pumpAndSettle();
    expect(
      find.text("2 entries will be deleted for good. This can't be undone."),
      findsOneWidget,
    );
    await h.tap(t, find.text('Cancel'));
    await t.pumpAndSettle();
    expect(h.store.trash, hasLength(2));
    await h.tap(t, find.text('Empty'));
    await t.pumpAndSettle();
    await h.tap(t, find.widgetWithText(TextButton, 'Empty').last);
    await h.settle(t);
    expect(h.store.trash, isEmpty);
    await h.close(t);
  });

  testWidgets('restore all respects whole-trade guard', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'trash',
      data: OrbitData(
        groups: [],
        accounts: [],
        categories: [],
        recurring: [],
        currencies: [],
        txs: [tx('trade'), tx('plain')],
      ),
      guards: WholeTrade(),
    );
    await t.runAsync(() => h.store.deleteTxs(['trade', 'plain']));
    await h.settle(t);
    await h.tap(t, find.text('Restore all'));
    await h.settle(t);
    expect(h.store.state.txs.single.id, 'plain');
    expect(h.store.trash.single.id, 'trade');
    await h.close(t);
  });
}
