import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/home/home.dart'
    show
        HomeAmount,
        HomeAmountRatio,
        HomeAttention,
        HomeCardLoading,
        HomeCardReady,
        HomeCardSource,
        HomeCardState,
        HomeCardUnavailable,
        HomeLine,
        HomeTone,
        PushRoute;
import 'package:orbit/features/shared_money/shared_money.dart'
    show
        PersonalLoading,
        PersonalReady,
        PersonalReport,
        PersonalReportState,
        PersonalUnavailable,
        SharedReports,
        sameReportLedger;
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

abstract final class BudgetsHomeCard {
  static final source = HomeCardSource(
    id: 'budgets',
    title: 'Spending & budgets',
    open: const PushRoute('budgets'),
    watch: (r) => BudgetsCardModel.of(r).state,
  );

  static HomeCardState stateOf(
    PersonalReport report,
    LocalDate today, {
    BudgetRecords? records,
    bool recordsError = false,
  }) {
    if (report is PersonalLoading) return const HomeCardLoading();
    if (report is PersonalUnavailable) {
      return HomeCardUnavailable(report.message, retryable: false);
    }
    final personal = report as PersonalReady;
    final ledger = personal.ledger;
    if (ledger == null) {
      return const HomeCardUnavailable(
        'Spending is unavailable until the ledger is ready.',
      );
    }
    if (records == null && !recordsError) return const HomeCardLoading();
    final period = monthPeriod(
      monthOf(today, ledger.settings),
      ledger.settings,
    );
    final int spending;
    try {
      spending = SharedReports.sums(
        personal.entries.where((e) => period.containsEpoch(e.date)),
      ).expense;
    } catch (_) {
      return const HomeCardUnavailable(
        'Spending could not be calculated safely.',
      );
    }
    HomeAmount amount(int value) => HomeAmount(minor: value, currency: personal.currency);
    final lines = <HomeLine>[
      HomeLine(label: 'My spending this month', value: amount(spending)),
    ];
    if (ledger.budgets.isEmpty) {
      lines.add(const HomeLine(label: 'No budget yet', note: 'Tap to set one'));
      return HomeCardReady(
        asOf: today,
        open: const PushRoute('budgetSetup'),
        lines: List.unmodifiable(lines),
      );
    }
    if (recordsError) {
      lines.add(
        const HomeLine(
          label: 'Budgets unavailable',
          note: 'Budget settings need review',
        ),
      );
      return HomeCardReady(
        asOf: today,
        open: const PushRoute('budgets'),
        lines: List.unmodifiable(lines),
      );
    }
    final engine = BudgetEngine(
      BudgetInputs(
        view: ledger,
        personal: personal,
        plans: records!.plans,
        marks: records.marks,
        excludedTxIds: personal.excludedTxIds,
      ),
    );
    final rows = engine.summaries(today);
    String note(BudgetSummary s) =>
        '${s.kind == BudgetPeriodKind.weekly ? 'Weekly' : 'Monthly'} · '
        '${s.basis == BudgetBasis.personalShare ? 'Your share' : 'Ledger'} · ${s.period.start} – ${s.period.endInclusive} · ${s.daysLeft} days left';
    final overall = rows.where((r) => r.isOverall && r.used != null).firstOrNull;
    final categories = rows.where((r) => !r.isOverall && r.used != null).toList()
      ..sort((a, b) {
        final over = (b.over ?? 0).compareTo(a.over ?? 0);
        return over != 0 ? over : (b.percent ?? -1).compareTo(a.percent ?? -1);
      });
    for (final s in [?overall, if (categories.isNotEmpty) categories.first]) {
      lines.add(
        HomeLine(
          label: s.label,
          value: HomeAmountRatio(
            minor: s.used!,
            ofMinor: s.limit,
            currency: personal.currency,
          ),
          note: note(s),
          tone: s.status == BudgetStatus.over ? HomeTone.bad : HomeTone.normal,
        ),
      );
    }
    final attention = [
      for (final s in rows)
        if (s.alertsOn && s.over != null && s.over! > 0)
          HomeAttention(
            id: 'budgets.over.${s.budgetId}',
            text: '${s.label} budget is over by {amount}',
            amount: amount(s.over!),
            severity: 2,
            target: PushRoute(s.detailRoute),
          ),
    ];
    return HomeCardReady(
      asOf: today,
      open: const PushRoute('budgets'),
      lines: List.unmodifiable(lines),
      attention: List.unmodifiable(attention),
    );
  }
}

