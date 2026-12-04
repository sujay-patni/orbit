import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/shared_money/shared_money.dart'
    show SharedMonthReady, SharedMonthReport, SharedMonthState, SharedMonthUnavailable;
import 'package:orbit/shared/ledger/domain/periods.dart';

/// Screen-lifetime observer of F5's shared-money month report (PLAN 5.7, F5 row). F5 owns every figure: F4 only
/// re-reads `SharedMonthReport.read` for the selected month and drops results for another month or dataset.
class ReviewSharedModel {
  ReviewSharedModel(this.runtime, YearMonth month, {Future<SharedMonthState> Function(Period period)? read})
    : _month = month,
      _read = read ?? ((period) => SharedMonthReport.read(runtime, period)) {
    runtime.datasetGeneration.addListener(_changed);
    runtime.startup.addListener(_changed);
    runtime.settings.addListener(_changed);
    final db = runtime.db;
    _subscription = db
        .tableUpdates(
          TableUpdateQuery.onAllTables([db.sharedSourceRecords, db.sharedRecords, db.txs, db.accounts, db.trash]),
        )
        .listen((_) => _changed(), onError: (Object _) => _unavailable());
    _changed();
  }

  static const loading = 'Loading shared money…';
  static const unavailable = 'Shared money could not be read. Try again.';
  final OrbitRuntime runtime;
  final Future<SharedMonthState> Function(Period) _read;
  final state = ValueNotifier<ReviewSection<SharedMonthReady>>(const SectionUnavailable(loading));
  late final StreamSubscription<void> _subscription;
  YearMonth _month;
  Period? _period;
  int _epoch = 0, _generation = -1;
  bool _disposed = false;

  /// Never a result for a different period or a previous restored dataset, even for one frame.
  ReviewSection<SharedMonthReady> forPeriod(Period period) =>
      _period == period && _generation == runtime.datasetGeneration.value
      ? state.value
      : const SectionUnavailable(loading);

  void selectMonth(YearMonth month) {
    if (_disposed || month == _month) return;
    _month = month;
    _changed();
  }

  void _changed() => unawaited(refresh());

  void _unavailable() {
    if (!_disposed) {
      _epoch++;
      state.value = const SectionUnavailable(unavailable);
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
    final period = monthPeriod(_month, runtime.settings.value);
    _period = period;
    _generation = generation;
    state.value = const SectionUnavailable(loading);
    if (runtime.startup.value is! StartupReady) return;
    try {
      // F5's read takes the boundary itself; it reports its own failures as SharedMonthUnavailable.
      final result = await _read(period);
      if (_stale(epoch, generation)) return;
      state.value = switch (result) {
        SharedMonthReady() => SectionReady(result),
        SharedMonthUnavailable(:final reason) => SectionUnavailable(reason),
      };
    } catch (_) {
      if (!_disposed && epoch == _epoch && generation == runtime.datasetGeneration.value) _unavailable();
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _epoch++;
    runtime.datasetGeneration.removeListener(_changed);
    runtime.startup.removeListener(_changed);
    runtime.settings.removeListener(_changed);
    await _subscription.cancel();
    state.dispose();
  }
}
