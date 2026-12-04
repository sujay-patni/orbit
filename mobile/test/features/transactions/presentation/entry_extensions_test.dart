// F10 slice C, saving contract item 9: prefill providers and editor actions, through the real editor.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/transactions/presentation/entry/panels/entry_pickers.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../money_harness.dart';

/// A synthetic capture-like provider: one item, resolved through `onSaved`.
class _Items extends EntryPrefillProvider {
  _Items({this.refuse = false});
  final bool refuse;
  final resolved = <String, List<String>>{};
  var loads = 0;

  @override
  String get kind => 'synthetic';

  @override
  Future<EntryPrefill?> load(String id) async {
    loads++;
    if (id != 'item1') return null;
    return const EntryPrefill(
      type: TxType.expense,
      accountId: 'cash',
      amountMinor: 45000,
      note: 'Synthetic shop',
      accountFixed: true,
      source: EntrySource('synthetic', 'item1', 1),
    );
  }

  @override
  Future<void> onSaved(LedgerWriter w, String id, List<String> savedIds) async {
    if (refuse) w.refuse('Synthetic item could not be resolved.');
    resolved[id] = savedIds;
  }
}

String _route(String id) => Uri(path: 'edit/new', queryParameters: {'preset': 'prefill:synthetic:$id'}).toString();

