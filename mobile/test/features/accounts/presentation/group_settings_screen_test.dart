import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  testWidgets('empty Groups keeps Add, tabs and privacy Back', (t) async {
    await host.boot(t, route: 'groups', hidden: true);
    expect(find.text('Account Group'), findsOneWidget);
    expect(find.byType(ManagementRow), findsNothing);
    expect(find.byTooltip('Add group'), findsOneWidget);
    expect(find.text('Money'), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await host.settle(t);
    expect(host.nav.current, 'more');
    expect(find.byTooltip('Show amounts'), findsOneWidget);
    await host.close(t);
  });

  testWidgets(
    'Groups adds trimmed names, refuses blank, preserves ID/order on edit and cancels drafts',
    (t) async {
      await host.boot(
        t,
        route: 'groups',
        groups: const [
          AccountGroup(
            id: 'g',
            name: 'Bank',
            kind: GroupKind.bank,
            sortOrder: -5,
          ),
        ],
      );
      await t.tap(find.byTooltip('Add group'));
      await host.settle(t);
      await t.tap(find.text('Save'));
      await host.settle(t);
      expect(find.text('Add Account Group'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, '  Cards  ');
      await t.tap(find.byType(TextFormField));
      await host.settle(t);
      // 0.6 F4 §18.12: only Accounts, Cash, Cards, Investments and Shared are offered.
      expect(find.text('Others'), findsNothing);
      expect(find.text('Family'), findsNothing);
      await t.tap(find.text('Cards').last);
      await host.settle(t);
      await t.tap(find.text('Save'));
      await host.settle(t);
      final added = host.store.state.groups.firstWhere(
        (g) => g.name == 'Cards',
      );
      expect(added.kind, GroupKind.card);
      expect(added.sortOrder, -4);
      expect(find.text('Card'), findsOneWidget);
      await t.tap(find.text('Cards'));
      await host.settle(t);
      await t.enterText(find.byType(TextField).first, 'Credit');
      await t.tap(find.text('Save'));
      await host.settle(t);
      final saved = (await t.runAsync(host.store.dao.snapshot))!.groups.firstWhere((g) => g.id == added.id);
      expect(saved.name, 'Credit');
      expect(saved.sortOrder, added.sortOrder);
      await t.tap(find.bySemanticsLabel('Edit Credit'));
      await host.settle(t);
      await t.enterText(find.byType(TextField).first, 'Discard');
      await t.tap(find.text('Cancel'));
      await host.settle(t);
      expect(find.text('Credit'), findsOneWidget);
      expect(find.text('Discard'), findsNothing);
      await host.close(t);
    },
  );

  testWidgets(
    'Groups shows card/debit subtitles and swaps exact existing order values with boundary protection',
    (t) async {
      await host.boot(
        t,
        route: 'groups',
        groups: const [
          AccountGroup(
            id: 'a',
            name: 'Credit',
            kind: GroupKind.card,
            sortOrder: 4,
          ),
          AccountGroup(
            id: 'b',
            name: 'Debit',
            kind: GroupKind.debit,
            sortOrder: 19,
          ),
        ],
      );
      expect(find.text('Card'), findsOneWidget);
      expect(find.text('Debit Card'), findsOneWidget);
      Future<void> move(String text) async {
        await t.tap(
          find.descendant(
            of: find.byKey(const ValueKey('a')),
            matching: find.byIcon(Icons.drag_handle),
          ),
        );
        await host.settle(t);
        await t.tap(find.text(text));
        await host.settle(t);
      }

      await move('Move up');
      expect(host.store.state.groups.first.sortOrder, 4);
      await move('Move down');
      expect(host.store.state.groups.first.id, 'b');
      expect(host.store.state.groups.first.sortOrder, 4);
      expect(host.store.state.groups.last.sortOrder, 19);
      await host.close(t);
    },
  );
}
