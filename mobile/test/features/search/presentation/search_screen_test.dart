import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/search/data/saved_search.dart';
import 'package:orbit/features/search/data/saved_search_repository.dart';
import 'package:orbit/features/search/presentation/search_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';

import '../../transactions/money_harness.dart';

final now = DateTime.now();
Tx tx(
  String id,
  int amount, {
  String type = TxType.expense,
  String account = 'cash',
}) => Tx(
  id: id,
  type: type,
  date: DateTime(now.year, now.month, now.day, 13, 45).millisecondsSinceEpoch,
  accountId: account,
  categoryId: type == TxType.expense ? 'food' : null,
  amount: amount,
  note: id,
  createdAt: 1,
  updatedAt: 1,
);
OrbitData seed() => OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  currencies: [],
  recurring: [],
  txs: [
    tx('Coffee beans', 450),
    tx('Coffee shop', 300, account: 'bank'),
    tx('Salary', 900000, type: TxType.income),
  ],
);

Finder get searchField => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == 'Search transactions',
);
Finder labelled(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);
OrbitRouteUiState bucket(WidgetTester t) => OrbitRouteUiState.of(t.element(find.byType(SearchScreen)));

Future<void> type(WidgetTester t, MoneyHarness h, String text) async {
  await t.enterText(searchField, text);
  await t.pump(const Duration(milliseconds: 200));
  await h.settle(t);
}

Future<void> tapText(WidgetTester t, MoneyHarness h, String text) async {
  await h.tap(t, find.text(text).last);
  await h.settle(t);
}

Future<List<SavedSearch>> presets(WidgetTester t, MoneyHarness h) async =>
    (await t.runAsync(() => SavedSearchRepository.of(h.runtime).all()))!;

