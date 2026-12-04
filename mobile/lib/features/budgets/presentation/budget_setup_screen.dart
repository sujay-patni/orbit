import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/presentation/budget_data.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

const _monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String monthName(YearMonth m) => '${_monthNames[m.month - 1]} ${m.year}';

/// One line the guided setup offers: a budget not set yet, with its suggestion (PLAN 2.9).
class SetupLine {
  const SetupLine(this.categoryId, this.label, this.suggestion);
  final String? categoryId;
  final String label;
  final BudgetSuggestion suggestion;
}

/// The overall (if none) and each top-level expense category without a budget, in category order.
List<SetupLine> setupLines(BudgetEngine engine, LedgerView ledger, List<YearMonth> months) {
  final taken = {for (final b in ledger.budgets) b.categoryId};
  final out = <SetupLine>[];
  void add(String? id, String label) {
    if (taken.contains(id)) return;
    final s = engine.suggest(id, months);
    if (s != null) out.add(SetupLine(id, label, s));
  }

  add(null, LedgerView.totalBudget);
  for (final c in ledger.pickableCategories(TxType.expense)) {
    if (c.parentId == null) add(c.id, c.name);
  }
  return out;
}

/// Guided setup (PLAN 2.9): pick a history window, review per-category suggestions, confirm. Nothing is
/// saved until Create; new budgets are calendar-month, Personal share (E1), saved with their settings in one
/// `store.atomic` block.
class BudgetSetupScreen extends StatefulWidget {
  const BudgetSetupScreen({super.key});
  @override
  State<BudgetSetupScreen> createState() => _BudgetSetupScreenState();
}

class _BudgetSetupScreenState extends State<BudgetSetupScreen> {
  int count = 3;
  final Set<String?> _off = {};
  bool saving = false;
  String? error;

  Future<void> _create(List<SetupLine> chosen) async {
    final store = LedgerScope.read(context);
    final generation = store.runtime.datasetGeneration.value;
    var order = store.state.budgets.fold<int>(0, (m, b) => b.sortOrder > m ? b.sortOrder : m);
    setState(() {
      saving = true;
      error = null;
    });
    final result = await store.atomic(generation, (w) async {
      for (final line in chosen) {
        final budget = Budget(
          id: const Uuid().v4(),
          categoryId: line.categoryId,
          amount: line.suggestion.suggested,
          sortOrder: ++order,
        );
        await w.saveBudget(budget);
        await BudgetStore.putPlanInTransaction(store.runtime.db, BudgetPlan.forNewBudget(budget.id));
      }
    });
    if (!mounted) return;
    switch (result) {
      case Saved():
        Navigator.of(context).maybePop();
      case Refused(:final message) || Failed(:final message):
        setState(() {
          saving = false;
          error = message;
        });
      case AlreadySaved():
        setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PageFrame(
    route: 'budgetSetup',
    child: Column(
      children: [
        const OrbitTopBar(title: 'Set up budgets', back: true),
        Expanded(
          child: BudgetDataBuilder(
            builder: (context, ledger, data) => switch (data) {
              BudgetDataLoading() => const EmptyNote('Loading spending…'),
              BudgetDataUnavailable(:final reason) => EmptyNote(reason),
              BudgetDataReady(:final engine) => _body(context, ledger, engine),
            },
          ),
        ),
      ],
    ),
  );

  Widget _body(BuildContext context, LedgerView ledger, BudgetEngine engine) {
    final months = BudgetEngine.lastFullMonths(LocalDate.today(), count: count);
    final lines = setupLines(engine, ledger, months);
    final chosen = [
      for (final l in lines)
        if (!_off.contains(l.categoryId) && l.suggestion.suggested > 0) l,
    ];
    String shown(int v) => AmountPrivacy.of(context).show(money(v, ledger.mainCurrency));
    final personalReady = engine.suggest(null, months) != null;
    return Column(
      children: [
        Expanded(
          child: ListView(
            key: const PageStorageKey('budget-setup'),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            children: [
              Text('Suggestions from your share of spending in', style: OrbitText.dim(context, OrbitText.rowSecondary)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final n in const [3, 6])
                    ChoiceChip(
                      label: Text('Last $n months'),
                      selected: count == n,
                      onSelected: (_) => setState(() => count = n),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                months.map(monthName).join(', '),
                key: const Key('setup-months'),
                style: OrbitText.on(context, OrbitText.row),
              ),
              const SizedBox(height: 12),
              if (!personalReady)
                const EmptyNote('Your share of spending is not available yet.')
              else if (lines.isEmpty)
                const EmptyNote('Every category already has a budget.')
              else
                for (final l in lines)
                  CheckboxListTile(
                    key: ValueKey('setup-${l.categoryId ?? 'overall'}'),
                    contentPadding: EdgeInsets.zero,
                    value: !_off.contains(l.categoryId) && l.suggestion.suggested > 0,
                    onChanged: l.suggestion.suggested <= 0
                        ? null
                        : (on) => setState(() => on == true ? _off.remove(l.categoryId) : _off.add(l.categoryId)),
                    title: Row(
                      children: [
                        Expanded(child: Text(l.label, style: OrbitText.on(context, OrbitText.row))),
                        Text(shown(l.suggestion.suggested), style: OrbitText.on(context, OrbitText.amount)),
                      ],
                    ),
                    subtitle: Text(
                      'Average ${shown(l.suggestion.average)} · lowest ${shown(l.suggestion.lowest)}'
                      ' · highest ${shown(l.suggestion.highest)}',
                      style: OrbitText.dim(context, OrbitText.rowSecondary),
                    ),
                  ),
              const SizedBox(height: 8),
              Text(
                'New budgets use the calendar month and your share of spending. You can change any of them later.',
                style: OrbitText.dim(context, OrbitText.caption),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: OrbitText.rowSecondary.copyWith(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: saving || chosen.isEmpty ? null : () => _create(chosen),
              child: Text(chosen.isEmpty ? 'Nothing to create' : 'Create ${chosen.length} budgets'),
            ),
          ),
        ),
      ],
    );
  }
}
