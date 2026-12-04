import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/budgets.dart' show BudgetRecords, BudgetStore;
import 'package:orbit/features/goals/goals.dart' show GoalsRepository;
import 'package:orbit/features/home/home.dart'
    show
        HomeAmount,
        HomeCardLoading,
        HomeCardReady,
        HomeCardSource,
        HomeCardState,
        HomeCardUnavailable,
        HomeLine,
        HomeTone,
        PushRoute;
import 'package:orbit/features/review/data/monthly_review_engine.dart';
import 'package:orbit/features/review/data/review_sources.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/shared_money/shared_money.dart'
    show PersonalReady, PersonalReportState, PersonalUnavailable;

/// F4's Home card (PLAN.md 5.5, home-cards.md): slot 70, id `monthly-review`. Plain data only; Home formats
/// and masks every amount. Never NotSetUp; no attention items (the screen's "Needs attention" stays there).
abstract final class ReviewHomeCard {
  static const id = 'monthly-review';

  static final source = HomeCardSource(
    id: id,
    title: 'Monthly review',
    // The screen opens on the same month the card shows (D8), so no month in the route.
    open: const PushRoute('monthly-review'),
    watch: (runtime) => ReviewCardModel.of(runtime).state,
  );

  /// The card for [month]'s built review. Pure: the same input gives the same card.
  static HomeCardState stateOf(ReviewResult result, LocalDate asOf) {
    if (result is ReviewLoading) return const HomeCardLoading();
    final review = (result as ReviewBuilt).review;
    final summary = review.summary;
    switch (summary) {
      case SectionHidden():
        return const HomeCardLoading();
      case SectionUnavailable(:final reason):
        return HomeCardUnavailable(reason);
      case SectionReady(:final value):
        HomeAmount amount(int minor) => HomeAmount(minor: minor, currency: review.currency);
        final changes = review.changes;
        final top = changes is SectionReady<List<ChangeLine>> && changes.value.isNotEmpty ? changes.value.first : null;
        return HomeCardReady(
          asOf: asOf,
          lines: [
            HomeLine(label: 'Your spending', value: amount(value.spending.minor), note: monthName(review.month)),
            HomeLine(
              label: 'Left over',
              value: amount(value.leftOver),
              tone: value.leftOver < 0 ? HomeTone.bad : HomeTone.normal,
            ),
            if (top != null) _changeLine(top, amount),
          ],
        );
    }
  }

  static HomeLine _changeLine(ChangeLine c, HomeAmount Function(int) amount) => switch (c.kind) {
    ChangeKind.up => HomeLine(label: '${c.label} up', value: amount(c.change), tone: HomeTone.bad),
    ChangeKind.down => HomeLine(label: '${c.label} down', value: amount(-c.change), tone: HomeTone.good),
    ChangeKind.added => HomeLine(label: '${c.label}, new', value: amount(c.current)),
    ChangeKind.gone => HomeLine(label: '${c.label}, none this month', value: amount(c.previous), tone: HomeTone.good),
  };
}

/// One observed card state per runtime. Like `GoalsRepository.state`: no reads and no subscriptions until Home
/// listens, all of them stopped when Home stops; rebuilds on report (ledger, settings, restore, investments, shared), goals and
/// budget-record changes, and when the local day rolls over (home-cards.md section 4: the card's month and
/// `asOf` follow today). Spending and its coherent ledger come from F5's one canonical report.
class ReviewCardModel {
  ReviewCardModel(this.runtime, {DateTime Function()? now, Timer Function(Duration, void Function())? schedule})
    : _now = now ?? DateTime.now,
      _schedule = schedule ?? Timer.new {
    state = _Observed(_start, _stop);
  }
  static final _instances = Expando<ReviewCardModel>();
  static ReviewCardModel of(OrbitRuntime runtime) => _instances[runtime] ??= ReviewCardModel(runtime);

