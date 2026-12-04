import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/presentation/goals_home_card.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/home/presentation/home_card_view.dart';

import '../../more/more_test_host.dart';

class TrackingGoals extends GoalsRepository {
  TrackingGoals(super.runtime, {required super.clock});
  int reads = 0;
  @override
  Future<void> refresh() {
    reads++;
    return super.refresh();
  }
}

void main() {
  testWidgets(
    'real lazy source shares one observation, refreshes on reattach and invalidates recovery/restore/day/disposal',
    (t) async {
      final h = MoreTestHost();
      await h.boot(t, route: 'settings', withGoals: true);
      await h.settle(t);
      var now = DateTime(2026, 11, 16, 12);
      final repo = TrackingGoals(h.runtime, clock: () => now)..markLedgerReady();
      final model = GoalsCardModel(h.runtime, repository: repo);
      expect(repo.reads, 0);
      expect(model.value, isA<HomeCardLoading>());
      void first() {}
      void second() {}
      model.addListener(first);
      await h.settle(t);
      expect(model.value, isA<HomeCardNotSetUp>());
      final reads = repo.reads;
      model.addListener(second);
      expect(repo.reads, reads);
      await t.runAsync(
        () => repo.save(
          const Goal(
            id: 'g',
            name: 'Synthetic',
            kind: Goal.planned,
            currency: 'INR',
            targetMinor: 10000,
            dueDate: '2026-12-16',
            nextContributionDate: '2026-11-16',
            createdAt: 1,
            updatedAt: 1,
          ),
          expectedGeneration: repo.generationToken,
          expectedRevision: null,
        ),
      );
      await h.settle(t);
      expect(model.value, isA<HomeCardReady>());
      model.removeListener(first);
      expect(model.value, isA<HomeCardReady>());
      model.removeListener(second);
      expect(model.value, isA<HomeCardLoading>());
      final stopped = repo.reads;
      model.addListener(first);
      expect(model.value, isA<HomeCardLoading>());
      await h.settle(t);
      expect(repo.reads, greaterThan(stopped));
      final entered = Completer<void>(), release = Completer<void>();
      late Future<void> gate;
      await t.runAsync(() async {
        gate = h.runtime.boundary.mutate(() async {
          entered.complete();
          await release.future;
        });
        await entered.future;
      });
      h.runtime.datasetGeneration.value++;
      await t.pump();
      expect(model.value, isA<HomeCardLoading>());
      await t.runAsync(() async {
        release.complete();
        await gate;
      });
      await h.settle(t);
      expect(model.value, isA<HomeCardReady>());
      h.runtime.startup.value = const StartupRecovering();
      await t.pump();
      expect(model.value, isA<HomeCardLoading>());
      h.runtime.startup.value = const StartupReady();
      await h.settle(t);
      expect(model.value, isA<HomeCardReady>());
      now = now.add(const Duration(days: 1));
      expect(model.value, isA<HomeCardLoading>());
      repo.refreshClock();
      await h.settle(t);
      expect((model.value as HomeCardReady).asOf, LocalDate(2026, 11, 17));
      model.dispose();
      expect(model.value, isA<HomeCardLoading>());
      final singleton = GoalsCardModel.of(h.runtime);
      expect(identical(singleton, GoalsCardModel.of(h.runtime)), true);
      GoalsCardModel.disposeFor(h.runtime);
      expect(singleton.value, isA<HomeCardLoading>());
      GoalsCardModel.disposeFor(h.runtime);
      await repo.dispose();
      await h.close(t);
    },
  );
  testWidgets(
    'actual Home body renders structured Goals amount/privacy and setup target',
    (t) async {
      Future<void> render(
        HomeCardState state, {
        bool hidden = false,
        ValueChanged<HomeTarget>? setup,
      }) => t.pumpWidget(
        MaterialApp(
          theme: orbitTheme(),
          home: AmountPrivacy(
            hidden: hidden,
            enabled: true,
            toggle: () {},
            child: Scaffold(
              body: HomeCardBody(
                state: state,
                today: LocalDate(2026, 11, 16),
                onRetry: () {},
                onSetUp: setup ?? (_) {},
              ),
            ),
          ),
        ),
      );
      final state = HomeCardReady(
        asOf: LocalDate(2026, 11, 16),
        lines: const [
          HomeLine(
            label: 'Reserved',
            value: HomeAmount(minor: 12345, currency: 'INR'),
          ),
        ],
      );
      await render(state);
      expect(find.text('₹123.45'), findsOneWidget);
      await render(state, hidden: true);
      expect(find.text('••••'), findsOneWidget);
      expect(find.text('₹123.45'), findsNothing);
      HomeTarget? target;
      await render(
        GoalsHomeCard.stateOf(
          const GoalsSnapshot(loaded: true),
          LocalDate(2026, 11, 16),
        ),
        setup: (v) => target = v,
      );
      await t.tap(find.text('Set a goal'));
      expect((target as PushRoute).route, 'goals');
      await render(const HomeCardLoading());
      expect(find.text('Loading…'), findsOneWidget);
    },
  );
}
