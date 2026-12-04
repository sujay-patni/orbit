import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' show CategorisationRuleRow;
import 'package:orbit/features/rules/data/rule_store.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

void main() {
  late MoreTestHost host;
  late RuleStore store;
  setUp(() => host = MoreTestHost());
  Future<void> boot(WidgetTester t) async {
    await host.boot(
      t,
      route: 'help',
      accounts: const [
        Account(
          id: 'cash',
          name: 'Cash',
          groupId: 'g',
          currency: 'INR',
          hidden: false,
          sortOrder: 0,
        ),
      ],
    );
    store = RuleStore(
      host.runtime,
      expectedDatasetGeneration: host.runtime.datasetGeneration.value,
    );
  }

  CategorisationRule rule(
    String id, {
    String? name,
    bool enabled = true,
    String account = 'cash',
  }) => CategorisationRule(
    id: id,
    name: name ?? id,
    enabled: enabled,
    conditions: const RuleConditions(type: 'expense', text: 'coffee'),
    actions: RuleActions(accountId: account),
  );
  Matcher refusal(String text) => throwsA(predicate((e) => '$e'.contains(text)));

  testWidgets(
    'rule writes preserve order/revision and live rows; saved ledger stays unchanged',
    (t) async {
      await boot(t);
      final first = (await t.runAsync(() => store.save(rule('a'), null)))!;
      final second = (await t.runAsync(() => store.save(rule('b'), null)))!;
      expect((first.position, first.revision, second.position), (0, 1, 1));
      final edited = (await t.runAsync(
        () => store.save(first.copyWith(name: 'Edited', position: 50), 1),
      ))!;
      expect((edited.position, edited.revision), (0, 2));
      expect((await t.runAsync(() => store.rules.first))!.map((r) => r.name), [
        'Edited',
        'b',
      ]);
      expect(
        await t.runAsync(() => host.db.select(host.db.txs).get()),
        isEmpty,
      );
      await host.close(t);
    },
  );
  testWidgets(
    'rule saves reject duplicate names, stale edits and missing enabled targets; disabled drafts retain targets',
    (t) async {
      await boot(t);
      await t.runAsync(() async {
        await store.save(rule('a', name: 'Coffee'), null);
        await expectLater(
          store.save(rule('b', name: 'COFFEE'), null),
          refusal('already exists'),
        );
        await expectLater(
          store.save(rule('a'), null),
          refusal('Rules changed'),
        );
        await expectLater(store.save(rule('a'), 2), refusal('Rules changed'));
        await expectLater(
          store.save(rule('bad', account: 'gone'), null),
          refusal('Suggested account is unavailable'),
        );
        await store.save(
          rule('disabled', enabled: false, account: 'gone'),
          null,
        );
      });
      expect((await t.runAsync(() => store.rules.first))!.length, 2);
      await host.close(t);
    },
  );
  testWidgets(
    'exact-set reorder rejects changed sets/revisions/duplicates then moves only changed positions',
    (t) async {
      await boot(t);
      await t.runAsync(() async {
        for (final id in ['a', 'b', 'c']) {
          await store.save(rule(id), null);
        }
        for (final ids in [
          ['b', 'a'],
          ['a', 'a', 'c'],
          ['a', 'b', 'missing'],
        ]) {
          await expectLater(
            store.reorder(ids, {'a': 1, 'b': 1, 'c': 1}),
            refusal('Reload before reordering'),
          );
        }
        await expectLater(
          store.reorder(['b', 'a', 'c'], {'a': 2, 'b': 1, 'c': 1}),
          refusal('Reload before reordering'),
        );
        await store.reorder(['b', 'a', 'c'], {'a': 1, 'b': 1, 'c': 1});
      });
      expect(
        (await t.runAsync(() => store.rules.first))!.map((r) => (r.id, r.revision)),
        [('b', 2), ('a', 2), ('c', 1)],
      );
      await host.close(t);
    },
  );
  testWidgets(
    'generation and delete revision checks protect replaced or edited data',
    (t) async {
      await boot(t);
      await t.runAsync(() async {
        await store.save(rule('a'), null);
        await expectLater(
          store.delete('a', 0),
          refusal('Reload before deleting'),
        );
        host.runtime.datasetGeneration.value++;
        await expectLater(store.delete('a', 1), refusal('Data was replaced'));
        await expectLater(
          store.save(rule('b'), null),
          refusal('Data was replaced'),
        );
        final fresh = RuleStore(
          host.runtime,
          expectedDatasetGeneration: host.runtime.datasetGeneration.value,
        );
        await fresh.delete('a', 1);
        expect(await fresh.rules.first, isEmpty);
      });
      await host.close(t);
    },
  );
  testWidgets(
    'malformed rule records produce a stream error rather than loaded empty rules',
    (t) async {
      await boot(t);
      await t.runAsync(() async {
        await host.db
            .into(host.db.categorisationRules)
            .insertOnConflictUpdate(
              const CategorisationRuleRow(
                id: 'broken',
                ruleJson: '{}',
              ).toCompanion(false),
            );
        await expectLater(store.rules.first, throwsFormatException);
      });
      await host.close(t);
    },
  );
}
