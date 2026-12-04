import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/features/investments/investments.dart' show InvestmentStore;
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/personal_report_inputs.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/trading/trading.dart' show TradingModule;
import 'package:orbit/shared/ledger/data/ledger_store.dart' show reservedSystemTagIds;
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

/// One lazy canonical report per runtime. All owner snapshots and ledger are read in the SAME boundary
/// and transaction. Invalidations hide the previous result immediately; epochs discard in-flight reads
/// after replacement, stop or disposal. No network, writes or independent spending formula.
class PersonalReportState {
  PersonalReportState(this.runtime) {
    state = _Observed(_start, _stop);
  }
  static final _instances = Expando<PersonalReportState>();
  static PersonalReportState of(OrbitRuntime runtime) => _instances[runtime] ??= PersonalReportState(runtime);
  static Future<void> disposeFor(OrbitRuntime runtime) async {
    await _instances[runtime]?.dispose();
  }

  final OrbitRuntime runtime;
  late final ValueNotifier<PersonalReport> state;
  StreamSubscription<void>? _subscription;
  Future<void>? _pending;
  bool _active = false, _disposed = false, _again = false;
  int _epoch = 0;

  @visibleForTesting
  bool get active => _active;
  @visibleForTesting
  int reads = 0;

  /// Screens may still be rendering a previous LedgerStore frame. Never mix that frame with this report.
  PersonalReport forLedger(LedgerView ledger) {
    final current = state.value;
    if (!ledger.loaded) return const PersonalLoading();
    if (current is PersonalReady && current.ledger != null) {
      final snapshot = current.ledger!;
      OrbitData data(LedgerView s) => OrbitData(
        groups: s.groups,
        accounts: s.accounts,
        categories: s.categories,
        txs: s.txs,
        recurring: s.recurring,
        currencies: s.currencies,
        budgets: s.budgets,
        bookmarks: s.bookmarks,
        memos: s.memos,
        tags: s.tags.where((t) => !reservedSystemTagIds.contains(t.id)).toList(),
      );
      if (current.generation != runtime.datasetGeneration.value ||
          !sameReportLedger(data(ledger), data(snapshot)) ||
          ledger.settings != snapshot.settings) {
        return const PersonalLoading();
      }
    }
    return current;
  }

  void _start() {
    if (_disposed || _active) return;
    _active = true;
    runtime.startup.addListener(_invalidate);
    runtime.datasetGeneration.addListener(_invalidate);
    runtime.settings.addListener(_invalidate);
    final db = runtime.db;
    _subscription = db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            db.txs,
            db.accounts,
            db.groups,
            db.categories,
            db.currencies,
            db.tags,
            db.recurring,
            db.sharedRecords,
            db.sharedSourceRecords,
            db.investmentRecords,
            db.tradingRecords,
            db.entrySources,
            db.budgets,
            db.bookmarks,
            db.memos,
          ]),
        )
        .listen((_) => _invalidate(), onError: (Object _) => _unavailable());
    _invalidate();
  }

  void _stop() {
    if (!_active) return;
    _active = false;
    _epoch++;
    runtime.startup.removeListener(_invalidate);
    runtime.datasetGeneration.removeListener(_invalidate);
    runtime.settings.removeListener(_invalidate);
    unawaited(_subscription?.cancel());
    _subscription = null;
    state.value = const PersonalLoading();
  }

  void _invalidate() {
    if (!_active || _disposed) return;
    _epoch++;
    state.value = runtime.startup.value is StartupRecoveryFailed
        ? const PersonalUnavailable('Personal spending is unavailable until recovery finishes.')
        : const PersonalLoading();
    unawaited(refresh());
  }

  Future<void> refresh() {
    if (!_active || _disposed) return Future.value();
    if (_pending != null) {
      _again = true;
      return _pending!;
    }
    _pending = _read().whenComplete(() => _pending = null);
    return _pending!;
  }

  Future<void> _read() async {
    do {
      _again = false;
      if (!_active || _disposed || runtime.startup.value is! StartupReady) return;
      final epoch = _epoch, generation = runtime.datasetGeneration.value;
      try {
        final report = await runtime.boundary.read(
          () => runtime.db.transaction(() async {
            reads++;
            final ledger = await OrbitDao(runtime.db).snapshot();
            final SharedSnapshot shared;
            try {
              shared = await SharedStore(runtime.db).snapshot();
            } catch (_) {
              return const PersonalUnavailable('Personal spending is unavailable until shared records are reviewed.');
            }
            final sources = await SourcesStore(runtime.db).snapshot();
            final investments = await InvestmentStore(runtime.db).snapshot();
            final trading = await TradingModule.read(runtime.db);
            final view = LedgerView(
              groups: ledger.groups,
              accounts: ledger.accounts,
              categories: ledger.categories,
              txs: ledger.txs,
              recurring: ledger.recurring,
              currencies: ledger.currencies,
              tags: ledger.tags,
              budgets: ledger.budgets,
              bookmarks: ledger.bookmarks,
              memos: ledger.memos,
              balances: balances(ledger.txs),
              settings: runtime.settings.value,
              loaded: true,
            );
            return SharedReports.personal(
              view,
              SharedReady(shared, generation, const {}, ledger),
              sources: SourcesReady(sources, ledger, generation),
              legs: PersonalInvestmentsReady(investments, ledger, generation),
              trading: TradingOwnedReady(trading, ledger, generation),
              generation: generation,
            );
          }),
        );
        if (_active &&
            !_disposed &&
            epoch == _epoch &&
            generation == runtime.datasetGeneration.value &&
            runtime.startup.value is StartupReady) {
          state.value = report;
        }
      } catch (_) {
        if (_active && !_disposed && epoch == _epoch && generation == runtime.datasetGeneration.value) _unavailable();
      }
    } while (_again && _active && !_disposed);
  }

  void _unavailable() {
    if (!_active || _disposed) return;
    _epoch++; // An observation failure also invalidates any in-flight read.
    state.value = const PersonalUnavailable(
      'Personal spending could not be read safely. Review shared, investment and trading records.',
    );
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _stop();
    _disposed = true;
    await _pending;
    state.dispose();
    if (identical(_instances[runtime], this)) _instances[runtime] = null;
  }
}

class _Observed extends ValueNotifier<PersonalReport> {
  _Observed(this.first, this.last) : super(const PersonalLoading());
  final VoidCallback first, last;
  @override
  void addListener(VoidCallback listener) {
    final observed = hasListeners;
    super.addListener(listener);
    if (!observed) first();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) last();
  }
}
