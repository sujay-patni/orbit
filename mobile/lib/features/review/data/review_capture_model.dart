import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/capture/capture.dart' show CapturePeriodSummary, CaptureReads;
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

/// Screen-lifetime count observer. F1 owns the period/count definition; no message data is exposed.
class ReviewCaptureModel {
  ReviewCaptureModel(
    this.runtime,
    YearMonth month, {
    Future<CapturePeriodSummary> Function(int from, int toInclusive)? readPeriod,
  }) : _month = month,
       _readPeriod = readPeriod ?? CaptureReads(runtime.db).periodSummary {
    runtime.datasetGeneration.addListener(_changed);
    runtime.startup.addListener(_changed);
    runtime.settings.addListener(_changed);
    _subscription = runtime.db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            runtime.db.captureItems,
            runtime.db.captureEvents,
          ]),
        )
        .listen((_) => _changed(), onError: (Object _) => _unavailable());
    _changed();
  }

  static const loading = 'Loading captured payments…';
  static const unavailable = 'Captured payments could not be read. Try again.';
  final OrbitRuntime runtime;
  final Future<CapturePeriodSummary> Function(int, int) _readPeriod;
  final state = ValueNotifier<ReviewSection<int>>(
    const SectionUnavailable(loading),
  );
  late final StreamSubscription<void> _subscription;
  YearMonth _month;
  Period? _period;
  int _epoch = 0, _generation = -1;
  bool _disposed = false;

  /// Do not show a result for a different period or a previous restored dataset, even for one frame.
  ReviewSection<int> forPeriod(Period period) => _period == period && _generation == runtime.datasetGeneration.value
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

  Future<void> refresh() async {
    if (_disposed) return;
    final epoch = ++_epoch, generation = runtime.datasetGeneration.value;
    final period = monthPeriod(_month, runtime.settings.value);
    _period = period;
    _generation = generation;
    state.value = const SectionUnavailable(loading);
    if (runtime.startup.value is! StartupReady) return;
    try {
      final summary = await runtime.boundary.read(() async {
        if (_disposed ||
            epoch != _epoch ||
            generation != runtime.datasetGeneration.value ||
            runtime.startup.value is! StartupReady) {
          return null;
        }
        return runtime.db.transaction(
          () => _readPeriod(period.startEpoch, period.endEpoch - 1),
        );
      });
      if (summary != null &&
          !_disposed &&
          epoch == _epoch &&
          generation == runtime.datasetGeneration.value &&
          runtime.startup.value is StartupReady) {
        state.value = SectionReady(summary.toReview);
      }
    } catch (_) {
      if (!_disposed && epoch == _epoch && generation == runtime.datasetGeneration.value) {
        _unavailable();
      }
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
