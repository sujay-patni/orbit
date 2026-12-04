import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/design_system/pickers/selectors.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/presentation/goals_forms.dart';

import '../../more/more_test_host.dart';
import 'goal_form_actions.dart';

const labels = {
  Goal.saving: 'Savings goal',
  Goal.sinking: 'Recurring cost',
  Goal.planned: 'One-off purchase',
  Goal.emergency: 'Emergency fund',
};

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());
  Finder field(String label) => goalFormControl(label);
  Future<void> tap(WidgetTester t, String label) async {
    await tapGoalControl(t, label);
    await host.settle(t);
  }

  Future<void> enter(WidgetTester t, String label, String value) => enterGoalField(t, label, value);

  Future<void> boot(WidgetTester t, {bool hidden = false}) async {
    await host.boot(t, route: 'goals', withGoals: true, hidden: hidden);
    await host.settle(t);
  }

  Future<void> fill(WidgetTester t, {String currency = 'INR'}) async {
    await enter(t, 'Name', 'Synthetic goal');
    await enter(t, 'Target amount ($currency)', '100.25');
    await enter(t, 'Next monthly contribution date', '2030-01-31');
  }

  Future<void> seed(WidgetTester t, String kind) async {
    final repo = host.goalsRepository!;
    await t.runAsync(
      () => repo.save(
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
        expectedGeneration: repo.generationToken,
        expectedRevision: null,
      ),
    );
    await host.settle(t);
  }

  Future<void> noMoneyWrites(WidgetTester t) async => expect(
    (await t.runAsync(() => OrbitDao(host.db).snapshot()))!.txs,
    isEmpty,
  );

  for (final kind in [Goal.planned, Goal.emergency]) {
    testWidgets(
      'create $kind using real form/repository with privacy and correct list/detail labels',
      (t) async {
        await boot(t, hidden: true);
        await tap(t, 'New goal');
        expect(find.text('Amounts are visible while editing.'), findsOneWidget);
        expect(goalSelected(t, 'Type'), Goal.saving);
        await t.tap(goalSelector('Type'));
        await t.pumpAndSettle();
        for (final label in labels.values) {
          expect(find.text(label), findsWidgets);
        }
        await t.tap(find.byTooltip('Close'));
        await t.pumpAndSettle();
        await tap(t, labels[kind]!);
        await fill(t);
        await tap(t, 'Save goal');
        await t.drag(find.byType(ListView), const Offset(0, 1500));
        await host.settle(t);
        final snapshot = host.goalsRepository!.state.value;
        expect(
          (
            snapshot.goals.single.kind,
            snapshot.goals.single.currency,
            snapshot.goals.single.targetMinor,
          ),
          (kind, 'INR', 10025),
        );
        expect(find.text(labels[kind]!), findsOneWidget);
        expect(find.text('••••'), findsWidgets);
        expect(find.textContaining('₹100.25'), findsNothing);
        expect(find.text('Amounts are visible while editing.'), findsNothing);
        await noMoneyWrites(t);
        expect(
          (await t.runAsync(() => GoalsModule(host.db).capture()))!.findings,
          isEmpty,
        );
        await t.tap(find.byTooltip('Back'));
        await host.settle(t);
        expect(find.text(labels[kind]!), findsOneWidget);
        expect(find.text('Synthetic goal'), findsOneWidget);
        await host.close(t);
      },
    );
  }

  testWidgets('untouched create preserves Savings default and INR', (t) async {
    await boot(t);
    await tap(t, 'New goal');
    await fill(t);
    await tap(t, 'Save goal');
    final g = host.goalsRepository!.state.value.goals.single;
    expect((g.kind, g.currency), (Goal.saving, 'INR'));
    await noMoneyWrites(t);
    await host.close(t);
  });

  for (final kind in Goal.kinds) {
    testWidgets(
      'existing $kind has immutable kind/currency and accurate read-only edit/list labels',
      (t) async {
        await boot(t);
        await seed(t, kind);
        final before = host.goalsRepository!.state.value.goals.single;
        final history = host.goalsRepository!.state.value.events.single;
        expect(find.text(labels[kind]!), findsOneWidget);
        await tap(t, 'Synthetic goal');
        expect(
          find.text(
            kind == Goal.sinking ? 'Recurring cost · cycle 1' : labels[kind]!,
          ),
          findsOneWidget,
        );
        await tap(t, 'Edit');
        expect(find.text(labels[kind]!), findsOneWidget);
        expect(goalSelector('Type'), findsNothing);
        expect(goalSelector('Currency'), findsNothing);
        expect(find.byType(FilterChip), findsNothing);
        await enter(t, 'Name', 'Edited synthetic goal');
        await tap(t, 'Save goal');
        final after = host.goalsRepository!.state.value.goals.single;
        expect(
          (after.id, after.kind, after.currency, after.cycle, after.createdAt),
          (before.id, kind, before.currency, before.cycle, before.createdAt),
        );
        expect(after.revision, before.revision + 1);
        expect(host.goalsRepository!.state.value.events, contains(history));
        expect(host.goalsRepository!.state.value.events, hasLength(2));
        await noMoneyWrites(t);
        await host.close(t);
      },
    );
  }

  testWidgets(
    'kind/currency and draft survive real tab recreation; Back starts a fresh default draft',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await tap(t, 'Emergency fund');
      await tap(t, 'USD');
      await fill(t, currency: 'USD');
      final original = t.state(find.byType(GoalForm));
      host.nav.openTab('home');
      await host.settle(t);
      expect(original.mounted, false);
      host.nav.openTab('more');
      await host.settle(t);
      expect(goalSelected(t, 'Type'), Goal.emergency);
      expect(goalSelected(t, 'Currency'), 'USD');
      expect(
        t.widget<TextField>(field('Name')).controller!.text,
        'Synthetic goal',
      );
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      await tap(t, 'New goal');
      expect(goalSelected(t, 'Type'), Goal.saving);
      expect(goalSelected(t, 'Currency'), 'INR');
      expect(t.widget<TextField>(field('Name')).controller!.text, '');
      await host.close(t);
    },
  );

  testWidgets(
    'busy real save freezes kind/currency and stores the displayed selection',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await tap(t, 'One-off purchase');
      await tap(t, 'USD');
      await fill(t, currency: 'USD');
      final entered = Completer<void>(), release = Completer<void>();
      late Future<void> barrier;
      await t.runAsync(() async {
        barrier = host.runtime.boundary.mutate(() async {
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
      expect(t.widget<SelectorField<String>>(goalSelector('Type')).enabled, false);
      expect(t.widget<SelectorField<String>>(goalSelector('Currency')).enabled, false);
      expect(t.widget<TextField>(field('Name')).enabled, false);
      expect(goalSelected(t, 'Type'), Goal.planned);
      expect(goalSelected(t, 'Currency'), 'USD');
      await t.runAsync(() async {
        release.complete();
        await barrier;
      });
      await host.settle(t);
      final g = host.goalsRepository!.state.value.goals.single;
      expect((g.kind, g.currency), (Goal.planned, 'USD'));
      await noMoneyWrites(t);
      await host.close(t);
    },
  );

  testWidgets(
    'invalid input retains selected kind and recoverable form values',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await tap(t, 'Emergency fund');
      await fill(t);
      await enter(t, 'Target amount (INR)', '1.001');
      expect(t.widget<TextField>(field('Target amount (INR)')).controller!.text, '1.00');
      await enter(t, 'Target amount (INR)', '0');
      await tap(t, 'Save goal');
      expect(
        find.text('Enter a positive amount with at most two decimal places.'),
        findsOneWidget,
      );
      expect(goalSelected(t, 'Type'), Goal.emergency);
      expect(host.goalsRepository!.state.value.goals, isEmpty);
      await enter(t, 'Target amount (INR)', '100');
      await tap(t, 'Save goal');
      expect(
        host.goalsRepository!.state.value.goals.single.kind,
        Goal.emergency,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'new-kind draft keeps original generation after recreation and refuses replacement data',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await tap(t, 'One-off purchase');
      await fill(t);
      host.nav.openTab('home');
      await host.settle(t);
      host.runtime.datasetGeneration.value++;
      await host.settle(t);
      host.nav.openTab('more');
      await host.settle(t);
      expect(goalSelected(t, 'Type'), Goal.planned);
      await tap(t, 'Save goal');
      expect(
        find.text('The dataset changed. Reopen this goal before saving.'),
        findsOneWidget,
      );
      expect(host.goalsRepository!.state.value.goals, isEmpty);
      expect(t.widget<SelectorField<String>>(goalSelector('Type')).enabled, isTrue);
      await noMoneyWrites(t);
      await host.close(t);
    },
  );

  testWidgets(
    'emergency edit retains original revision and refuses concurrent changes without rewriting identity/history',
    (t) async {
      await boot(t);
      await seed(t, Goal.emergency);
      await tap(t, 'Synthetic goal');
      await tap(t, 'Edit');
      await enter(t, 'Name', 'Stale draft');
      final repo = host.goalsRepository!;
      final g = repo.state.value.goals.single;
      await t.runAsync(
        () => repo.save(
          g.copyWith(name: 'Concurrent edit'),
          expectedGeneration: repo.generationToken,
          expectedRevision: g.revision,
        ),
      );
      await host.settle(t);
      final before = (await t.runAsync(() => GoalsModule(host.db).capture()))!.rows;
      await tap(t, 'Save goal');
      expect(
        find.text('This goal changed. Reopen it before saving.'),
        findsOneWidget,
      );
      expect(find.text('Emergency fund'), findsOneWidget);
      expect(goalSelector('Type'), findsNothing);
      expect(
        (await t.runAsync(() => GoalsModule(host.db).capture()))!.rows,
        before,
      );
      expect(
        t.widget<TextField>(field('Name')).controller!.text,
        'Stale draft',
      );
      await noMoneyWrites(t);
      await host.close(t);
    },
  );
}
