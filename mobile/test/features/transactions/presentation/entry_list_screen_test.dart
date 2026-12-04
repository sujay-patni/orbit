import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/features/transactions/presentation/entry_list_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../money_harness.dart';
import 'transaction_lists_test.dart' show tx, day;

OrbitData data(List<Tx> entries) => OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  recurring: [],
  currencies: [],
  txs: entries,
);

void main() {
  test('entries registry preserves typed arguments and hides the bar', () {
    final args = EntryListArgs(title: 'Food', ids: ['one', 'one', 'missing']);
    final match = RouteTable.match(
      RouteSettings(name: 'entries', arguments: args),
    )!;
    expect(match.$2.arguments, same(args));
    expect(args.ids.length, 2);
    expect(OrbitRoutes.showsBar('entries'), isFalse);
  });

  testWidgets(
    'groups selected entries newest first, skips missing IDs, masks totals and opens entry',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'preview',
        preview: EntryListScreen(
          args: EntryListArgs(
            title: 'Selected food',
            ids: ['one', 'one', 'two', 'missing'],
          ),
        ),
        data: data([
          tx('two', day.minusDays(1)),
          tx('one', day),
          tx('other', day),
        ]),
      );
      await t.pumpAndSettle();
      expect(find.text('2 entries'), findsOneWidget);
      expect(find.byType(DayHeader), findsNWidgets(2));
      expect(t.widgetList<TxRow>(find.byType(TxRow)).map((r) => r.t.id), [
        'one',
        'two',
      ]);
      expect(find.text('Total (INR)'), findsOneWidget);
      h.hidden.value = true;
      await t.pumpAndSettle();
      expect(find.text(AmountPrivacy.placeholder), findsWidgets);
      expect(find.text('₹2.00'), findsNothing);
      await t.tap(find.text('one'));
      await t.pumpAndSettle();
      expect(h.nav.current, 'edit/one');
    },
  );

  testWidgets('ledger deletion refreshes the selection to empty', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'preview',
      preview: EntryListScreen(
        args: EntryListArgs(title: 'Food', ids: ['one']),
      ),
      data: data([tx('one', day)]),
    );
    expect(find.text('1 entry'), findsOneWidget);
    await t.runAsync(() => h.store.deleteTx('one'));
    await h.settle(t);
    expect(find.text('No entries'), findsOneWidget);
    expect(find.byType(TxRow), findsNothing);
  });

  testWidgets('missing arguments are safe', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'preview', preview: const EntryListScreen());
    expect(find.text('No entries'), findsOneWidget);
  });

  testWidgets('entry list fits a narrow phone at 200 percent text', (t) async {
    final h = MoneyHarness();
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await h.boot(
      t,
      'preview',
      preview: EntryListScreen(
        args: EntryListArgs(title: 'Selected food', ids: ['one']),
      ),
      textScale: 2,
      data: data([tx('one', day)]),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('currency totals and day headings stay in account currency', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'preview',
      preview: EntryListScreen(
        args: EntryListArgs(title: 'Selected', ids: ['one', 'usd']),
      ),
      data: data([
        tx('one', day),
        tx('usd', day).copyWith(accountId: 'bank', amount: 250),
      ]),
    );
    await t.runAsync(() => h.store.saveAccount(bank.copyWith(currency: 'USD')));
    await h.settle(t);
    expect(find.text('Total (INR)'), findsOneWidget);
    expect(find.text('Total (USD)'), findsOneWidget);
    final headers = t.widgetList<DayHeader>(find.byType(DayHeader));
    expect(headers.map((h) => h.currency), ['INR', 'USD']);
    expect(headers.map((h) => h.expense), [100, 250]);
    expect(find.text(r'$2.50'), findsWidgets);
  });
}
