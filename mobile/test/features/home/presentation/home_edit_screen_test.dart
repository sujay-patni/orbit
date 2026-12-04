import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/home/presentation/home_catalogue.dart';
import 'package:orbit/features/home/presentation/home_edit_screen.dart';
import 'package:orbit/features/home/presentation/home_layout.dart';

import '../../transactions/money_harness.dart';

const cards = [
  HomeCatalogueCard(id: 'one', title: 'First card', slot: 10),
  HomeCatalogueCard(id: 'two', title: 'Second card', slot: 20),
  HomeCatalogueCard(id: 'three', title: 'Third card', slot: 30),
];

Finder row(String id) => find.byKey(ValueKey('card:$id'));

void main() {
  testWidgets(
    'quick actions cap at four and enable another choice after removal',
    (t) async {
      final h = MoneyHarness();
      final actions = [
        for (var i = 0; i < 5; i++)
          HomeQuickActionEntry(
            HomeQuickAction(
              id: 'a$i',
              label: 'Action $i',
              icon: Icons.add,
              target: PushRoute('action/$i'),
            ),
            byDefault: i < 2,
          ),
      ];
      await h.boot(
        t,
        'preview',
        preview: HomeEditScreen(cards: const [], actions: actions),
      );
      for (final label in ['Action 2', 'Action 3']) {
        await t.ensureVisible(find.bySemanticsLabel('Add $label'));
        await t.tap(find.bySemanticsLabel('Add $label'));
        await t.pumpAndSettle();
      }
      final fifth = find.bySemanticsLabel('Add Action 4');
      expect(
        t
            .widget<OrbitIconButton>(
              find.ancestor(of: fifth, matching: find.byType(OrbitIconButton)),
            )
            .enabled,
        false,
      );
      await t.ensureVisible(find.bySemanticsLabel('Remove Action 0'));
      await t.tap(find.bySemanticsLabel('Remove Action 0'));
      await t.pumpAndSettle();
      await t.ensureVisible(fifth);
      await t.tap(fifth);
      await t.pumpAndSettle();
      h.nav.key.currentState!.pop();
      await h.settle(t);
      expect(HomeLayout.decode(h.runtime.settings.value.homeLayout).actions, [
        'a1',
        'a2',
        'a3',
        'a4',
      ]);
      await h.close(t);
    },
  );

  testWidgets(
    'several edits save once on Back, persist and keep other settings',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'preview', preview: HomeEditScreen(cards: cards));
      var writes = 0;
      h.runtime.settings.addListener(() => writes++);
      await t.tap(
        find.descendant(of: row('one'), matching: find.byType(OrbitSwitch)),
      );
      await t.tap(find.bySemanticsLabel('Move First card down'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Move Third card up'));
      await t.pumpAndSettle();
      expect(writes, 0);
      h.runtime.settings.value = h.runtime.settings.value.copyWith(
        weekStart: DateTime.sunday,
      );
      writes = 0;
      await t.tap(find.byTooltip('Back'));
      await h.settle(t);
      expect(writes, 1);
      final saved = await t.runAsync(h.runtime.settingsStore.load);
      final layout = HomeLayout.decode(saved!.homeLayout);
      expect(layout.cards, ['two', 'three', 'one']);
      expect(layout.hidden, {'one'});
      expect(saved.weekStart, DateTime.sunday);
      expect(h.nav.current, 'home');
      await h.close(t);
    },
  );

  testWidgets(
    'no edits or changes undone save nothing, even with old or malformed ids',
    (t) async {
      for (final stored in [
        '',
        '{malformed',
        '{"v":1,"cards":["gone","one"],"actions":[]}',
      ]) {
        final h = MoneyHarness();
        await h.boot(
          t,
          'preview',
          preview: HomeEditScreen(cards: cards),
          settings: Settings(homeLayout: stored),
        );
        var writes = 0;
        h.runtime.settings.addListener(() => writes++);
        final control = find.descendant(
          of: row('one'),
          matching: find.byType(OrbitSwitch),
        );
        await t.tap(control);
        await t.pumpAndSettle();
        await t.tap(control);
        await t.pumpAndSettle();
        h.nav.key.currentState!.pop();
        await h.settle(t);
        expect(writes, 0, reason: stored);
        expect(h.runtime.settings.value.homeLayout, stored);
        await h.close(t);
      }
    },
  );

  testWidgets(
    'drag handles reorder cards and actions; actions can be removed and re-added',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'preview', preview: HomeEditScreen(cards: cards));
      // ReorderableListView follows the pointer frame by frame: move in steps.
      final drag = await t.startGesture(
        t.getCenter(find.byTooltip('Drag to move First card')),
      );
      for (var i = 0; i < 13; i++) {
        await drag.moveBy(const Offset(0, 5));
        await t.pump(const Duration(milliseconds: 16));
      }
      await drag.up();
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(row('two')).dy,
        lessThan(t.getTopLeft(row('one')).dy),
      );
      await t.ensureVisible(find.bySemanticsLabel('Move Transfer up'));
      await t.tap(find.bySemanticsLabel('Move Transfer up'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Remove Income'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.bySemanticsLabel('Add Income'));
      await t.tap(find.bySemanticsLabel('Add Income'));
      await t.pumpAndSettle();
      h.nav.key.currentState!.pop();
      await h.settle(t);
      final saved = HomeLayout.decode(h.runtime.settings.value.homeLayout);
      expect(saved.cards, ['two', 'one', 'three']);
      expect(saved.actions, ['money.transfer', 'capture.review', 'money.income']);
      await h.close(t);
    },
  );

  testWidgets('removing an offered action in Edit Home keeps the offered marker (DESIGN-OVERHAUL §3.6)', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'preview',
      preview: HomeEditScreen(cards: cards),
      settings: Settings(
        homeLayout: const HomeLayout(actions: ['money.income', 'capture.review'], offered: {'capture.review'}).encode(),
      ),
    );
    await t.ensureVisible(find.bySemanticsLabel('Remove Review captures'));
    await t.tap(find.bySemanticsLabel('Remove Review captures'));
    await t.pumpAndSettle();
    h.nav.key.currentState!.pop();
    await h.settle(t);
    final saved = HomeLayout.decode(h.runtime.settings.value.homeLayout);
    expect(saved.actions, ['money.income']);
    expect(saved.offered, {'capture.review'});
    await h.close(t);
  });

  testWidgets(
    'restore default requires confirmation and stores the empty default',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'preview',
        preview: HomeEditScreen(cards: cards),
        settings: Settings(
          homeLayout: const HomeLayout(
            cards: ['three', 'two', 'one'],
            hidden: {'one'},
            actions: [],
          ).encode(),
        ),
      );
      var writes = 0;
      h.runtime.settings.addListener(() => writes++);
      await t.ensureVisible(find.text('Restore default layout'));
      await t.tap(find.text('Restore default layout'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<OrbitSwitch>(
              find.descendant(of: row('one'), matching: find.byType(OrbitSwitch)),
            )
            .checked,
        false,
      );
      await t.tap(find.text('Restore default layout'));
      await t.pumpAndSettle();
      await t.tap(find.text('Restore'));
      await t.pumpAndSettle();
      expect(writes, 0);
      h.nav.key.currentState!.pop();
      await h.settle(t);
      expect(writes, 1);
      expect(h.runtime.settings.value.homeLayout, '');
      expect((await t.runAsync(h.runtime.settingsStore.load))!.homeLayout, '');
      await h.close(t);
    },
  );

  testWidgets('a restore invalidates an old layout draft', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'preview', preview: HomeEditScreen(cards: cards));
    await t.tap(
      find.descendant(of: row('one'), matching: find.byType(OrbitSwitch)),
    );
    await t.pumpAndSettle();
    h.runtime.datasetGeneration.value++;
    h.nav.key.currentState!.pop();
    await h.settle(t);
    expect(h.runtime.settings.value.homeLayout, '');
    await h.close(t);
  });

  testWidgets(
    'registered editor has no bottom bar and fits 320dp with 200% text',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final match = RouteTable.match(const RouteSettings(name: 'home/edit'))!;
      final h = MoneyHarness();
      await h.boot(
        t,
        'preview',
        textScale: 2,
        preview: Builder(builder: (context) => match.$1(context, match.$2)),
      );
      expect(find.text('Edit Home'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.text('Money'), findsNothing);
      expect(t.takeException(), isNull);
      await h.close(t);
    },
  );
}
