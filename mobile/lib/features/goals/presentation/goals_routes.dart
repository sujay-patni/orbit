import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/goals/presentation/goal_link_screens.dart';
import 'package:orbit/features/goals/presentation/goal_report_screen.dart';
import 'package:orbit/features/goals/presentation/goals_screen.dart';

/// F6 (0.5) route registry. `goals` (the list) stays in `more_routes.dart`. Link screens take amounts, so they
/// reveal amounts while editing (`AmountEditorReveal`).
final Map<String, OrbitPageBuilder> goalsRoutes = {
  'goal/{id}': orbitRoute(tab: 'more', (context, route) => GoalsScreen(goalId: route.params['id']!)),
  // Read-only, so no AmountEditorReveal: amounts follow the hide-amounts setting.
  'goal/{id}/report': orbitRoute(tab: 'more', (context, route) => GoalReportScreen(goalId: route.params['id']!)),
  'goal/{id}/link?tx={tx}': orbitRoute(
    tab: 'more',
    (context, route) => AmountEditorReveal(
      child: GoalLinkScreen(goalId: route.params['id'], txId: route.query['tx']),
    ),
  ),
  'goalLink?tx={tx}': orbitRoute(
    tab: 'more',
    (context, route) => AmountEditorReveal(child: GoalLinkScreen(txId: route.query['tx'])),
  ),
};
