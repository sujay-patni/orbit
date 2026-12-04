import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/budgets/presentation/budget_history_screen.dart';
import 'package:orbit/features/budgets/presentation/budget_screens.dart';
import 'package:orbit/features/budgets/presentation/budget_setup_screen.dart';

/// F3 (0.5) route registry (screens.md C1, rulings 21). The three budget routes moved here from
/// `more_routes.dart` unchanged; `budgetSetup` is a form (no bar), `budgetHistory/{id}` keeps the bar like `budget/`.
final Map<String, OrbitPageBuilder> budgetRoutes = {
  'budgets': orbitRoute(bar: true, (context, route) => const BudgetScreen()),
  'budgetEdit/{id}': orbitRoute(
    bar: true,
    (context, route) => AmountEditorReveal(child: BudgetEditScreen(id: route.params['id']!)),
  ),
  'budget/{id}/{month}': orbitRoute(
    bar: true,
    (context, route) => BudgetDetailScreen(id: route.params['id']!, initialPeriodKey: route.params['month']!),
  ),
  'budgetSetup': (context, route) => const BudgetSetupScreen(),
  'budgetHistory/{id}': orbitRoute(
    bar: true,
    tab: 'more',
    (context, route) => BudgetHistoryScreen(id: route.params['id']!),
  ),
  // Lowercase first segment is accepted by the unchanged Dart/native notification validators.
  'budget-history/{id}': orbitRoute(
    bar: true,
    tab: 'more',
    (context, route) => BudgetHistoryScreen(id: route.params['id']!),
  ),
};
