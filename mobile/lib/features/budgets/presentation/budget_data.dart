import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/investments/investments.dart'
    show
        InvestmentLegsLoading,
        InvestmentLegsReady,
        InvestmentLegsState,
        InvestmentLegsUnavailable,
        InvestmentRepository;
import 'package:orbit/features/shared_money/shared_money.dart'
    show PersonalLoading, PersonalReady, PersonalReport, PersonalReportState, PersonalUnavailable;
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// What the budget screens can show right now.
sealed class BudgetData {
  const BudgetData({this.records});

  /// The settings and marks once read, even when spending is not (the editor's settings need only these).
  final BudgetRecords? records;
}

/// Settings or F8's investment legs are still loading.
class BudgetDataLoading extends BudgetData {
  const BudgetDataLoading({super.records});
}

/// The numbers cannot be trusted (damaged settings or investment records); never shown as zero.
class BudgetDataUnavailable extends BudgetData {
  const BudgetDataUnavailable(this.reason, {super.records});
  final String reason;
}

class BudgetDataReady extends BudgetData {
  const BudgetDataReady(this.engine, {super.records});
  final BudgetEngine engine;
}

/// Pure assembly of the engine's inputs (PLAN 5.4): spending only from F5's personal report and F8's
/// `InvestmentLegs.outOfIncomeAndSpending`; F3 keeps no formula or list of its own.
BudgetData budgetDataFrom({
  required LedgerView ledger,
  required PersonalReport personal,
  required InvestmentLegsState legs,
  required BudgetRecords? records,
  Object? recordsError,
}) {
  if (recordsError != null) return const BudgetDataUnavailable('Budget settings could not be read.');
  if (records == null) return const BudgetDataLoading();
  if (legs is InvestmentLegsUnavailable) return BudgetDataUnavailable(legs.reason, records: records);
  if (personal is PersonalLoading) return BudgetDataLoading(records: records);
  if (personal is PersonalUnavailable) return BudgetDataUnavailable(personal.message, records: records);
  return switch (legs) {
    InvestmentLegsLoading() => BudgetDataLoading(records: records),
    InvestmentLegsUnavailable(:final reason) => BudgetDataUnavailable(reason, records: records),
    InvestmentLegsReady() => BudgetDataReady(
      BudgetEngine(
        BudgetInputs(
          view: ledger,
          personal: personal,
          plans: records.plans,
          marks: records.marks,
          excludedTxIds: (personal as PersonalReady).excludedTxIds,
        ),
      ),
      records: records,
    ),
  };
}

/// Rebuilds [builder] whenever the ledger, shared data, investments or `budget_records` change.
class BudgetDataBuilder extends StatefulWidget {
  const BudgetDataBuilder({super.key, required this.builder});
  final Widget Function(BuildContext context, LedgerView ledger, BudgetData data) builder;
  @override
  State<BudgetDataBuilder> createState() => _BudgetDataBuilderState();
}

class _BudgetDataBuilderState extends State<BudgetDataBuilder> {
  PersonalReportState? _personal;
  InvestmentRepository? _investments;
  Listenable? _sources;
  StreamSubscription<BudgetRecords>? _sub;
  BudgetRecords? _records;
  Object? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sources != null) return;
    final runtime = LedgerScope.read(context).runtime;
    _personal = PersonalReportState.of(runtime);
    _investments = InvestmentRepository.of(runtime);
    _sources = Listenable.merge([_personal!.state, _investments!.view]);
    _sub = BudgetStore.observe(runtime.db).listen(
      (r) => setState(() {
        _records = r;
        _error = null;
      }),
      onError: (Object e) => setState(() => _error = e),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ledger = LedgerScope.of(context).state;
    return ListenableBuilder(
      listenable: _sources!,
      builder: (context, _) => widget.builder(
        context,
        ledger,
        budgetDataFrom(
          ledger: ledger,
          personal: _personal!.forLedger(ledger),
          legs: InvestmentLegsState.of(_investments!.view.value),
          records: _records,
          recordsError: _error,
        ),
      ),
    );
  }
}