  final OrbitRuntime runtime;
  final DateTime Function() _now;
  final Timer Function(Duration, void Function()) _schedule;
  late final ValueNotifier<HomeCardState> state;

  Timer? _dayTimer;
  Listenable? _inputSources;
  StreamSubscription<void>? _budgetSub;
  int _budgetEpoch = 0;
  BudgetRecords? _budgetRecords;
  Object? _budgetError;
  bool _active = false;

  PersonalReportState get _personal => PersonalReportState.of(runtime);
  GoalsRepository get _goals => GoalsRepository.of(runtime);

  void _start() {
    _active = true;
    _inputSources = Listenable.merge([_personal.state, _goals.state])..addListener(_rebuild);
    // Table-update signal + one read, not a drift query stream: cancelling a query stream makes drift schedule a
    // close timer, which outlives a widget tree torn down in a test (and is not needed for a single small read).
    _budgetSub = runtime.db
        .tableUpdates(TableUpdateQuery.onAllTables([runtime.db.budgetRecords]))
        .listen((_) => unawaited(_loadBudgets()), onError: _budgetFailed);
    unawaited(_loadBudgets());
    _rebuild();
  }

  Future<void> _loadBudgets() async {
    final epoch = ++_budgetEpoch;
    try {
      final records = await runtime.boundary.read(() => BudgetStore.load(runtime.db));
      if (!_active || epoch != _budgetEpoch) return;
      _budgetRecords = records;
      _budgetError = null;
      _rebuild();
    } catch (e) {
      if (_active && epoch == _budgetEpoch) _budgetFailed(e);
    }
  }

  void _budgetFailed(Object e) {
    if (!_active) return;
    _budgetError = e;
    _rebuild();
  }

  void _stop() {
    _active = false;
    _budgetEpoch++;
    _dayTimer?.cancel();
    _dayTimer = null;
    _inputSources?.removeListener(_rebuild);
    _inputSources = null;
    unawaited(_budgetSub?.cancel());
    _budgetSub = null;
    _budgetRecords = _budgetError = null;
  }

  /// For tests and runtime teardown; Home normally just stops listening.
  void dispose() {
    if (_active) _stop();
    state.dispose();
  }

  void _rebuild() {
    if (!_active) return;
    final personal = _personal.state.value;
    if (personal is! PersonalReady || personal.ledger == null) {
      state.value = personal is PersonalUnavailable
          ? HomeCardUnavailable(personal.message, retryable: false)
          : const HomeCardLoading();
      return;
    }
    final ledger = personal.ledger!;
    final now = _now();
    final today = LocalDate.fromDateTime(now);
    _dayTimer?.cancel();
    _dayTimer = _schedule(untilNextDay(now), _rebuild);
    final month = MonthlyReviewEngine.defaultMonth(today, ledger);
    final input = ReviewInputs(
      ledger: ledger,
      personal: personal,
      legs: ReviewSources.legsFromPersonal(personal, ledger: ledger),
      goals: _goals.state.value,
      asOf: today,
      budgets: ReviewSources.budgetsFrom(
        ledger: ledger,
        personal: personal,
        records: _budgetRecords,
        recordsError: _budgetError,
      ),
    );
    state.value = ReviewHomeCard.stateOf(MonthlyReviewEngine.build(month, input), today);
  }
}

/// Time from [now] to one second after the next local midnight (the second absorbs timer jitter; a late
/// timer is harmless because every rebuild reads the clock again).
@visibleForTesting
Duration untilNextDay(DateTime now) {
  final next = LocalDate.fromDateTime(now).plusDays(1).toDateTime();
  return next.difference(now) + const Duration(seconds: 1);
}

class _Observed extends ValueNotifier<HomeCardState> {
  _Observed(this.firstListener, this.lastListener) : super(const HomeCardLoading());
  final VoidCallback firstListener, lastListener;
  @override
  void addListener(VoidCallback listener) {
    final wasObserved = hasListeners;
    super.addListener(listener);
    if (!wasObserved) firstListener();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) lastListener();
  }
}