/// One lazy read-only model per runtime. Every publication is tied to the canonical F5 frame AND a
/// fresh matching ledger/settings/generation plus budget records read under the replacement boundary.
class BudgetsCardModel {
  BudgetsCardModel(
    this.runtime, {
    DateTime Function()? now,
    Timer Function(Duration, void Function())? schedule,
  }) : _now = now ?? DateTime.now,
       _schedule = schedule ?? Timer.new {
    state = _Observed(_start, _stop);
  }
  static final _instances = Expando<BudgetsCardModel>();
  static BudgetsCardModel of(OrbitRuntime r) => _instances[r] ??= BudgetsCardModel(r);
  static Future<void> disposeFor(OrbitRuntime r) async {
    final model = _instances[r];
    _instances[r] = null;
    await model?.dispose();
  }

  final OrbitRuntime runtime;
  final DateTime Function() _now;
  final Timer Function(Duration, void Function()) _schedule;
  late final ValueNotifier<HomeCardState> state;
  PersonalReportState get _personal => PersonalReportState.of(runtime);
  StreamSubscription<void>? _records;
  Timer? _day;
  bool _active = false, _disposed = false, _again = false;
  int _epoch = 0;
  Future<void>? _pending;
  @visibleForTesting
  bool get active => _active;
  @visibleForTesting
  int reads = 0;

  void _start() {
    if (_disposed || _active) return;
    _active = true;
    _personal.state.addListener(_invalidate);
    runtime.startup.addListener(_invalidate);
    runtime.settings.addListener(_invalidate);
    runtime.datasetGeneration.addListener(_invalidate);
    _records = runtime.db
        .tableUpdates(TableUpdateQuery.onAllTables([runtime.db.budgetRecords]))
        .listen((_) => _invalidate(), onError: (Object _) => _invalidate());
    _invalidate();
  }

  void _stop() {
    if (!_active) return;
    _active = false;
    _epoch++;
    _day?.cancel();
    _day = null;
    _personal.state.removeListener(_invalidate);
    runtime.startup.removeListener(_invalidate);
    runtime.settings.removeListener(_invalidate);
    runtime.datasetGeneration.removeListener(_invalidate);
    unawaited(_records?.cancel());
    _records = null;
    state.value = const HomeCardLoading();
  }

  void _invalidate() {
    if (!_active || _disposed) return;
    _epoch++;
    state.value = const HomeCardLoading();
    _day?.cancel();
    final now = _now();
    _day = _schedule(
      LocalDate.fromDateTime(now).plusDays(1).toDateTime().difference(now) + const Duration(seconds: 1),
      _invalidate,
    );
    unawaited(refresh());
  }

  Future<void> refresh() {
    if (!_active || _disposed) return Future.value();
    if (_pending != null) {
      _again = true;
      return _pending!;
    }
    return _pending = _read().whenComplete(() {
      _pending = null;
      if (_again && _active && !_disposed) unawaited(refresh());
    });
  }

  Future<void> _read() async {
    do {
      _again = false;
      if (!_active || _disposed) return;
      final epoch = _epoch, generation = runtime.datasetGeneration.value;
      final report = _personal.state.value;
      if (runtime.startup.value is! StartupReady) {
        state.value = runtime.startup.value is StartupRecoveryFailed
            ? const HomeCardUnavailable(
                'Spending is unavailable until recovery finishes.',
              )
            : const HomeCardLoading();
        continue;
      }
      if (report is! PersonalReady || report.ledger == null) {
        state.value = report is PersonalUnavailable
            ? HomeCardUnavailable(report.message, retryable: false)
            : const HomeCardLoading();
        continue;
      }
      final ledger = report.ledger!;
      try {
        final result = await runtime.boundary.read(
          () => runtime.db.transaction(() async {
            reads++;
            final current = await OrbitDao(runtime.db).snapshot();
            final expected = OrbitData(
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
            );
            if (report.generation != generation ||
                ledger.settings != runtime.settings.value ||
                !sameReportLedger(current, expected)) {
              return const HomeCardLoading();
            }
            BudgetRecords? records;
            var error = false;
            try {
              records = await BudgetStore.load(runtime.db);
            } catch (_) {
              error = true;
            }
            return BudgetsHomeCard.stateOf(
              report,
              LocalDate.fromDateTime(_now()),
              records: records,
              recordsError: error,
            );
          }),
        );
        if (_active &&
            !_disposed &&
            epoch == _epoch &&
            generation == runtime.datasetGeneration.value &&
            runtime.startup.value is StartupReady &&
            ledger.settings == runtime.settings.value &&
            identical(report, _personal.state.value)) {
          state.value = result;
        }
      } catch (_) {
        if (_active && !_disposed && epoch == _epoch) {
          state.value = const HomeCardUnavailable(
            'Budget figures could not be read safely.',
          );
        }
      }
    } while (_again && _active && !_disposed);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _stop();
    _disposed = true;
    await _pending;
    state.dispose();
  }
}

class _Observed extends ValueNotifier<HomeCardState> {
  _Observed(this.start, this.stop) : super(const HomeCardLoading());
  final VoidCallback start, stop;
  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) start();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) stop();
  }
}
