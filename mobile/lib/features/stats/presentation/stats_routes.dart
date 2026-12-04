import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/stats/presentation/stats_screen.dart';

final Map<String, OrbitPageBuilder> statsRoutes = {
  'stats': orbitRoute(bar: true, (context, route) => const StatsScreen()),
  'catstats/{key}/{type}': orbitRoute(
    bar: true,
    (context, route) => CategoryStatsScreen(
      categoryKey: route.params['key']!,
      type: route.params['type']!,
    ),
  ),
};
