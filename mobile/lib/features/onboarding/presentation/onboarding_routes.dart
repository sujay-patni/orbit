import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/onboarding/domain/setup_progress.dart';
import 'package:orbit/features/onboarding/presentation/features_screen.dart';
import 'package:orbit/features/onboarding/presentation/setup_screen.dart';

/// First-run setup and Settings → Features (F8).
final Map<String, OrbitPageBuilder> onboardingRoutes = {
  SetupScreen.route: (context, route) => SetupScreen(progress: route.arguments as SetupProgress?),
  '${FeaturesScreen.route}?module={module}': orbitRoute(
    tab: 'more',
    (context, route) => FeaturesScreen(focus: OrbitModule.byId(route.query['module'] ?? '')),
  ),
};
