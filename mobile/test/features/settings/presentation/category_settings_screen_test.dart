import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

Category category(
  String id, {
  String? name,
  String? parent,
  String type = TxType.expense,
  int order = 0,
  bool archived = false,
}) => Category(
  id: id,
  name: name ?? id,
  type: type,
  parentId: parent,
  sortOrder: order,
  archived: archived,
);

Finder row(String id) => find.byKey(ValueKey(id));
Finder check(String id) => find.descendant(of: row(id), matching: find.byType(Checkbox));

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  Future<void> saveName(WidgetTester t, String text) async {
    await t.enterText(find.byType(TextField), text);
    await t.pump();
    await t.tap(find.text('OK'));
    await host.settle(t);
  }

  testWidgets(
    'empty income categories keep the switch, tabs and Back under hidden amounts',
    (t) async {
      await host.boot(t, route: 'categories/income', hidden: true);
      expect(find.text('Income Category'), findsOneWidget);
      expect(find.byType(ManagementRow), findsNothing);
      expect(find.text('Subcategory'), findsOneWidget);
      expect(find.text('Money'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      expect(find.byTooltip('Show amounts'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'root filters type and deleted rows, previews live subcategories and persists the subcategory switch',
    (t) async {
      await host.boot(
        t,
        route: 'categories/expense',
        categories: [
          category('food', name: 'Food'),
          category('cafe', name: 'Café', parent: 'food'),
          category('old-child', parent: 'food', archived: true),
          category('salary', type: TxType.income),
          category('old', archived: true),
        ],
      );
      expect(find.text('Food (1)'), findsOneWidget);
      expect(find.text('Café'), findsOneWidget);
      expect(row('salary'), findsNothing);
      expect(row('old'), findsNothing);
      await t.tap(find.byType(Switch));
      await host.settle(t);
      expect(host.store.state.settings.subcategories, isFalse);
      expect(
        (await t.runAsync(host.runtime.settingsStore.load))!.subcategories,
        isFalse,
      );
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Café'), findsNothing);
      await t.tap(find.text('Food'));
      await host.settle(t);
      expect(find.text('Rename'), findsOneWidget);
      await t.tap(find.text('CANCEL'));
      await host.settle(t);
      await host.close(t);
    },
  );

  testWidgets(
    'Back first clears selection, then leaves the parent, then leaves Categories',
    (t) async {
      await host.boot(
        t,
        route: 'categories/expense',
        categories: [
          category('food', name: 'Food'),
          category('cafe', name: 'Café', parent: 'food'),
        ],
      );
      await t.tap(find.text('Food (1)'));
      await host.settle(t);
      expect(find.byTooltip('Rename parent category'), findsOneWidget);
      expect(find.text('Subcategory'), findsNothing);
      await t.tap(check('cafe'));
      await host.settle(t);
      expect(find.byTooltip('Delete selected categories'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(find.byTooltip('Delete selected categories'), findsNothing);
      expect(find.byTooltip('Rename parent category'), findsOneWidget);
      await host.nav.key.currentState!.maybePop();
      await host.settle(t);
      expect(find.text('Expenses Category'), findsOneWidget);
      expect(host.nav.current, 'categories/expense');
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      await host.close(t);
    },
  );

  testWidgets(
    'add, blank refusal, trimming, rename and add subcategory preserve hierarchy and global order',
    (t) async {
      await host.boot(
        t,
        route: 'categories/expense',
        categories: [category('negative', name: 'Existing', order: -4)],
      );
      await t.tap(find.byTooltip('Add category'));
      await host.settle(t);
      expect(find.text('Add Category'), findsOneWidget);
      await t.enterText(find.byType(TextField), '   ');
      await t.tap(find.text('OK'));
      await host.settle(t);
      expect(find.byType(TextField), findsOneWidget);
      await saveName(t, '  Food  ');
      final added = host.store.state.categories.firstWhere(
        (c) => c.name == 'Food',
      );
      expect(added.parentId, isNull);
      expect(added.sortOrder, -3);
      expect(added.type, TxType.expense);
      await t.tap(find.text('Food'));
      await host.settle(t);
      await t.tap(find.byTooltip('Add category'));
      await host.settle(t);
      expect(find.text('Add Subcategory'), findsOneWidget);
      await saveName(t, 'Café');
      final child = host.store.state.categories.firstWhere(
        (c) => c.name == 'Café',
      );
      expect(child.parentId, added.id);
      expect(child.sortOrder, -2);
      await t.tap(find.byTooltip('Rename parent category'));
      await host.settle(t);
      await saveName(t, 'Dining');
      expect(find.text('Dining'), findsOneWidget);
      final saved = await t.runAsync(host.store.dao.snapshot);
      expect(
        saved!.categories.firstWhere((c) => c.id == added.id).name,
        'Dining',
      );
      await host.close(t);
    },
  );

  testWidgets(
    'deletion confirms, cancels, removes unused rows and archives a referenced parent',
    (t) async {
      await host.boot(
        t,
        route: 'categories/expense',
        categories: [
          category('parent'),
          category('child', parent: 'parent'),
          category('spare', order: 8),
        ],
      );
      await t.tap(check('spare'));
      await host.settle(t);
      await t.tap(find.byTooltip('Delete selected categories'));
      await host.settle(t);
      expect(find.text('Delete selected categories?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await host.settle(t);
      expect(row('spare'), findsOneWidget);
      expect(t.widget<Checkbox>(check('spare')).value, isTrue);
      await t.tap(check('parent'));
      await host.settle(t);
      await t.tap(find.byTooltip('Delete selected categories'));
      await host.settle(t);
      await t.tap(find.text('Delete'));
      await host.settle(t);
      expect(host.store.state.categories.any((c) => c.id == 'spare'), isFalse);
      expect(host.store.state.categoryById['parent']!.archived, isTrue);
      expect(host.store.state.categoryById['child']!.archived, isFalse);
      expect(find.byTooltip('Delete selected categories'), findsNothing);
      await host.close(t);
    },
  );

  testWidgets(
    'Show deleted reveals archived rows; opening restores rather than entering them',
    (t) async {
      await host.boot(
        t,
        route: 'categories/expense',
        categories: [category('old', name: 'Old', archived: true)],
      );
      await t.tap(find.byTooltip('Category options'));
      await host.settle(t);
      await t.tap(find.text('Show deleted'));
      await host.settle(t);
      expect(find.text('Old (deleted)'), findsOneWidget);
      await t.tap(find.text('Old (deleted)'));
      await host.settle(t);
      expect(host.store.state.categoryById['old']!.archived, isFalse);
      expect(find.text('Expenses Category'), findsOneWidget);
      expect(find.text('Old'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await t.tap(find.byTooltip('Category options'));
      await host.settle(t);
      expect(find.text('Hide deleted'), findsOneWidget);
      await t.tap(find.text('Hide deleted'));
      await host.settle(t);
      expect(row('old'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'reordering stays within the visible siblings and writes contiguous order from the minimum',
    (t) async {
      await host.boot(
        t,
        route: 'categories/expense',
        categories: [
          category('a', order: 4),
          category('b', order: 10),
          category('income', type: TxType.income, order: 5),
        ],
      );
      Future<void> moveA(String direction) async {
        await t.tap(
          find.descendant(
            of: row('a'),
            matching: find.byIcon(Icons.drag_handle),
          ),
        );
        await host.settle(t);
        await t.tap(find.text(direction));
        await host.settle(t);
      }

      await moveA('Move up'); // boundary is a no-op
      expect(host.store.state.categoryById['b']!.sortOrder, 10);
      await moveA('Move down');
      expect(host.store.state.categoryById['a']!.sortOrder, 5);
      expect(host.store.state.categoryById['b']!.sortOrder, 4);
      expect(host.store.state.categoryById['income']!.sortOrder, 5);
      expect(t.getTopLeft(row('b')).dy, lessThan(t.getTopLeft(row('a')).dy));
      await host.close(t);
    },
  );
}
