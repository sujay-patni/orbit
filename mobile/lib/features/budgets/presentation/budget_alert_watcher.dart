import 'package:flutter/widgets.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_alerts.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/presentation/budget_data.dart';
import 'package:orbit/features/investments/investments.dart' show InvestmentLegsState, InvestmentRepository;
import 'package:orbit/features/shared_money/shared_money.dart' show PersonalReportState;
import 'package:orbit/shared/ledger/data/ledger_store.dart';

/// Checks budget alerts while Orbit is open (PLAN C1): once when the ledger is ready and after every
/// committed change (settings are re-read each time, so turning alerts on applies from the next change). Spending is read only while some budget has alerts on, so nothing extra runs for
/// people who never switch alerts on. Renders [child] unchanged.
class BudgetAlertWatcher extends StatefulWidget {
  const BudgetAlertWatcher({super.key, required this.store, required this.child});
  final LedgerStore store;
  final Widget child;
  @override
  State<BudgetAlertWatcher> createState() => _BudgetAlertWatcherState();
}

class _BudgetAlertWatcherState extends State<BudgetAlertWatcher> {
  PersonalReportState? _personal;
  InvestmentRepository? _investments;
  Listenable? _sources;
  bool _running = false, _again = false, _disposed = false;

  // A one-shot read per check, not a drift stream: a stream query keeps a timer alive past dispose.
  @override
  void initState() {
    super.initState();
    widget.store.addListener(_check);
    _check();
  }

  /// Spending is observed only while some budget has alerts on.
  void _follow(bool want) {
    if (want && _sources == null) {
      final runtime = widget.store.runtime;
      _personal = PersonalReportState.of(runtime);
      _investments = InvestmentRepository.of(runtime);
      _sources = Listenable.merge([_personal!.state, _investments!.view])..addListener(_check);
    } else if (!want && _sources != null) {
      _sources!.removeListener(_check);
      _sources = null;
    }
  }

  Future<void> _check() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        final ledger = widget.store.state;
        if (_disposed || !ledger.loaded) break;
        final runtime = widget.store.runtime;
        final records = await BudgetStore.load(runtime.db);
        if (_disposed) break;
        _follow(records.plans.values.any((p) => p.alertsOn));
        if (_sources == null) break;
        final data = budgetDataFrom(
          ledger: ledger,
          personal: _personal!.forLedger(ledger),
          legs: InvestmentLegsState.of(_investments!.view.value),
          records: records,
        );
        if (data is! BudgetDataReady) break;
        await checkBudgetAlerts(runtime, data.engine, LocalDate.today(), generation: runtime.datasetGeneration.value);
      } while (_again);
    } catch (_) {
      // Not ready, data replaced or a write refused: the next change checks again.
    } finally {
      _running = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    widget.store.removeListener(_check);
    _sources?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
