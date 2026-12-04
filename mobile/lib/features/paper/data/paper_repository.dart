import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/paper/data/paper_module.dart';
import 'package:orbit/features/paper/domain/paper_engine.dart';
import 'package:orbit/features/paper/domain/paper_model.dart';

class PaperState {
  const PaperState({this.loaded = false, this.snapshot, this.error});
  final bool loaded;
  final PaperSnapshot? snapshot;

  /// Set when the practice data cannot be read; screens show it, never an empty list.
  final String? error;
}

sealed class PaperOutcome {
  const PaperOutcome();
}

class PaperSaved extends PaperOutcome {
  const PaperSaved(this.id);

  /// The id of the record the command created or changed.
  final String id;
}

class PaperNotSaved extends PaperOutcome {
  const PaperNotSaved(this.message);
  final String message;
}

/// Practice portfolios (PLAN §5.3, §6.3 item 2). Own rows only: every command runs inside
/// `boundary.mutate` + one `db.transaction`, rechecks the dataset generation the screen read, re-validates
/// the whole table and refuses (nothing saved) when any portfolio would no longer replay.
/// Built from the runtime's database only; it never reads or writes accounts, entries or the bin.
class PaperRepository {
  PaperRepository(this.runtime, {int Function()? clock, String Function()? newId})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
      _newId = newId ?? _randomId {
    state = _Observed(_start, _stop);
    runtime.startup.addListener(_onDataset);
    runtime.datasetGeneration.addListener(_onDataset);
  }

  static final _instances = Expando<PaperRepository>();
  static PaperRepository of(OrbitRuntime runtime) => _instances[runtime] ??= PaperRepository(runtime);

  final OrbitRuntime runtime;
  final int Function() _clock;
  final String Function() _newId;
  late final ValueNotifier<PaperState> state;
  StreamSubscription<void>? _subscription;
  bool _active = false, _disposed = false;
  int _epoch = 0;

