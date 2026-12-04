import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/investments.dart' show InvestmentPnl, InvestmentSnapshot, InvestmentStore;
import 'package:orbit/shared/ledger/domain/models.dart';

/// The investment records and the ledger, read together, for F8's period summary (PLAN section 3,
/// Investments row). F4 adds no profit/loss or charge arithmetic: [summaryFor] is F8's
/// `InvestmentPnl.summary` and nothing else.
sealed class ReviewInvestmentSource {
  const ReviewInvestmentSource();
}

class ReviewInvestmentLoading extends ReviewInvestmentSource {
  const ReviewInvestmentLoading();
}

class ReviewInvestmentUnreadable extends ReviewInvestmentSource {
  const ReviewInvestmentUnreadable(this.reason);
  final String reason;
}

class ReviewInvestmentReady extends ReviewInvestmentSource {
  ReviewInvestmentReady(this.snapshot, this.ledger, this.generation);
  final InvestmentSnapshot snapshot;
  final OrbitData ledger;
  final int generation;
  final _byPeriod = <(LocalDate, LocalDate), InvestmentPnl>{};

  /// F8's summary for the days [from]..[toInclusive]; kept per period because F8 re-validates every record.
  InvestmentPnl summaryFor(LocalDate from, LocalDate toInclusive) =>
      _byPeriod.putIfAbsent((from, toInclusive), () => InvestmentPnl.summary(snapshot, ledger, from, toInclusive));
}

/// Screen-lifetime observer. Not month-keyed: the period is applied by the engine through [summaryFor].
class ReviewInvestmentModel {
  ReviewInvestmentModel(this.runtime, {Future<(InvestmentSnapshot, OrbitData)> Function()? read})
    : _read =
          read ?? (() async => (await InvestmentStore(runtime.db).snapshot(), await OrbitDao(runtime.db).snapshot())) {
    runtime.datasetGeneration.addListener(_changed);
    runtime.startup.addListener(_changed);
    _subscription = runtime.db
        .tableUpdates(TableUpdateQuery.onAllTables([runtime.db.investmentRecords, runtime.db.txs, runtime.db.accounts]))
        .listen((_) => _changed(), onError: (Object _) => _unreadable());
    _changed();
  }

  static const loading = 'Loading investments…';
  static const unreadable = 'Investment records could not be read. Try again.';
  final OrbitRuntime runtime;
  final Future<(InvestmentSnapshot, OrbitData)> Function() _read;
  final state = ValueNotifier<ReviewInvestmentSource>(const ReviewInvestmentLoading());
  late final StreamSubscription<void> _subscription;
  int _epoch = 0;
  bool _disposed = false;

  /// Never a result from a previous restored dataset, even for one frame.
  ReviewInvestmentSource get current => switch (state.value) {
    ReviewInvestmentReady(:final generation) when generation != runtime.datasetGeneration.value =>
      const ReviewInvestmentLoading(),
    final value => value,
  };

  void _changed() => unawaited(refresh());

  void _unreadable() {
    if (!_disposed) {
      _epoch++;
      state.value = const ReviewInvestmentUnreadable(unreadable);
    }
  }

  bool _stale(int epoch, int generation) =>
      _disposed ||
      epoch != _epoch ||
      generation != runtime.datasetGeneration.value ||
      runtime.startup.value is! StartupReady;

  Future<void> refresh() async {
    if (_disposed) return;
    final epoch = ++_epoch, generation = runtime.datasetGeneration.value;
    if (state.value is! ReviewInvestmentReady) state.value = const ReviewInvestmentLoading();
    if (runtime.startup.value is! StartupReady) return;
    try {
      final pair = await runtime.boundary.read(() async {
        if (_stale(epoch, generation)) return null;
        return runtime.db.transaction(_read);
      });
      if (pair != null && !_stale(epoch, generation)) {
        state.value = ReviewInvestmentReady(pair.$1, pair.$2, generation);
      }
    } catch (_) {
      if (!_disposed && epoch == _epoch && generation == runtime.datasetGeneration.value) _unreadable();
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _epoch++;
    runtime.datasetGeneration.removeListener(_changed);
    runtime.startup.removeListener(_changed);
    await _subscription.cancel();
    state.dispose();
  }
}
