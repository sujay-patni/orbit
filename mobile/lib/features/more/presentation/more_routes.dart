import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/accounts/accounts.dart' show AccountsSettingsScreen, GroupSettingsScreen;
import 'package:orbit/features/agent/agent.dart' show AgentsScreen;
import 'package:orbit/features/backup/backup.dart' show BackupScreen;
import 'package:orbit/features/capture/capture.dart' show CaptureReads;
import 'package:orbit/features/goals/goals.dart' show GoalsScreen;
import 'package:orbit/features/more/presentation/more_screen.dart';
import 'package:orbit/features/rules/rules.dart' show RulesScreen;
import 'package:orbit/features/security/security.dart' show PrivacySettingsScreen;
import 'package:orbit/features/settings/settings.dart'
    show
        AboutOrbitScreen,
        CategorySettingsScreen,
        CurrencySettingsScreen,
        OrbitDataPrivacyScreen,
        SettingsScreen,
        TagScreen;
import 'package:orbit/features/shared_money/shared_money.dart' show PersonalSpendingScreen;
import 'package:orbit/features/transactions/transactions.dart' show RepeatScreen;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// The More tab and its settings and information routes.
final Map<String, OrbitPageBuilder> moreRoutes = {
  'goals': (context, route) => const GoalsScreen(),
  'rules': (context, route) => const RulesScreen(),
  'personal-spending': (context, route) => const PersonalSpendingScreen(),
  'backup': orbitRoute(
    bar: true,
    (context, route) => BackupScreen(
      openAutomatic: switch (route.arguments) {
        {'automatic': true} => true,
        _ => false,
      },
    ),
  ),
  'categories/{type}': orbitRoute(bar: true, (context, route) => CategorySettingsScreen(type: route.params['type']!)),
  'tags': orbitRoute(bar: true, (context, route) => const TagScreen()),
  'repeats': orbitRoute(bar: true, (context, route) => const RepeatScreen()),
  'currencies': orbitRoute(bar: true, (context, route) => const CurrencySettingsScreen()),
  'groups': orbitRoute(bar: true, (context, route) => const GroupSettingsScreen()),
  'accountsSetting': orbitRoute(bar: true, (context, route) => const AccountsSettingsScreen()),
  'privacy': (context, route) => const PrivacySettingsScreen(),
  'settings/about': orbitRoute((context, route) => const AboutOrbitScreen()),
  'settings/about/privacy': orbitRoute((context, route) => const OrbitDataPrivacyScreen()),
  'settings': orbitRoute(bar: true, (context, route) => const SettingsScreen()),
  'more': orbitRoute(
    bar: true,
    (context, route) => MoreScreen(
      captureReads: switch (context.getInheritedWidgetOfExactType<LedgerScope>()?.notifier?.runtime.db) {
        final db? => CaptureReads(db),
        null => null,
      },
    ),
  ),
  'pcManager': orbitRoute((context, route) => const AgentsScreen(), tab: 'more'),
  // 'help' is F8's Help centre (features/help).
  for (final name in ['style', 'feedback'])
    name: orbitRoute(bar: true, (context, route) => MoreInfoScreen(route: name)),
};