  static int _counter = 0;
  static String _randomId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_counter++ % 1296).toRadixString(36).padLeft(2, '0')}';

  /// A fresh id for a form to use as its record key, so saving twice edits instead of duplicating.
  String newId() => _newId();

  void _onDataset() {
    _epoch++;
    state.value = const PaperState();
    if (_active) unawaited(refresh());
  }

  void _start() {
    if (_active || _disposed) return;
    _active = true;
    _subscription = runtime.db
        .tableUpdates(TableUpdateQuery.onAllTables([runtime.db.paperRecords]))
        .listen((_) => unawaited(refresh()), onError: (Object _) => _unavailable());
    unawaited(refresh());
  }

  void _stop() {
    _active = false;
    _epoch++;
    final s = _subscription;
    _subscription = null;
    unawaited(s?.cancel());
  }

  void _unavailable() {
    if (!_disposed && _active) {
      state.value = const PaperState(error: 'Practice portfolios cannot be read. Restore a backup or contact support.');
    }
  }

  Future<void> refresh() async {
    if (_disposed || !_active || runtime.startup.value is! StartupReady) return;
    final epoch = ++_epoch, generation = runtime.datasetGeneration.value;
    try {
      final snapshot = await runtime.boundary.read(() => PaperModule.read(runtime.db));
      if (!_disposed && _active && epoch == _epoch && generation == runtime.datasetGeneration.value) {
        state.value = PaperState(loaded: true, snapshot: snapshot);
      }
    } catch (_) {
      if (epoch == _epoch && generation == runtime.datasetGeneration.value) _unavailable();
    }
  }

  /// Reads the current data for a screen that is not listening.
  Future<PaperSnapshot> load() => runtime.boundary.read(() async {
    _checkReady(runtime.datasetGeneration.value);
    return PaperModule.read(runtime.db);
  });

  void _checkReady(int expectedGeneration) {
    if (_disposed || runtime.startup.value is! StartupReady) {
      throw StateError('Practice portfolios are not ready. Reopen the page to continue.');
    }
    if (expectedGeneration != runtime.datasetGeneration.value) {
      throw StateError('Your data was replaced. Reopen the page to continue.');
    }
  }

  Future<PaperOutcome> _change(
    int generation,
    String id,
    PaperSnapshot Function(PaperSnapshot current) change,
  ) => runtime.boundary.mutate(() async {
    _checkReady(generation); // Recheck after waiting for a restore or another writer.
    return runtime.db.transaction(() async {
      final current = await PaperModule.read(runtime.db);
      final PaperSnapshot next;
      try {
        next = change(current);
      } on PaperReplayRefused catch (e) {
        return PaperNotSaved(e.refusal.message);
      } on PaperCommandRefused catch (e) {
        return PaperNotSaved(e.message);
      }
      await PaperModule.write(runtime.db, next);
      return PaperSaved(id);
    });
  });

  // Portfolios.

  Future<PaperOutcome> createPortfolio({
    required String name,
    required PaperPortfolioKind kind,
    required int startingCashPaise,
    required ExactDecimal defaultMarginPercent,
    required int expectedDatasetGeneration,
  }) {
    final id = _newId();
    return _change(expectedDatasetGeneration, id, (s) {
      final p = PaperPortfolio(
        id: id,
        name: _name(name),
        kind: kind,
        startingCashPaise: _startingCash(startingCashPaise),
        defaultMarginPercent: _margin(defaultMarginPercent),
        createdAt: _clock(),
      );
      return s.change(put: [p]);
    });
  }

  Future<PaperOutcome> renamePortfolio(String id, String name, {required int expectedDatasetGeneration}) =>
      _change(expectedDatasetGeneration, id, (s) => s.change(put: [_portfolio(s, id).copyWith(name: _name(name))]));

  Future<PaperOutcome> setArchived(String id, bool archived, {required int expectedDatasetGeneration}) =>
      _change(expectedDatasetGeneration, id, (s) => s.change(put: [_portfolio(s, id).copyWith(archived: archived)]));

  /// "Start over": archives [id] (keeping its history) and opens a new empty portfolio with the same name,
  /// kind and margin, and [startingCashPaise] (the old starting cash when null). Nothing is deleted.
  Future<PaperOutcome> resetPortfolio(String id, {int? startingCashPaise, required int expectedDatasetGeneration}) {
    final newId = _newId();
    return _change(expectedDatasetGeneration, newId, (s) {
      final old = _portfolio(s, id);
      if (old.archived) throw const PaperCommandRefused('This practice portfolio is archived');
      final fresh = PaperPortfolio(
        id: newId,
        name: old.name,
        kind: old.kind,
        startingCashPaise: _startingCash(startingCashPaise ?? old.startingCashPaise),
        defaultMarginPercent: old.defaultMarginPercent,
        createdAt: _clock(),
      );
      return s.change(put: [old.copyWith(archived: true), fresh]);
    });
  }

  // Orders, cash, prices, journal.

  /// Places (or, with an existing id, replaces) an order. Refused with the engine's message when the
  /// portfolio would no longer replay, for example not enough virtual cash or margin.
  Future<PaperOutcome> saveOrder(PaperOrderRecord order, {required int expectedDatasetGeneration}) =>
      _change(expectedDatasetGeneration, order.id, (s) {
        _open(s, order.portfolioId);
        final old = s.orders[order.id];
        if (old != null && old.portfolioId != order.portfolioId) {
          throw const PaperCommandRefused('This order belongs to another practice portfolio');
        }
        if (s.cash.containsKey(order.id)) throw const PaperCommandRefused('This id is already used');
        return s.change(put: [order]);
      });

  Future<PaperOutcome> deleteOrder(String orderId, {required int expectedDatasetGeneration}) =>
      _change(expectedDatasetGeneration, orderId, (s) {
        final o = s.orders[orderId];
        if (o == null) throw const PaperCommandRefused('This order was already deleted');
        _open(s, o.portfolioId);
        return s.change(remove: [o.key]);
      });

  Future<PaperOutcome> saveCash(PaperCash cash, {required int expectedDatasetGeneration}) =>
      _change(expectedDatasetGeneration, cash.id, (s) {
        _open(s, cash.portfolioId);
        if (cash.amountPaise == 0) throw const PaperCommandRefused('Enter an amount');
        if (s.orders.containsKey(cash.id)) throw const PaperCommandRefused('This id is already used');
        return s.change(put: [cash]);
      });

  Future<PaperOutcome> deleteCash(String id, {required int expectedDatasetGeneration}) =>
      _change(expectedDatasetGeneration, id, (s) {
        final c = s.cash[id];
        if (c == null) throw const PaperCommandRefused('This cash change was already deleted');
        _open(s, c.portfolioId);
        return s.change(remove: [c.key]);
      });

  /// Records the price the user typed for [contractKey] (D2: prices are manual).
  Future<PaperOutcome> setMark(
    String portfolioId,
    String contractKey,
    ExactDecimal price, {
    required int expectedDatasetGeneration,
  }) => _change(expectedDatasetGeneration, portfolioId, (s) {
    _open(s, portfolioId);
    if (price.signum < 0) throw const PaperCommandRefused('A price cannot be negative');
    return s.change(
      put: [PaperMark(portfolioId: portfolioId, contractKey: contractKey, price: price, at: _clock())],
    );
  });

  /// Saves the journal of a practice position; an empty journal is removed.
  Future<PaperOutcome> saveJournal(
    String portfolioId,
    String positionId, {
    required String plan,
    required Set<String> tags,
    required String review,
    required int expectedDatasetGeneration,
  }) => _change(expectedDatasetGeneration, positionId, (s) {
    _portfolio(s, portfolioId);
    final j = PaperJournal(
      positionId: positionId,
      portfolioId: portfolioId,
      plan: _text(plan),
      tags: _tags(tags),
      review: _text(review),
      updatedAt: _clock(),
    );
    return j.isEmpty ? s.change(remove: [j.key]) : s.change(put: [j]);
  });

  // Checks.

  static PaperPortfolio _portfolio(PaperSnapshot s, String id) =>
      s.portfolios[id] ?? (throw const PaperCommandRefused('Practice portfolio not found'));

  static PaperPortfolio _open(PaperSnapshot s, String id) {
    final p = _portfolio(s, id);
    if (p.archived) throw const PaperCommandRefused('This practice portfolio is archived');
    return p;
  }

  static String _name(String name) {
    final t = name.trim();
    if (t.isEmpty) throw const PaperCommandRefused('Enter a name');
    if (t.length > PaperPortfolio.maxName) throw const PaperCommandRefused('Use a shorter name');
    return t;
  }

  static int _startingCash(int paise) {
    if (paise < 0) throw const PaperCommandRefused('Starting virtual cash cannot be negative');
    return paise;
  }

  static ExactDecimal _margin(ExactDecimal pct) {
    if (pct.signum <= 0 || pct > ExactDecimal.fromInt(100)) {
      throw const PaperCommandRefused('Default margin must be more than 0% and at most 100%');
    }
    return pct.stripTrailingZeros().scale < 0 ? pct.stripTrailingZeros().setScale(0) : pct.stripTrailingZeros();
  }

  static String _text(String t) {
    if (t.length > PaperJournal.maxText) throw const PaperCommandRefused('The note is too long');
    return t;
  }

  static Set<String> _tags(Set<String> tags) {
    final clean = {for (final t in tags) t.trim()}..remove('');
    if (clean.length > PaperJournal.maxTags) throw const PaperCommandRefused('Use at most 10 tags');
    if (clean.any((t) => t.length > PaperJournal.maxTag)) throw const PaperCommandRefused('Use shorter tags');
    return clean;
  }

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

/// A command the repository refuses before replaying (message for the form).
class PaperCommandRefused implements Exception {
  const PaperCommandRefused(this.message);
  final String message;
  @override
  String toString() => message;
}

class _Observed extends ValueNotifier<PaperState> {
  _Observed(this.firstListener, this.lastListener) : super(const PaperState());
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