/// Taps Save, then waits for the store write without settling on the busy spinner (as `press` in
/// entry_screen_test.dart does).
Future<void> _save(WidgetTester t, MoneyHarness h, {bool andContinue = false}) async {
  final button = andContinue
      ? find.widgetWithText(OutlinedButton, 'Continue')
      : find.widgetWithText(FilledButton, 'Save');
  await t.ensureVisible(button);
  await t.pump();
  await h.tap(t, button);
  for (var i = 0; i < 100; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await h.settle(t);
}

Future<void> _amount(WidgetTester t, MoneyHarness h, String value) async {
  for (final key in [...value.split(''), 'Done']) {
    await h.tap(t, find.descendant(of: find.byType(AmountPad), matching: find.text(key)).last);
    await t.pump();
  }
  await h.settle(t);
}

void main() {
  testWidgets('a prefill fills the draft, opens on the first empty field and saves once with its source', (t) async {
    final items = _Items();
    final h = MoneyHarness();
    await h.boot(
      t,
      _route('item1'),
      previous: 'txs',
      extensions: EditorExtensions(prefills: [items]),
    );
    expect(find.text('₹ 450.00'), findsOneWidget);
    expect(find.byType(CategoryPanel), findsOneWidget, reason: 'amount and account are filled; category is next');
    // F3 PLAN §7: a prefilled amount is pristine, so the first ⌫ clears it; Close keeps the draft as typed.
    // The 0.5 category panel covers the rows below Category, so close it first.
    await h.tap(t, find.byTooltip('Close').last);
    await h.settle(t);
    await h.tap(t, find.text('Amount').first);
    await h.settle(t);
    final keypad = t.widget<AmountPad>(find.byType(AmountPad));
    expect(keypad.controller.pristine, isTrue);
    await h.tap(t, find.byTooltip('Close').last);
    await h.settle(t);
    await h.tap(t, find.text('Category').first);
    await h.settle(t);
    await h.tap(t, find.text('Food').last);
    await h.settle(t);
    await _save(t, h);
    final saved = h.store.state.txs.single;
    expect((saved.accountId, saved.amount, saved.note, saved.categoryId), ('cash', 45000, 'Synthetic shop', 'food'));
    expect(items.resolved, {
      'item1': [saved.id],
    });
    late final (SourceRecord, List<(String, SourceEntryState)>)? record;
    await t.runAsync(() async => record = await h.store.sourceEntries('synthetic', 'item1'));
    expect(record!.$2, [(saved.id, SourceEntryState.active)]);
    await h.close(t);
  });

  testWidgets('a second save of the same item is refused as already saved; nothing is duplicated', (t) async {
    final items = _Items();
    final h = MoneyHarness();
    await h.boot(
      t,
      _route('item1'),
      previous: 'txs',
      extensions: EditorExtensions(prefills: [items]),
    );
    await h.tap(t, find.text('Food').last);
    await h.settle(t);
    await _save(t, h);
    unawaited(h.nav.newTx(preset: 'prefill:synthetic:item1'));
    await h.settle(t);
    await h.tap(t, find.text('Food').last);
    await h.settle(t);
    await _save(t, h);
    expect(find.textContaining('already saved'), findsOneWidget);
    expect(h.store.state.txs, hasLength(1));
    await h.close(t);
  });

  testWidgets('a refusal in the on-saved step rolls back the entry and keeps the draft', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      _route('item1'),
      previous: 'txs',
      extensions: EditorExtensions(prefills: [_Items(refuse: true)]),
    );
    await h.tap(t, find.text('Food').last);
    await h.settle(t);
    await _save(t, h);
    expect(find.text('Synthetic item could not be resolved.'), findsOneWidget);
    expect(h.store.state.txs, isEmpty);
    expect(find.text('₹ 450.00'), findsOneWidget);
    await h.close(t);
  });

  testWidgets('an unknown item or provider opens an empty editor with a message', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      _route('gone'),
      previous: 'txs',
      extensions: EditorExtensions(prefills: [_Items()]),
    );
    expect(find.textContaining('no longer available'), findsOneWidget);
    expect(h.store.state.txs, isEmpty);
    await h.close(t);
  });

  testWidgets('editor actions show on a saved entry they apply to, and run with it', (t) async {
    Tx? ran;
    final h = MoneyHarness();
    await h.boot(
      t,
      'edit/coffee',
      previous: 'txs',
      data: const OrbitData(
        groups: [],
        accounts: [],
        categories: [],
        recurring: [],
        currencies: [],
        txs: [
          Tx(
            id: 'coffee',
            type: TxType.expense,
            date: 0,
            accountId: 'cash',
            amount: 450,
            categoryId: 'food',
            createdAt: 1,
            updatedAt: 1,
          ),
        ],
      ),
      extensions: EditorExtensions(
        actions: [
          EditorAction(id: 'link', label: 'Link to goal', icon: Icons.flag_outlined, run: (_, e) async => ran = e),
          EditorAction(
            id: 'never',
            label: 'Never shown',
            icon: Icons.block,
            appliesTo: (_) => false,
            run: (_, _) async {},
          ),
        ],
      ),
    );
    expect(find.text('Never shown'), findsNothing);
    await t.ensureVisible(find.text('Link to goal'));
    await t.pump();
    await h.tap(t, find.text('Link to goal'));
    await h.settle(t);
    expect(ran?.id, 'coffee');
    await h.close(t);
  });

  testWidgets('an initially missing prefill still allows the explained manual save', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      '${_route('gone')}&type=income',
      previous: 'txs',
      extensions: EditorExtensions(prefills: [_Items()]),
      categories: const [food, salary],
    );
    expect(find.textContaining('You can still enter the entry yourself'), findsOneWidget);
    await h.tap(t, find.text('Cash').last);
    await h.settle(t);
    await h.tap(t, find.text('Salary').last);
    await h.settle(t);
    await h.tap(t, find.byTooltip('Close').last);
    await h.settle(t);
    await _save(t, h); // empty amount opens the keypad
    await _amount(t, h, '12');
    await _save(t, h);
    expect(h.store.state.txs.single.amount, 1200);
    await t.runAsync(() async => expect(await h.db.select(h.db.entrySources).get(), isEmpty));
    await h.close(t);
  });

  testWidgets('a resolved prefill cannot become a plain save after route restoration loses its provider', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      _route('item1'),
      previous: 'txs',
      extensions: EditorExtensions(prefills: [_Items()]),
    );
    await h.tap(t, find.text('Food').last);
    await h.settle(t);
    h.nav.openTab('more');
    await h.settle(t);
    h.store.editorExtensions = const EditorExtensions();
    h.nav.openTab('money');
    await h.settle(t);
    expect(find.text('₹ 450.00'), findsOneWidget);
    await _save(t, h);
    expect(find.textContaining('Close this screen and review it again'), findsOneWidget);
    expect(h.store.state.txs, isEmpty);
    await t.runAsync(() async => expect(await h.db.select(h.db.entrySources).get(), isEmpty));
    await h.close(t);
  });

  testWidgets('Continue after a successful prefill save starts an ordinary unlinked entry', (t) async {
    final items = _Items();
    final h = MoneyHarness();
    await h.boot(
      t,
      _route('item1'),
      previous: 'txs',
      extensions: EditorExtensions(prefills: [items]),
    );
    await h.tap(t, find.text('Food').last);
    await h.settle(t);
    await _save(t, h, andContinue: true);
    final linked = h.store.state.txs.single.id;
    h.store.editorExtensions = const EditorExtensions();
    await _amount(t, h, '2');
    await _save(t, h);
    expect(h.store.state.txs.map((t) => t.amount).toSet(), {45000, 200});
    expect(items.resolved, {
      'item1': [linked],
    });
    await t.runAsync(() async {
      final record = await h.store.sourceEntries('synthetic', 'item1');
      expect(record!.$1.txIds, [linked]);
    });
    await h.close(t);
  });
}
