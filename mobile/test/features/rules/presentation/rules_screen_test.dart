import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_database.dart' show CategorisationRuleRow;
import 'package:orbit/features/rules/data/rule_store.dart';
import 'package:orbit/features/rules/data/rules_module.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/features/rules/presentation/rules_editor.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const food = Category(
  id: 'food',
  name: 'Food',
  type: 'expense',
  parentId: null,
  sortOrder: 0,
  archived: false,
);

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());
  RuleStore getStore() => RuleStore(
    host.runtime,
    expectedDatasetGeneration: host.runtime.datasetGeneration.value,
  );
  Future<List<CategorisationRule>> rows(WidgetTester t) async {
    final query = host.db.select(host.db.categorisationRules).get();
    var done = false;
    unawaited(query.then((_) => done = true));
    for (var i = 0; i < 200 && !done; i++) {
      await t.pump();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    expect(
      done,
      isTrue,
      reason: 'Rules query must finish while the widget watch is pumped',
    );
    return RuleCodec.decodeRows({
      for (final r in await query) r.id: r.ruleJson,
    });
  }

  Future<void> boot(WidgetTester t, {bool hidden = false}) async {
    await host.boot(
      t,
      route: 'rules',
      hidden: hidden,
      accounts: [cash],
      categories: [food],
    );
    await host.settle(t);
  }

  Future<void> seed(WidgetTester t, String id) async {
    await t.runAsync(
      () => getStore().save(
        CategorisationRule(
          id: id,
          name: id,
          conditions: const RuleConditions(type: 'expense', text: 'coffee'),
          actions: const RuleActions(categoryId: 'food'),
        ),
        null,
      ),
    );
    await host.settle(t);
  }

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );
  Future<void> enter(WidgetTester t, String label, String value) async {
    await t.ensureVisible(field(label));
    await t.enterText(field(label), value);
    await t.pump();
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await t.tap(find.text(text).last);
    await host.settle(t);
    for (var i = 0; i < 80 && find.text('Saving…').evaluate().isNotEmpty; i++) {
      await t.pump();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await t.pumpAndSettle();
  }

  Future<void> choose(WidgetTester t, String label, String value) async {
    final finder = find.byWidgetPredicate(
      (w) => w is RuleChoice && w.label == label,
    );
    if (finder.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        finder,
        label == 'Transaction type' ? -250 : 250,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await Scrollable.ensureVisible(t.element(finder), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(of: finder, matching: find.byType(OutlinedButton)),
    );
    await t.pumpAndSettle();
    await t.tap(find.text(value).last);
    await host.settle(t);
  }

  testWidgets(
    'Rules empty/privacy/recovery state keeps no tabs and Back returns to More',
    (t) async {
      await boot(t, hidden: true);
      expect(find.text('Amounts are visible while editing.'), findsOneWidget);
      expect(find.text('No rules yet. Try “Swiggy → Food”.'), findsOneWidget);
      expect(find.text('Money'), findsNothing);
      host.runtime.startup.value = const StartupRecovering();
      await host.settle(t);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Create rule'),
            )
            .onPressed,
        isNull,
      );
      host.runtime.startup.value = const StartupReady();
      await host.settle(t);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      await host.close(t);
    },
  );

  testWidgets(
    'Rule editor validates suggestions and exact amount limits, tries without saving then persists trimmed rule',
    (t) async {
      await boot(t);
      await tap(t, 'Create rule');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save rule'),
            )
            .onPressed,
        isNull,
      );
      await enter(t, 'Rule name', '  Coffee rule  ');
      await enter(t, 'Contains text', '  coffee  ');
      await choose(t, 'Category', 'Food');
      await enter(t, 'Minimum amount (optional)', '1.001');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save rule'),
            )
            .onPressed,
        isNull,
      );
      await enter(t, 'Minimum amount (optional)', '1.00');
      await enter(t, 'Maximum amount (optional)', '100');
      await enter(t, 'Sample note or merchant', 'Coffee shop');
      await enter(t, 'Sample amount (optional)', '-25');
      await t.scrollUntilVisible(
        find.text('From rule: Coffee rule. Category: Food'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        await t.runAsync(
          () => host.db.select(host.db.categorisationRules).get(),
        ),
        isEmpty,
      );
      expect(
        await t.runAsync(() => host.db.select(host.db.txs).get()),
        isEmpty,
      );
      await tap(t, 'Save rule');
      final saved = (await rows(t)).single;
      expect(
        (
          saved.name,
          saved.conditions.text,
          saved.conditions.amount?.minimum,
          saved.conditions.amount?.maximum,
          saved.actions.categoryId,
        ),
        ('Coffee rule', 'coffee', 100, 10000, 'food'),
      );
      expect(find.text('1. Coffee rule'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'Rule discard requires explicit confirmation and changing type clears the category suggestion',
    (t) async {
      await boot(t);
      await tap(t, 'Create rule');
      await enter(t, 'Rule name', 'Draft');
      await enter(t, 'Contains text', 'coffee');
      await choose(t, 'Category', 'Food');
      await choose(t, 'Transaction type', 'Income');
      await t.scrollUntilVisible(
        find.text('Category: No category suggestion'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Category: No category suggestion'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(find.text('Discard rule edits?'), findsOneWidget);
      await tap(t, 'Keep editing');
      await t.scrollUntilVisible(
        field('Rule name'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(t.widget<TextField>(field('Rule name')).controller!.text, 'Draft');
      await host.nav.key.currentState!.maybePop();
      await host.settle(t);
      await tap(t, 'Discard');
      expect(find.text('Categorisation rules'), findsOneWidget);
      expect(
        await t.runAsync(
          () => host.db.select(host.db.categorisationRules).get(),
        ),
        isEmpty,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'Rule list reorder, toggle and deletion persist while ledger rows stay unchanged',
    (t) async {
      await boot(t);
      await seed(t, 'A');
      await seed(t, 'B');
      final b = find.byKey(const ValueKey('B'));
      await t.tap(find.descendant(of: b, matching: find.text('Move up')));
      await host.settle(t);
      expect((await rows(t)).map((r) => r.id), ['B', 'A']);
      await t.tap(find.descendant(of: b, matching: find.text('Disable')));
      await host.settle(t);
      expect((await rows(t)).first.enabled, isFalse);
      await t.tap(find.descendant(of: b, matching: find.text('Delete')));
      await host.settle(t);
      await tap(t, 'Cancel');
      expect((await rows(t)).length, 2);
      await t.tap(find.descendant(of: b, matching: find.text('Delete')));
      await host.settle(t);
      await tap(t, 'Delete');
      expect((await rows(t)).single.id, 'A');
      expect(
        await t.runAsync(() => host.db.select(host.db.txs).get()),
        isEmpty,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'Dataset replacement discards transient editors and their discard dialogs',
    (t) async {
      await boot(t);
      await tap(t, 'Create rule');
      await enter(t, 'Rule name', 'Stale draft');
      await tap(t, 'Cancel');
      expect(find.text('Discard rule edits?'), findsOneWidget);
      host.runtime.datasetGeneration.value++;
      await host.settle(t);
      expect(find.text('Discard rule edits?'), findsNothing);
      expect(find.text('Categorisation rules'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await host.close(t);
    },
  );

  testWidgets(
    'Malformed rules show unavailable/retry instead of successful empty state',
    (t) async {
      await boot(t);
      await t.runAsync(
        () => host.db
            .into(host.db.categorisationRules)
            .insertOnConflictUpdate(
              const CategorisationRuleRow(
                id: 'bad',
                ruleJson: '{}',
              ).toCompanion(false),
            ),
      );
      await host.settle(t);
      expect(find.text('Rules unavailable'), findsOneWidget);
      expect(
        find.text('Rules could not be loaded. Retry to refresh.'),
        findsOneWidget,
      );
      expect(find.text('No rules yet. Try “Swiggy → Food”.'), findsNothing);
      await t.runAsync(() => host.db.delete(host.db.categorisationRules).go());
      await tap(t, 'Retry');
      expect(find.text('No rules yet. Try “Swiggy → Food”.'), findsOneWidget);
      await host.close(t);
    },
  );
}
