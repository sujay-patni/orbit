import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/presentation/goals_forms.dart';
import 'package:orbit/features/goals/presentation/goals_routes.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';
import 'goal_form_actions.dart';

const travel = Category(
  id: 'travel',
  name: 'Travel',
  type: TxType.expense,
  parentId: null,
  sortOrder: 0,
  archived: false,
);
const food = Category(
  id: 'food',
  name: 'Food',
  type: TxType.expense,
  parentId: null,
  sortOrder: 1,
  archived: false,
);
const archived = Category(
  id: 'archived',
  name: 'Old category',
  type: TxType.expense,
  parentId: null,
  sortOrder: 2,
  archived: true,
);
const income = Category(
  id: 'income',
  name: 'Income category',
  type: TxType.income,
  parentId: null,
  sortOrder: 3,
  archived: false,
);
const holiday = Tag(id: 'holiday', name: 'Holiday', sortOrder: 0);
const bank = Account(
  id: 'bank',
  name: 'Synthetic bank',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);

void main() {
  late MoreTestHost host;
  final today = LocalDate.today();
  setUp(() => host = MoreTestHost());
  Finder field(String label) => goalFormControl(label);
  Finder filter(String kind, String id) => find.byKey(ValueKey('goal-$kind-$id'));
  Future<void> tap(WidgetTester t, String label) async {
    await tapGoalControl(t, label);
    await host.settle(t);
  }

  Future<void> enter(WidgetTester t, String label, String value) => enterGoalField(t, label, value);

  Future<void> select(WidgetTester t, String kind, String id) async {
    final f = filter(kind, id);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await host.settle(t);
  }

  Tx purchase(
    String id, {
    String? category,
    String tags = '',
    LocalDate? date,
    String account = 'bank',
    String type = TxType.expense,
  }) => Tx(
    id: id,
    type: type,
    date: (date ?? today).startOfDayEpochMs,
    accountId: account,
    categoryId: category,
    tags: tags,
    amount: 1000,
    note: id,
    createdAt: 1,
    updatedAt: 1,
  );
  Future<void> boot(WidgetTester t, {bool hidden = false}) async {
    await host.boot(
      t,
      route: 'goals',
      withGoals: true,
      hidden: hidden,
      testRoutes: goalsRoutes,
      categories: [travel, food, archived, income],
      tags: [holiday],
      groups: const [
        AccountGroup(id: 'g', name: 'Bank', kind: GroupKind.bank, sortOrder: 0),
      ],
      accounts: [
        bank,
        const Account(
          id: 'usd',
          name: 'Synthetic dollar account',
          groupId: 'g',
          currency: 'USD',
          hidden: false,
          sortOrder: 1,
        ),
      ],
      txs: [
        purchase('Category purchase', category: 'travel'),
        purchase('Tag purchase', tags: 'holiday'),
        purchase('Other purchase', category: 'food'),
        purchase(
          'Future purchase',
          category: 'travel',
          date: today.plusDays(2),
        ),
        purchase('Old purchase', category: 'travel', date: today.minusDays(4)),
        purchase('Refund entry', category: 'travel', type: TxType.income),
        purchase('Other currency purchase', category: 'travel', account: 'usd'),
      ],
    );
    await host.settle(t);
  }

  Future<List<Tx>> ledger(WidgetTester t) async => (await t.runAsync(() => OrbitDao(host.db).snapshot()))!.txs;
  Future<void> seed(
    WidgetTester t,
    GoalOptions options, {
    String kind = Goal.saving,
  }) async {
    final r = host.goalsRepository!;
    await t.runAsync(
      () => r.save(
        Goal(
          id: 'goal',
          name: 'Synthetic goal',
          kind: kind,
          currency: 'INR',
          targetMinor: 10000,
          dueDate: null,
          nextContributionDate: '2030-01-31',
          createdAt: 1,
          updatedAt: 1,
        ),
        options: options,
        expectedGeneration: r.generationToken,
        expectedRevision: null,
      ),
    );
    await host.settle(t);
  }

  Future<void> edit(WidgetTester t) async {
    await tap(t, 'Synthetic goal');
    await tap(t, 'Edit');
    await tap(t, 'Suggest purchases');
  }

  Future<void> fill(WidgetTester t) async {
    await enter(t, 'Name', 'Synthetic goal');
    await enter(t, 'Target amount (INR)', '100');
  }

  Future<void> options(WidgetTester t, {bool emergency = false}) async {
    await enter(t, 'Note (optional)', 'Synthetic note');
    if (filter('category', 'travel').evaluate().isEmpty) await tap(t, 'Suggest purchases');
    await select(t, 'category', 'travel');
    await select(t, 'tag', 'holiday');
    await enter(t, 'Suggest from (optional)', '${today.minusDays(1)}');
    await enter(t, 'Suggest through (optional)', '$today');
    if (emergency) {
      await enter(t, 'Refill by (optional)', '${today.plusMonths(2)}');
    }
  }

  testWidgets(
    'create emergency options persists atomically, privacy and ledger unchanged',
    (t) async {
      await boot(t, hidden: true);
      final before = await ledger(t);
      await tap(t, 'New goal');
      await tap(t, 'Emergency fund');
      await fill(t);
      await options(t, emergency: true);
      expect(find.text('Suggest purchases'), findsOneWidget);
      expect(filter('category', 'archived'), findsNothing);
      expect(filter('category', 'income'), findsNothing);
      expect(find.text('Amounts are visible while editing.'), findsOneWidget);
      await tap(t, 'Save goal');
      final s = host.goalsRepository!.state.value;
      expect(
        s.options[s.goals.single.id],
        GoalOptions(
          note: 'Synthetic note',
          categoryIds: const ['travel'],
          tagIds: const ['holiday'],
          from: '${today.minusDays(1)}',
          to: '$today',
          refillBy: '${today.plusMonths(2)}',
        ),
      );
      expect(s.events, hasLength(1));
      expect(s.links, isEmpty);
      expect(s.allocations, isEmpty);
      expect(await ledger(t), before);
      expect(
        (await t.runAsync(() => GoalsModule(host.db).capture()))!.findings,
        isEmpty,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'saved category OR tag filters drive canonical Possible purchases without linking',
    (t) async {
      await boot(t);
      final before = await ledger(t);
      await tap(t, 'New goal');
      await tap(t, 'One-off purchase');
      await fill(t);
      await options(t);
      await tap(t, 'Save goal');
      final g = host.goalsRepository!.state.value.goals.single;
      unawaited(host.nav.push<void>('goal/${g.id}'));
      await host.settle(t);
      expect(find.text('Possible purchases'), findsOneWidget);
      expect(find.textContaining('Category purchase'), findsOneWidget);
      expect(find.textContaining('Tag purchase'), findsOneWidget);
      for (final note in [
        'Other purchase',
        'Future purchase',
        'Old purchase',
        'Refund entry',
        'Other currency purchase',
      ]) {
        expect(find.textContaining(note), findsNothing);
      }
      expect(host.goalsRepository!.state.value.links, isEmpty);
      expect(await ledger(t), before);
      await host.close(t);
    },
  );

  testWidgets(
    'unrelated legacy edit preserves archived missing and hidden option identities exactly',
    (t) async {
      await boot(t);
      final old = GoalOptions(
        note: '  retained note  ',
        categoryIds: const ['archived', 'gone', 'income', 'gone'],
        tagIds: const ['holiday', 'gone-tag'],
        from: '$today',
        to: '${today.plusDays(2)}',
        refillBy: '${today.plusMonths(1)}',
      );
      await seed(t, old);
      final before = await ledger(t);
      final g = host.goalsRepository!.state.value.goals.single;
      final event = host.goalsRepository!.state.value.events.single;
      await edit(t);
      expect(find.text('Old category (archived)'), findsOneWidget);
      expect(find.text('Unavailable category (gone)'), findsOneWidget);
      expect(find.text('Income category (unavailable)'), findsOneWidget);
      expect(find.text('Unavailable tag (gone-tag)'), findsOneWidget);
      expect(field('Refill by (optional)'), findsNothing);
      await enter(t, 'Name', 'Renamed goal');
      await tap(t, 'Save goal');
      final s = host.goalsRepository!.state.value;
      expect(s.options[g.id], old);
      expect(s.options[g.id]!.categoryIds, old.categoryIds);
      expect(
        (
          s.goals.single.id,
          s.goals.single.kind,
          s.goals.single.currency,
          s.goals.single.createdAt,
        ),
        (g.id, g.kind, g.currency, g.createdAt),
      );
      expect(s.events, contains(event));
      expect(s.events, hasLength(2));
      expect(await ledger(t), before);
      await host.close(t);
    },
  );

  testWidgets(
    'explicitly clearing all exposed options removes row through existing saver',
    (t) async {
      await boot(t);
      await seed(
        t,
        GoalOptions(
          note: 'clear me',
          categoryIds: const ['travel', 'gone'],
          tagIds: const ['holiday', 'gone-tag'],
          from: '$today',
          to: '$today',
          refillBy: '${today.plusDays(1)}',
        ),
        kind: Goal.emergency,
      );
      await edit(t);
      for (final label in [
        'Note (optional)',
        'Suggest from (optional)',
        'Suggest through (optional)',
        'Refill by (optional)',
      ]) {
        await enter(t, label, '');
      }
      for (final id in ['travel', 'gone']) {
        await select(t, 'category', id);
      }
      for (final id in ['holiday', 'gone-tag']) {
        await select(t, 'tag', id);
      }
      await tap(t, 'Save goal');
      expect(host.goalsRepository!.state.value.options, isEmpty);
      expect(
        (await t.runAsync(() => host.db.select(host.db.goalOptions).get()))!,
        isEmpty,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'catalogue disappearance keeps selected IDs visible and persisted until removal',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await fill(t);
      await options(t);
      await t.runAsync(() async {
        await (host.db.delete(
          host.db.categories,
        )..where((c) => c.id.equals('travel'))).go();
        await (host.db.delete(
          host.db.tags,
        )..where((tag) => tag.id.equals('holiday'))).go();
      });
      await host.settle(t);
      expect(find.text('Unavailable category (travel)'), findsOneWidget);
      expect(find.text('Unavailable tag (holiday)'), findsOneWidget);
      expect(t.widget<FilterChip>(filter('category', 'travel')).selected, true);
      expect(t.widget<FilterChip>(filter('tag', 'holiday')).selected, true);
      await tap(t, 'Save goal');
      final s = host.goalsRepository!.state.value;
      expect(s.options[s.goals.single.id]!.categoryIds, ['travel']);
      expect(s.options[s.goals.single.id]!.tagIds, ['holiday']);
      await host.close(t);
    },
  );

  testWidgets(
    'scalar option draft survives tab recreation and Back clears it',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await tap(t, 'Emergency fund');
      await fill(t);
      await options(t, emergency: true);
      final original = t.state(find.byType(GoalForm));
      host.nav.openTab('home');
      await host.settle(t);
      expect(original.mounted, false);
      host.nav.openTab('more');
      await host.settle(t);
      expect(
        t.widget<TextField>(field('Note (optional)')).controller!.text,
        'Synthetic note',
      );
      expectGoalDate(t, 'Suggest from (optional)', DateTime.parse('${today.minusDays(1)}'));
      expectGoalDate(t, 'Refill by (optional)', DateTime.parse('${today.plusMonths(2)}'));
      expect(t.widget<FilterChip>(filter('category', 'travel')).selected, true);
      expect(t.widget<FilterChip>(filter('tag', 'holiday')).selected, true);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      await tap(t, 'New goal');
      expect(
        t.widget<TextField>(field('Note (optional)')).controller!.text,
        '',
      );
      await tap(t, 'Suggest purchases');
      expect(t.widget<FilterChip>(filter('category', 'travel')).selected, false);
      expect(t.widget<FilterChip>(filter('tag', 'holiday')).selected, false);
      expect(field('Refill by (optional)'), findsNothing);
      await host.close(t);
    },
  );

  testWidgets(
    'canonical note date window and refill validation retains draft without partial save',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await tap(t, 'Emergency fund');
      await fill(t);
      await enter(t, 'Note (optional)', 'x' * 501);
      await tap(t, 'Save goal');
      expect(
        find.text('Use a note of at most 500 characters.'),
        findsOneWidget,
      );
      expect(host.goalsRepository!.state.value.goals, isEmpty);
      await enter(t, 'Note (optional)', 'x' * 500);
      await tap(t, 'Suggest purchases');
      await enter(t, 'Suggest from (optional)', 'bad');
      expect(host.goalsRepository!.state.value.goals, isEmpty);
      expectGoalDate(t, 'Suggest from (optional)', null);
      await enter(t, 'Suggest from (optional)', '$today');
      await enter(t, 'Suggest through (optional)', '${today.minusDays(1)}');
      await tap(t, 'Save goal');
      expect(
        find.text('The suggestion window ends before it starts.'),
        findsOneWidget,
      );
      await enter(t, 'Suggest through (optional)', '$today');
      await enter(t, 'Refill by (optional)', '2030-02-30');
      expectGoalDate(t, 'Refill by (optional)', null);
      expect(host.goalsRepository!.state.value.goals, isEmpty);
      expect(
        (await t.runAsync(() => host.db.select(host.db.goalOptions).get()))!,
        isEmpty,
      );
      await enter(t, 'Refill by (optional)', '${today.plusDays(1)}');
      await tap(t, 'Save goal');
      final s = host.goalsRepository!.state.value;
      expect(s.options[s.goals.single.id]!.note.length, 500);
      expect(s.events, hasLength(1));
      await host.close(t);
    },
  );

  testWidgets(
    'busy queued create freezes all option controls and saves displayed values',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await tap(t, 'Emergency fund');
      await fill(t);
      await options(t, emergency: true);
      final entered = Completer<void>(), release = Completer<void>();
      late Future<void> gate;
      await t.runAsync(() async {
        gate = host.runtime.boundary.mutate(() async {
          entered.complete();
          await release.future;
        });
        await entered.future;
      });
      final save = find.widgetWithText(FilledButton, 'Save goal');
      await Scrollable.ensureVisible(t.element(save), alignment: 0.5);
      await t.pumpAndSettle();
      await t.tap(save);
      await t.pump();
      expect(find.text('Saving…'), findsOneWidget);
      expect(t.widget<TextField>(field('Note (optional)')).enabled, false);
      for (final label in ['Suggest from (optional)', 'Suggest through (optional)', 'Refill by (optional)']) {
        expect(t.widget<OrbitListRow>(field(label)).onTap, isNull);
      }
      for (final f in [
        filter('category', 'travel'),
        filter('tag', 'holiday'),
      ]) {
        expect(t.widget<FilterChip>(f).onSelected, isNull);
      }
      await t.ensureVisible(filter('tag', 'holiday'));
      await t.tap(filter('tag', 'holiday'));
      await t.pump();
      expect(t.widget<FilterChip>(filter('tag', 'holiday')).selected, true);
      await t.runAsync(() async {
        release.complete();
        await gate;
      });
      await host.settle(t);
      final s = host.goalsRepository!.state.value;
      expect(s.options[s.goals.single.id]!.note, 'Synthetic note');
      expect(s.options[s.goals.single.id]!.tagIds, ['holiday']);
      await host.close(t);
    },
  );

  testWidgets(
    'options write failure rolls back goal/history and keeps a retryable draft',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await fill(t);
      await enter(t, 'Note (optional)', 'Retry this note');
      await t.runAsync(
        () => host.db.customStatement(
          "CREATE TRIGGER fail_options BEFORE INSERT ON goal_options BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END",
        ),
      );
      await tap(t, 'Save goal');
      expect(
        (await t.runAsync(() => host.db.select(host.db.goals).get()))!,
        isEmpty,
      );
      expect(
        (await t.runAsync(() => host.db.select(host.db.goalEvents).get()))!,
        isEmpty,
      );
      expect(
        (await t.runAsync(() => host.db.select(host.db.goalOptions).get()))!,
        isEmpty,
      );
      expect(
        t.widget<TextField>(field('Note (optional)')).controller!.text,
        'Retry this note',
      );
      await t.runAsync(
        () => host.db.customStatement('DROP TRIGGER fail_options'),
      );
      await tap(t, 'Save goal');
      expect(host.goalsRepository!.state.value.goals, hasLength(1));
      expect(host.goalsRepository!.state.value.events, hasLength(1));
      await host.close(t);
    },
  );

  testWidgets(
    'recreated options draft keeps original generation and refuses replacement data',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await fill(t);
      await options(t);
      host.nav.openTab('home');
      await host.settle(t);
      host.runtime.datasetGeneration.value++;
      await host.settle(t);
      host.nav.openTab('more');
      await host.settle(t);
      await tap(t, 'Save goal');
      expect(
        find.text('The dataset changed. Reopen this goal before saving.'),
        findsOneWidget,
      );
      expect(
        t.widget<TextField>(field('Note (optional)')).controller!.text,
        'Synthetic note',
      );
      expect(t.widget<FilterChip>(filter('category', 'travel')).selected, true);
      expect(
        (await t.runAsync(() => host.db.select(host.db.goals).get()))!,
        isEmpty,
      );
      expect(
        (await t.runAsync(() => host.db.select(host.db.goalOptions).get()))!,
        isEmpty,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'concurrent revision refuses edit without replacing newer options or history',
    (t) async {
      await boot(t);
      await seed(t, const GoalOptions(note: 'Original'));
      await edit(t);
      await enter(t, 'Note (optional)', 'Stale options');
      final repo = host.goalsRepository!;
      final g = repo.state.value.goals.single;
      await t.runAsync(
        () => repo.save(
          g,
          expectedGeneration: repo.generationToken,
          expectedRevision: g.revision,
          options: const GoalOptions(note: 'Newer options'),
        ),
      );
      await host.settle(t);
      final before = (await t.runAsync(() => GoalsModule(host.db).capture()))!.rows;
      await tap(t, 'Save goal');
      expect(
        find.text('This goal changed. Reopen it before saving.'),
        findsOneWidget,
      );
      expect(
        t.widget<TextField>(field('Note (optional)')).controller!.text,
        'Stale options',
      );
      expect(
        (await t.runAsync(() => GoalsModule(host.db).capture()))!.rows,
        before,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'sinking renewal does not expose options or rewrite existing values',
    (t) async {
      await boot(t);
      const old = GoalOptions(
        note: 'Retain across renewal',
        categoryIds: ['gone'],
        refillBy: '2030-01-01',
      );
      await seed(t, old, kind: Goal.sinking);
      await tap(t, 'Synthetic goal');
      await tap(t, 'Renew recurring cost');
      expect(field('Note (optional)'), findsNothing);
      expect(filter('category', 'gone'), findsNothing);
      await enter(
        t,
        'Next monthly contribution date',
        '${today.plusMonths(1)}',
      );
      await tap(t, 'Renew');
      expect(host.goalsRepository!.state.value.goals.single.cycle, 2);
      expect(host.goalsRepository!.state.value.options['goal'], old);
      await host.close(t);
    },
  );
}
