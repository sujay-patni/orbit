import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_cash_summary.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/features/goals/domain/goal_summary.dart';
import 'package:orbit/features/home/home.dart'
    show
        HomeAmount,
        HomeAttention,
        HomeCardLoading,
        HomeCardNotSetUp,
        HomeCardReady,
        HomeCardSource,
        HomeCardState,
        HomeCardUnavailable,
        HomeLine,
        PushRoute;

abstract final class GoalsHomeCard {
  static const source = HomeCardSource(
    id: 'goals',
    title: 'Goals',
    open: PushRoute('goals'),
    watch: GoalsCardModel.of,
  );

  /// Delegation only: R1 owns the serial move/forwarding of this existing helper.
  static HomeCash cashOf(GoalsSnapshot snapshot, String currency) => homeCash(snapshot, currency);

  static HomeCardState stateOf(
    GoalsSnapshot s,
    LocalDate asOf, {
    bool ready = true,
  }) {
    if (!ready) return const HomeCardLoading();
    final read = GoalSummaries.current(s, asOf);
    if (read is GoalsLoading<GoalsOverview>) return const HomeCardLoading();
    if (read is! GoalsReady<GoalsOverview>) {
      return const HomeCardUnavailable(GoalSummaries.unavailable);
    }
    final overview = read.value;
    final active = overview.goals.where((g) => !g.goal.archived).toList();
    if (active.isEmpty) {
      return const HomeCardNotSetUp(
        prompt: 'Set a goal',
        target: PushRoute('goals'),
      );
    }
    final currencies = active.map((g) => g.goal.currency).toSet().toList()..sort();
    final lines = <HomeLine>[
      for (final c in currencies)
        HomeLine(
          label: 'Reserved',
          value: HomeAmount(
            minor: overview.currencies[c]!.reserved,
            currency: c,
          ),
        ),
      for (final c in currencies)
        if (overview.currencies[c]!.held > 0)
          HomeLine(
            label: 'Waiting for card payment',
            value: HomeAmount(minor: overview.currencies[c]!.held, currency: c),
          ),
    ];
    final next =
        active
            .where(
              (g) => g.contribution.monthly != null && g.contribution.first != null,
            )
            .toList()
          ..sort((a, b) {
            final date = a.contribution.first!.compareTo(b.contribution.first!);
            return date != 0 ? date : a.goal.id.compareTo(b.goal.id);
          });
    if (next.isNotEmpty) {
      final g = next.first;
      lines.add(
        HomeLine(
          label: 'Next: ${g.goal.name}',
          value: HomeAmount(
            minor: g.contribution.monthly!,
            currency: g.goal.currency,
          ),
        ),
      );
    }
    final attention = <HomeAttention>[
      for (final d in overview.shortfalls)
        HomeAttention(
          id: 'goals.short.${d.accountId}',
          text: 'An account is short of its goal reservations by {amount}.',
          amount: HomeAmount(minor: d.minor, currency: d.currency),
          severity: 3,
          target: const PushRoute('goals'),
        ),
      for (final l in s.links)
        if (GoalLinkEngine.repaymentRecorded(s, l))
          HomeAttention(
            id: 'goals.hold.${l.id}',
            text: 'Card payment recorded — release {amount} held for a goal?',
            amount: HomeAmount(
              minor: l.holdMinor,
              currency: overview.goals.firstWhere((g) => g.goal.id == l.goalId).goal.currency,
            ),
            severity: 2,
            target: PushRoute('goal/${Uri.encodeComponent(l.goalId)}'),
          ),
      for (final g in active)
        if (g.attention.contains(GoalAttentionReason.renewalDue))
          HomeAttention(
            id: 'goals.renew.${g.goal.id}',
            text: 'A sinking fund is due for renewal.',
            severity: 2,
            target: PushRoute('goal/${Uri.encodeComponent(g.goal.id)}'),
          ),
    ];
    return HomeCardReady(
      asOf: asOf,
      lines: List.unmodifiable(lines.take(3)),
      attention: List.unmodifiable(attention),
      coverage: currencies.length > 3 ? 'Shows three of ${currencies.length} currencies' : null,
    );
  }
}

/// One lazy listener per runtime, with a fresh canonical read on every start/context change.
/// Does not own or dispose the shared repository; R1 wires disposeFor at shell teardown.
class GoalsCardModel extends ChangeNotifier implements ValueListenable<HomeCardState> {
  GoalsCardModel(this.runtime, {GoalsRepository? repository}) : repository = repository ?? GoalsRepository.of(runtime);
  final OrbitRuntime runtime;
  final GoalsRepository repository;
  static final _instances = Expando<GoalsCardModel>();
  static GoalsCardModel of(OrbitRuntime runtime) => _instances[runtime] ??= GoalsCardModel(runtime);
  static void disposeFor(OrbitRuntime runtime) {
    _instances[runtime]?.dispose();
    _instances[runtime] = null;
  }

  bool _active = false, _disposed = false, _fresh = false;
  int _epoch = 0, _generation = -1;
  HomeCardState _value = const HomeCardLoading();
  @override
  HomeCardState get value {
    if (!_active ||
        _disposed ||
        !_fresh ||
        _generation != runtime.datasetGeneration.value ||
        runtime.startup.value is! StartupReady ||
        !repository.ready.value) {
      return const HomeCardLoading();
    }
    final v = _value;
    if (v is HomeCardReady && v.asOf != LocalDate.fromDateTime(repository.clock())) {
      return const HomeCardLoading();
    }
    return v;
  }

  @override
  void addListener(VoidCallback listener) {
    final start = !hasListeners;
    super.addListener(listener);
    if (start) {
      _active = true;
      runtime.startup.addListener(_context);
      runtime.datasetGeneration.addListener(_context);
      repository.ready.addListener(_context);
      repository.state.addListener(_snapshot);
      _context();
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners && _active) _stop();
  }

  void _context() {
    if (!_active || _disposed) return;
    _fresh = false;
    _value = const HomeCardLoading();
    final epoch = ++_epoch;
    notifyListeners();
    if (runtime.startup.value is StartupReady && repository.ready.value) {
      unawaited(_refresh(epoch));
    }
  }

  Future<void> _refresh(int epoch) async {
    await repository.refresh();
    if (!_active || _disposed || epoch != _epoch || runtime.startup.value is! StartupReady || !repository.ready.value) {
      return;
    }
    _fresh = true;
    _generation = runtime.datasetGeneration.value;
    _snapshot();
  }

  void _snapshot() {
    if (!_active || _disposed || !_fresh) return;
    _value = GoalsHomeCard.stateOf(
      repository.state.value,
      LocalDate.fromDateTime(repository.clock()),
      ready: repository.ready.value,
    );
    notifyListeners();
  }

  void _stop() {
    _active = false;
    _fresh = false;
    _epoch++;
    runtime.startup.removeListener(_context);
    runtime.datasetGeneration.removeListener(_context);
    repository.ready.removeListener(_context);
    repository.state.removeListener(_snapshot);
    _value = const HomeCardLoading();
  }

  @override
  void dispose() {
    if (_disposed) return;
    if (_active) _stop();
    _disposed = true;
    _epoch++;
    _fresh = false;
    if (identical(_instances[runtime], this)) _instances[runtime] = null;
    super.dispose();
  }
}
