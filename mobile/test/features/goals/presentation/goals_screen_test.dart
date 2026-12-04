import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/features/accounts/presentation/accounts_routes.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/presentation/goals_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/orbit_guidelines.dart';
import '../../more/more_test_host.dart';
import 'goal_form_actions.dart';

const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const group = AccountGroup(
  id: 'g',
  name: 'Cash',
  kind: GroupKind.cash,
  sortOrder: 0,
);

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());
  Future<void> boot(
    WidgetTester t, {
    bool hidden = false,
    bool funded = false,
  }) async {
    await host.boot(
      t,
      route: 'goals',
      hidden: hidden,
      withGoals: true,
      accounts: [cash],
      groups: [group],
      txs: [
        if (funded)
          const Tx(
            id: 'income',
            type: TxType.income,
            date: 1,
            accountId: 'cash',
            amount: 10000,
            createdAt: 1,
            updatedAt: 1,
          ),
      ],
    );
    await host.settle(t);
  }

  Future<void> seed(
    WidgetTester t, {
    String kind = Goal.saving,
    int events = 0,
  }) async {
    final repo = host.goalsRepository!;
    await t.runAsync(() async {
      final draft = Goal(
        id: 'goal',
        name: 'Emergency',
        kind: kind,
        currency: 'INR',
        targetMinor: 100000,
        dueDate: '2030-12-31',
        nextContributionDate: '2030-01-31',
        createdAt: 1,
        updatedAt: 1,
      );
      await repo.save(
        draft,
        expectedGeneration: repo.generationToken,
        expectedRevision: null,
      );
      for (var i = 0; i < events; i++) {
        await repo.save(
          draft,
          expectedGeneration: repo.generationToken,
          expectedRevision: i,
        );
      }
    });
    await host.settle(t);
  }

  Finder field(String label) => goalFormControl(label);
  Future<void> enter(WidgetTester t, String label, String value) => enterGoalField(t, label, value);

  Future<void> tap(WidgetTester t, String label) async {
    await tapGoalControl(t, label);
    await host.settle(t);
  }

  Future<void> detail(WidgetTester t) => tap(t, 'Emergency');

  testWidgets(
    'Goals empty/archived/loading states use real readiness, no tabs, and Back returns to More',
    (t) async {
      t.view.physicalSize = const Size(360, 780);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await boot(t, hidden: true);
      final semantics = t.ensureSemantics();
      try {
        await expectMeetsOrbitGuidelines(t);
        await tap(t, 'New goal');
        await expectMeetsOrbitGuidelines(t);
        await t.tap(find.byTooltip('Back'));
        await host.settle(t);
      } finally {
        semantics.dispose();
      }
      expect(find.text('Money'), findsNothing);
      expect(
        find.text(
          'Save for something specific.',
        ),
        findsOneWidget,
      );
      await tap(t, 'Archived');
      expect(find.text('No archived goals.'), findsOneWidget);
      host.runtime.startup.value = const StartupRecovering();
      await host.settle(t);
      expect(find.text('Loading goals and current balances…'), findsOneWidget);
      expect(find.text('New goal'), findsNothing);
      host.runtime.startup.value = const StartupReady();
      await host.settle(t);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      await host.close(t);
    },
  );

  testWidgets(
    'New goal validates exact amounts/dates and persists trimmed sinking goal without ledger changes',
    (t) async {
      await boot(t, hidden: true);
      await tap(t, 'New goal');
      expect(find.text('Amounts are visible while editing.'), findsOneWidget);
      await enter(t, 'Name', '  Insurance  ');
      await tap(t, 'Recurring cost');
      await enter(t, 'Target amount (INR)', '1.001');
      expect(t.widget<TextField>(field('Target amount (INR)')).controller!.text, '1.00');
      await enter(t, 'Target amount (INR)', '0');
      await tap(t, 'Save goal');
      expect(
        find.text('Enter a positive amount with at most two decimal places.'),
        findsOneWidget,
      );
      await enter(t, 'Target amount (INR)', '2500.50');
      await enter(t, 'Target date (optional)', 'bad');
      expectGoalDate(t, 'Target date (optional)', null);
      expect(field('Target date (optional)'), findsOneWidget);
      expect(field('Note (optional)'), findsOneWidget);
      await enter(t, 'Target date (optional)', '2030-12-31');
      await enter(t, 'Next monthly contribution date', '2030-01-31');
      await tap(t, 'Save goal');
      final row = (await t.runAsync(() => host.db.select(host.db.goals).get()))!.single;
      expect(
        (row.name, row.kind, row.targetMinor, row.dueDate),
        ('Insurance', Goal.sinking, 250050, '2030-12-31'),
      );
      expect(find.text('Amounts are visible while editing.'), findsNothing);
      expect(find.text('••••'), findsWidgets);
      expect(
        await t.runAsync(() => host.db.select(host.db.txs).get()),
        isEmpty,
      );
      expect(
        (await t.runAsync(() => GoalsModule(host.db).capture()))!.findings,
        isEmpty,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'Goal form draft/token survives actual tab recreation; changed dataset refuses save',
    (t) async {
      await boot(t);
      await tap(t, 'New goal');
      await enter(t, 'Name', 'Draft reserve');
      await enter(t, 'Target amount (INR)', '100');
      final first = t.state(find.byType(GoalsScreen));
      host.nav.openTab('home');
      await host.settle(t);
      expect(first.mounted, isFalse);
      host.nav.openTab('more');
      await host.settle(t);
      expect(
        t.widget<TextField>(field('Name')).controller!.text,
        'Draft reserve',
      );
      expect(
        t.widget<TextField>(field('Target amount (INR)')).controller!.text,
        '100',
      );
      host.runtime.datasetGeneration.value++;
      await host.settle(t);
      await tap(t, 'Save goal');
      expect(
        find.text('The dataset changed. Reopen this goal before saving.'),
        findsOneWidget,
      );
      expect(
        await t.runAsync(() => host.db.select(host.db.goals).get()),
        isEmpty,
      );
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(find.text('Goals'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets('goal funding gate opens the normal account creator with an eligible preset', (t) async {
    await host.boot(
      t,
      route: 'goals',
      withGoals: true,
      accounts: [cash.copyWith(hidden: true)],
      groups: [group],
      testRoutes: accountsRoutes,
    );
    await host.settle(t);
    expect(host.goalsRepository!.ready.value, isTrue);
    await seed(t);
    await detail(t);
    await t.scrollUntilVisible(find.text('Reserve money'), 150);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Reserve money')).onPressed, isNull);
    await tap(t, 'Add account');
    final route = Uri.parse(host.nav.current);
    expect(route.path, 'accountEdit/new');
    expect(route.queryParameters, {'kind': GroupKind.bank, 'currency': 'INR'});
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip('Back'));
    await host.settle(t);
    expect(host.nav.current, 'goals');
    await host.close(t);
  });

  testWidgets(
    'reserve/release revalidates current capacity, masks detail and records history without moving money',
    (t) async {
      await boot(t, funded: true, hidden: true);
      await seed(t);
      await detail(t);
      await tap(t, 'Reserve money');
      expect(find.text('Free'), findsOneWidget);
      expect(find.text('₹100.00'), findsOneWidget);
      await enter(t, 'Reserve from Cash (INR)', '200');
      await tap(t, 'Save reservations');
      expect(
        find.text(
          'There is not enough unreserved money in Cash. Release another reservation or reduce this amount.',
        ),
        findsOneWidget,
      );
      await enter(t, 'Reserve from Cash (INR)', '50');
      await tap(t, 'Save reservations');
      expect(find.text('••••'), findsWidgets);
      expect(
        (await t.runAsync(() => host.db.select(host.db.goalAllocations).get()))!.single.amountMinor,
        5000,
      );
      await tap(t, 'Reserve money');
      await enter(t, 'Reserve from Cash (INR)', '0');
      await tap(t, 'Save reservations');
      expect(
        await t.runAsync(() => host.db.select(host.db.goalAllocations).get()),
        isEmpty,
      );
      expect(
        (await t.runAsync(() => host.db.select(host.db.txs).get()))!.single.amount,
        10000,
      );
      expect(
        (await t.runAsync(() => GoalsModule(host.db).capture()))!.findings,
        isEmpty,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'Archive Cancel/Confirm and Reopen use captured row revision and explicit dialogs',
    (t) async {
      await boot(t, funded: true);
      await seed(t);
      await detail(t);
      await tap(t, 'Archive');
      expect(
        find.text(
          'All reservations will be released. The goal and its history stay available.',
        ),
        findsOneWidget,
      );
      await t.tapAt(const Offset(4, 4));
      await host.settle(t);
      expect(find.text('Archive this goal?'), findsNothing);
      await tap(t, 'Archive');
      await tap(t, 'Cancel');
      expect(
        (await t.runAsync(() => host.db.select(host.db.goals).get()))!.single.archived,
        0,
      );
      await tap(t, 'Archive');
      final repo = host.goalsRepository!;
      await t.runAsync(
        () => repo.save(
          Goal(
            id: 'goal',
            name: 'Emergency',
            kind: Goal.saving,
            currency: 'INR',
            targetMinor: 100000,
            dueDate: null,
            nextContributionDate: '2030-01-31',
            createdAt: 1,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
          expectedGeneration: repo.generationToken,
          expectedRevision: 0,
        ),
      );
      await host.settle(t);
      await tap(t, 'Confirm');
      expect(find.text('Archive this goal?'), findsOneWidget);
      expect(
        (await t.runAsync(() => host.db.select(host.db.goals).get()))!.single.archived,
        0,
      );
      await tap(t, 'Cancel');
      await t.scrollUntilVisible(
        find.text('This goal changed. Reopen it before saving.'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('This goal changed. Reopen it before saving.'),
        findsOneWidget,
      );
      await tap(t, 'Archive');
      await tap(t, 'Confirm');
      expect(find.byType(PopupMenuButton<OrbitRowAction>), findsWidgets);
      await tap(t, 'Reopen');
      expect(
        find.text(
          'The goal will reopen with no money reserved. Review its target and dates before reserving again.',
        ),
        findsOneWidget,
      );
      await tap(t, 'Confirm');
      expect(
        (await t.runAsync(() => host.db.select(host.db.goals).get()))!.single.archived,
        0,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'Sinking renewal requires explicit new dates/target and releases the old cycle',
    (t) async {
      await boot(t, funded: true);
      await seed(t, kind: Goal.sinking);
      final repo = host.goalsRepository!;
      await t.runAsync(
        () => repo.allocate('goal', 0, {'cash': 500}, repo.generationToken),
      );
      await host.settle(t);
      await detail(t);
      await tap(t, 'Renew recurring cost');
      expectGoalDate(t, 'Target date (optional)', null);
      await enter(t, 'Target amount (INR)', '2000');
      await enter(t, 'Next monthly contribution date', '2031-01-31');
      expect(find.text('Renew'), findsOneWidget); // D4: carry is the default
      await tap(t, 'Carry it into the next cycle');
      await tap(t, 'Renew and release');
      final cycle = find.text('Recurring cost · cycle 2');
      await t.scrollUntilVisible(cycle, -250, scrollable: find.byType(Scrollable).first);
      expect(cycle, findsOneWidget);
      expect(
        await t.runAsync(() => host.db.select(host.db.goalAllocations).get()),
        isEmpty,
      );
      expect(
        (await t.runAsync(() => GoalsModule(host.db).capture()))!.findings,
        isEmpty,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'editing keeps captured revision and system Back returns through detail/list without writing',
    (t) async {
      await boot(t);
      await seed(t);
      await detail(t);
      await tap(t, 'Edit');
      expect(find.text('Savings goal'), findsOneWidget);
      expect(find.text('Recurring cost'), findsNothing);
      await enter(t, 'Name', 'Uncommitted edit');
      final repo = host.goalsRepository!;
      await t.runAsync(
        () => repo.save(
          Goal(
            id: 'goal',
            name: 'External edit',
            kind: Goal.saving,
            currency: 'INR',
            targetMinor: 100000,
            dueDate: null,
            nextContributionDate: '2030-01-31',
            createdAt: 1,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
          expectedGeneration: repo.generationToken,
          expectedRevision: 0,
        ),
      );
      await host.settle(t);
      await tap(t, 'Save goal');
      await t.scrollUntilVisible(
        find.text('This goal changed. Reopen it before saving.'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        (await t.runAsync(() => host.db.select(host.db.goals).get()))!.single.name,
        'External edit',
      );
      await host.nav.key.currentState!.maybePop();
      await host.settle(t);
      expect(host.nav.current, 'goals');
      expect(find.byType(TextField), findsNothing);
      await host.nav.key.currentState!.maybePop();
      await host.settle(t);
      expect(find.text('Goals'), findsOneWidget);
      await host.nav.key.currentState!.maybePop();
      await host.settle(t);
      expect(host.nav.current, 'more');
      await host.close(t);
    },
  );

  testWidgets(
    'funding draft restores on tab return and stale row revision rejects it',
    (t) async {
      await boot(t, funded: true);
      await seed(t);
      await detail(t);
      await tap(t, 'Reserve money');
      await enter(t, 'Reserve from Cash (INR)', '25');
      host.nav.openTab('home');
      await host.settle(t);
      host.nav.openTab('more');
      await host.settle(t);
      expect(
        t.widget<TextField>(field('Reserve from Cash (INR)')).controller!.text,
        '25',
      );
      final repo = host.goalsRepository!;
      await t.runAsync(
        () => repo.allocate('goal', 0, {'cash': 1000}, repo.generationToken),
      );
      await host.settle(t);
      await tap(t, 'Save reservations');
      expect(
        find.text('This goal changed. Reopen it before saving.'),
        findsOneWidget,
      );
      expect(
        (await t.runAsync(() => host.db.select(host.db.goalAllocations).get()))!.single.amountMinor,
        1000,
      );
      await host.close(t);
    },
  );

  testWidgets('history pagination and selected detail survive tab recreation', (
    t,
  ) async {
    await boot(t, hidden: true);
    await seed(t, events: 31);
    await detail(t);
    await t.scrollUntilVisible(
      find.text('Show older history'),
      500,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 40,
    );
    await tap(t, 'Show older history');
    expect(find.text('Show older history'), findsNothing);
    host.nav.openTab('home');
    await host.settle(t);
    host.nav.openTab('more');
    await host.settle(t);
    expect(host.nav.current, 'goals');
    expect(find.text('Show older history'), findsNothing);
    await t.tap(find.byTooltip('Back'));
    await host.settle(t);
    expect(find.text('Goals'), findsOneWidget);
    await host.close(t);
  });
  testWidgets('D4: renewal carries leftover reservations by default and records a carry', (t) async {
    await boot(t, funded: true);
    await seed(t, kind: Goal.sinking);
    final repo = host.goalsRepository!;
    await t.runAsync(() => repo.allocate('goal', 0, {'cash': 500}, repo.generationToken));
    await host.settle(t);
    await detail(t);
    await tap(t, 'Renew recurring cost');
    await enter(t, 'Target amount (INR)', '2000');
    await enter(t, 'Next monthly contribution date', '2031-01-31');
    await tap(t, 'Renew');
    expect(find.text('Recurring cost · cycle 2'), findsOneWidget);
    final rows = (await t.runAsync(() => host.db.select(host.db.goalAllocations).get()))!;
    expect(rows.single.amountMinor, 500);
    expect(repo.state.value.events.where((e) => e.kind == 'carry'), hasLength(1));
    expect((await t.runAsync(() => GoalsModule(host.db).capture()))!.findings, isEmpty);
    await host.close(t);
  });

  testWidgets('Complete a planned goal: summary first, leftover released, archived, no ledger writes', (t) async {
    await boot(t, funded: true);
    await seed(t, kind: Goal.planned);
    final repo = host.goalsRepository!;
    await t.runAsync(() => repo.allocate('goal', 0, {'cash': 500}, repo.generationToken));
    await host.settle(t);
    await detail(t);
    await tap(t, 'Complete goal');
    expect(find.text('Complete this goal?'), findsOneWidget);
    expect(find.textContaining('Released now'), findsOneWidget);
    await tap(t, 'Cancel');
    expect(repo.state.value.goals.single.archived, isFalse);
    await tap(t, 'Complete goal');
    await tap(t, 'Complete');
    expect(repo.state.value.goals.single.archived, isTrue);
    expect(await t.runAsync(() => host.db.select(host.db.goalAllocations).get()), isEmpty);
    expect(repo.state.value.events.where((e) => e.kind == 'complete'), hasLength(1));
    expect(await t.runAsync(() => host.db.select(host.db.txs).get()), hasLength(1));
    expect(find.text('Complete goal'), findsNothing);
    await host.close(t);
  });

  testWidgets('Complete is offered only for planned goals', (t) async {
    await boot(t);
    await seed(t);
    await detail(t);
    expect(find.text('Complete goal'), findsNothing);
    await host.close(t);
  });
}
