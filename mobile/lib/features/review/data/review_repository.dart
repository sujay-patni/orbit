import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';

import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/review/data/review_module.dart';
import 'package:orbit/features/review/domain/review_note.dart';

class ReviewNotesState {
  const ReviewNotesState({
    this.loaded = false,
    this.notes = const {},
    this.error,
  });
  final bool loaded;
  final Map<String, ReviewNote> notes;
  final String? error;
}

/// Own-row writes share restore's boundary. Notes and reviewed totals are saved independently so
/// editing a note preserves the marker and marking a month preserves its note.
class ReviewRepository {
  ReviewRepository(this.runtime, {int Function()? clock})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch) {
    state = _ObservedNotes(_start, _stop);
    runtime.startup.addListener(_onDataset);
    runtime.datasetGeneration.addListener(_onDataset);
  }

  static final _instances = Expando<ReviewRepository>();
  static ReviewRepository of(OrbitRuntime runtime) => _instances[runtime] ??= ReviewRepository(runtime);

  final OrbitRuntime runtime;
  final int Function() _clock;
  late final ValueNotifier<ReviewNotesState> state;
  StreamSubscription<void>? _subscription;
  bool _active = false, _disposed = false;
  int _epoch = 0;

  void _onDataset() {
    _epoch++;
    state.value = const ReviewNotesState();
    if (_active) unawaited(refresh());
  }

  void _start() {
    if (_active || _disposed) return;
    _active = true;
    _subscription = runtime.db
        .tableUpdates(TableUpdateQuery.onAllTables([runtime.db.monthlyReview]))
        .listen(
          (_) => unawaited(refresh()),
          onError: (Object _) => _unavailable(),
        );
    unawaited(refresh());
  }

  void _stop() {
    _active = false;
    _epoch++;
    final subscription = _subscription;
    _subscription = null;
    unawaited(subscription?.cancel());
  }

  void _unavailable() {
    if (!_disposed && _active) {
      state.value = const ReviewNotesState(
        error: 'Monthly review notes are unavailable. Try again.',
      );
    }
  }

  Future<void> refresh() async {
    if (_disposed || !_active || runtime.startup.value is! StartupReady) return;
    final epoch = ++_epoch, generation = runtime.datasetGeneration.value;
    try {
      final notes = await runtime.boundary.read(() async {
        final snapshot = await ReviewModule(runtime.db).capture();
        return ReviewModule.decode(snapshot.rows);
      });
      if (!_disposed &&
          _active &&
          epoch == _epoch &&
          generation == runtime.datasetGeneration.value &&
          runtime.startup.value is StartupReady) {
        state.value = ReviewNotesState(
          loaded: true,
          notes: Map.unmodifiable(notes),
        );
      }
    } catch (_) {
      if (epoch == _epoch && generation == runtime.datasetGeneration.value) {
        _unavailable();
      }
    }
  }

  Future<ReviewNote?> load(String month) => runtime.boundary.read(() async {
    _checkReady(runtime.datasetGeneration.value);
    return _load(month);
  });

  Future<ReviewNote?> _load(String month) async {
    // The month is bound by the query builder, never interpolated into SQL.
    final row = await (runtime.db.select(
      runtime.db.monthlyReview,
    )..where((r) => r.month.equals(month))).getSingleOrNull();
    return row == null ? null : ReviewModule.fromJson(row.toJson());
  }

  void _checkReady(int expectedGeneration) {
    if (_disposed || runtime.startup.value is! StartupReady) {
      throw StateError(
        'Monthly review notes are not ready. Reopen the review to continue.',
      );
    }
    if (expectedGeneration != runtime.datasetGeneration.value) {
      throw StateError(
        'Your data was replaced. Reopen the review to continue.',
      );
    }
  }

  Future<ReviewNote> _save(
    String month,
    int generation,
    ReviewNote Function(ReviewNote? old) change,
  ) => runtime.boundary.mutate(() async {
    _checkReady(
      generation,
    ); // Recheck after waiting for a restore or another writer.
    return runtime.db.transaction(() async {
      final saved = change(await _load(month));
      ReviewModule.validate(saved);
      if (saved.isEmpty) {
        await (runtime.db.delete(
          runtime.db.monthlyReview,
        )..where((r) => r.month.equals(month))).go();
      } else {
        await ReviewModule.put(runtime.db, saved);
      }
      return saved;
    });
  });

  Future<ReviewNote> saveNote(
    String month,
    String note, {
    required int expectedDatasetGeneration,
  }) => _save(
    month,
    expectedDatasetGeneration,
    (old) => ReviewNote(
      month: month,
      note: note,
      reviewedAt: old?.reviewedAt,
      fingerprint: old?.fingerprint,
      updatedAt: _clock(),
    ),
  );

  Future<ReviewNote> markReviewed(
    String month,
    ReviewFingerprint fingerprint, {
    required int expectedDatasetGeneration,
  }) => _save(month, expectedDatasetGeneration, (old) {
    final now = _clock();
    return ReviewNote(
      month: month,
      note: old?.note ?? '',
      reviewedAt: now,
      fingerprint: fingerprint,
      updatedAt: now,
    );
  });

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    runtime.startup.removeListener(_onDataset);
    runtime.datasetGeneration.removeListener(_onDataset);
    _active = false;
    _epoch++;
    await _subscription?.cancel();
    state.dispose();
  }
}

class _ObservedNotes extends ValueNotifier<ReviewNotesState> {
  _ObservedNotes(this.firstListener, this.lastListener) : super(const ReviewNotesState());
  final VoidCallback firstListener, lastListener;
  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) firstListener();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) lastListener();
  }
}