void main() {
  testWidgets('debounced text evaluates real ledger rows and opens a hit', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'search', previous: 'txs', data: seed());
    expect(find.text('Search transactions or choose filters.'), findsOneWidget);
    await t.enterText(searchField, 'coffee');
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('Searching…'), findsOneWidget, reason: 'debounce pending');
    await t.pump(const Duration(milliseconds: 200));
    await h.settle(t);
    expect(find.text('2 transactions'), findsOneWidget);
    expect(find.text('Text: coffee · Remove'), findsOneWidget);
    await type(t, h, 'coffee shop');
    expect(find.text('1 transaction'), findsOneWidget);
    await tapText(t, h, 'Coffee shop');
    expect(h.nav.current, startsWith('edit/'));
    await h.close(t);
  });

  testWidgets('q hand-off applies once; text and query survive tab return', (
    t,
  ) async {
    final h = MoneyHarness();
    final q = SavedSearchCodec.encode(
      const TransactionQuery(types: {TxType.income}),
    );
    await h.boot(
      t,
      Uri(path: 'search', queryParameters: {'q': q}).toString(),
      previous: 'txs',
      data: seed(),
    );
    expect(find.text('Type: Income · Remove'), findsOneWidget);
    expect(find.text('1 transaction'), findsOneWidget);
    await tapText(t, h, 'Type: Income · Remove');
    await type(t, h, 'beans');
    h.nav.openTab('more');
    await t.pumpAndSettle();
    h.nav.openTab('money');
    await h.settle(t);
    expect(find.text('Type: Income · Remove'), findsNothing);
    expect(t.widget<TextField>(searchField).controller!.text, 'beans');
    expect(find.text('1 transaction'), findsOneWidget);
    expect(bucket(t).read<String>('search.text'), 'beans');
    await h.close(t);
  });

  testWidgets(
    'filters keep invalid drafts open, Cancel keeps applied, Apply narrows',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'search', previous: 'txs', data: seed());
      await type(t, h, 'coffee');
      await tapText(t, h, 'Filters');
      await t.enterText(labelled('Start date (YYYY-MM-DD)'), '2026-13-40');
      await t.pump();
      await tapText(t, h, 'Apply');
      expect(find.text('Use YYYY-MM-DD for start date.'), findsOneWidget);
      expect(find.text('Transaction filters'), findsOneWidget);
      await tapText(t, h, 'Cancel');
      expect(find.text('2 transactions'), findsOneWidget);
      await tapText(t, h, 'Filters');
      await tapText(t, h, 'Account: All');
      await tapText(t, h, 'Bank');
      await tapText(t, h, 'Apply');
      expect(find.text('Account: Bank · Remove'), findsOneWidget);
      expect(find.text('1 transaction'), findsOneWidget);
      await tapText(t, h, 'Clear all');
      expect(t.widget<TextField>(searchField).controller!.text, '');
      expect(
        find.text('Search transactions or choose filters.'),
        findsOneWidget,
      );
      expect(h.store.state.txs, hasLength(3));
      await h.close(t);
    },
  );

  testWidgets(
    'saved searches save, conflict-replace, load, modify, rename and delete',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'search', previous: 'txs', data: seed());
      await type(t, h, 'coffee');
      await tapText(t, h, 'Save search');
      await t.enterText(labelled('Name'), 'Coffee');
      await t.pump();
      await tapText(t, h, 'Save');
      expect(find.text('Coffee'), findsWidgets);
      expect((await presets(t, h)).single.name, 'Coffee');

      await type(t, h, 'salary');
      expect(find.text('Coffee · Modified'), findsOneWidget);
      await tapText(t, h, 'Save search');
      await t.enterText(labelled('Name'), 'coffee');
      await t.pump();
      await tapText(t, h, 'Save');
      expect(find.text('Replace saved search?'), findsOneWidget);
      await tapText(t, h, 'Replace');
      final replaced = (await presets(t, h)).single;
      expect(replaced.name, 'coffee');
      expect(
        (SavedSearchCodec.decode(
          replaced.queryJson,
        ) as SupportedSearch).query.text,
        'salary',
      );

      await tapText(t, h, 'Clear all');
      await tapText(t, h, 'Saved searches');
      await tapText(t, h, 'Load');
      expect(t.widget<TextField>(searchField).controller!.text, 'salary');
      expect(find.text('1 transaction'), findsOneWidget);

      await tapText(t, h, 'Saved searches');
      await tapText(t, h, 'Rename');
      await t.enterText(labelled('Name'), 'Pay');
      await t.pump();
      await tapText(t, h, 'Save');
      expect((await presets(t, h)).single.name, 'Pay');
      await tapText(t, h, 'Delete');
      await tapText(t, h, 'Cancel');
      expect(await presets(t, h), hasLength(1));
      await tapText(t, h, 'Delete');
      await tapText(t, h, 'Delete');
      expect(await presets(t, h), isEmpty);
      expect(find.text('No saved searches yet.'), findsOneWidget);
      await tapText(t, h, 'Close');
      expect(h.store.state.txs, hasLength(3), reason: 'presets only');
      await h.close(t);
    },
  );

  testWidgets('dataset replacement clears query, text and current preset', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'search', previous: 'txs', data: seed());
    await type(t, h, 'coffee');
    await tapText(t, h, 'Save search');
    await t.enterText(labelled('Name'), 'Coffee');
    await t.pump();
    await tapText(t, h, 'Save');
    expect(find.text('Coffee'), findsWidgets);
    h.runtime.datasetGeneration.value++;
    await h.settle(t);
    expect(t.widget<TextField>(searchField).controller!.text, '');
    expect(find.text('Search transactions or choose filters.'), findsOneWidget);
    expect(find.text('Update'), findsNothing);
    expect(bucket(t).read<String>('saved.currentId'), isNull);
    await h.close(t);
  });

  testWidgets('search results, criteria and presets fit 360dp at 3x text', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final h = MoneyHarness();
    await h.boot(t, 'search', previous: 'txs', data: seed(), textScale: 3);
    await type(t, h, 'coffee');
    expect(find.text('2 transactions'), findsOneWidget);
    expect(find.text('Text: coffee · Remove'), findsOneWidget);
    expect(t.takeException(), isNull);
    await h.close(t);
  });

  double contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
  }

  for (final brightness in Brightness.values) {
    testWidgets('Search notice uses onSurfaceVariant, and errors use error, in ${brightness.name} theme', (t) async {
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      final dark = brightness == Brightness.dark;
      final h = MoneyHarness();
      await h.boot(t, 'search', previous: 'txs', data: seed(), theme: theme);
      final hint = t.widget<Text>(find.text('Search transactions or choose filters.'));
      expect(hint.style?.color, scheme.onSurfaceVariant);
      expect(contrast(hint.style!.color!, scheme.surface), greaterThanOrEqualTo(4.5));
      if (dark) expect(hint.style?.color, Palette.textDim);
      await h.close(t);

      final broken = MoneyHarness();
      await broken.boot(
        t,
        Uri(path: 'search', queryParameters: {'q': 'not-a-search'}).toString(),
        previous: 'txs',
        data: seed(),
        theme: theme,
      );
      final issue = t.widget<Text>(find.text('Search criteria could not be loaded. Choose filters to continue.'));
      expect(issue.style?.color, scheme.error);
      expect(contrast(issue.style!.color!, scheme.surface), greaterThanOrEqualTo(4.5));
      if (dark) expect(issue.style?.color, Palette.red);
      await broken.close(t);
    });
  }
}
