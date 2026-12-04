import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/accounts/presentation/account_detail_screen.dart';
import 'package:orbit/features/accounts/presentation/account_edit_screen.dart';
import 'package:orbit/features/accounts/presentation/accounts_screen.dart';
import 'package:orbit/features/goals/goals.dart' show GoalAccountSummary;

final Map<String, OrbitPageBuilder> accountsRoutes = {
  'accounts': orbitRoute(bar: true, (context, route) => const AccountsScreen()),
  'account/{id}': orbitRoute(
    bar: true,
    (context, route) => AccountDetailScreen(
      id: route.params['id']!,
      goalsSummary: GoalAccountSummary(accountId: route.params['id']!),
    ),
  ),
  'totalstats': orbitRoute(bar: true, (context, route) => const TotalStatsScreen()),
  'accountEdit/{id}': (context, route) => AmountEditorReveal(
    child: AccountEditScreen(
      id: route.params['id'] == 'new' ? null : route.params['id'],
      presetKind: route.query['kind'],
      presetCurrency: route.query['currency'],
      suggestedName: route.query['name'],
    ),
  ),
};
