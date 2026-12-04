import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/catalogue/design_catalogue_screen.dart' show designCatalogueRoutes;
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/accounts/accounts.dart' show accountsRoutes;
import 'package:orbit/features/agent/agent.dart' show agentRoutes;
import 'package:orbit/features/budgets/budgets.dart' show budgetRoutes;
import 'package:orbit/features/capture/capture.dart' show captureRoutes;
import 'package:orbit/features/goals/goals.dart' show goalsRoutes;
import 'package:orbit/features/help/help.dart' show helpRoutes;
import 'package:orbit/features/home/home.dart' show homeRootRoutes, homeRoutes;
import 'package:orbit/features/investments/investments.dart' show investmentsRoutes, pnlRoutes;
import 'package:orbit/features/more/more.dart' show moreRoutes;
import 'package:orbit/features/onboarding/onboarding.dart' show onboardingRoutes;
import 'package:orbit/features/review/review.dart' show reviewRoutes;
import 'package:orbit/features/search/search.dart' show searchRoutes;
import 'package:orbit/features/shared_money/shared_money.dart' show peopleRoutes;
import 'package:orbit/features/stats/stats.dart' show statsRoutes;
import 'package:orbit/features/trading/trading.dart' show tradingRoutes;
import 'package:orbit/features/transactions/transactions.dart' show commonRoutes, transactionsRoutes;

/// The app's routes. Each feature owns one registry file and adds `pattern: builder` entries there
/// only; patterns use `{param}` for path parameters.
abstract final class RouteTable {
  static final Map<String, OrbitPageBuilder> _all = merge([
    homeRootRoutes,
    transactionsRoutes,
    accountsRoutes,
    statsRoutes,
    searchRoutes,
    investmentsRoutes,
    pnlRoutes,
    moreRoutes,
    commonRoutes,
    reviewRoutes,
    homeRoutes,
    captureRoutes,
    goalsRoutes,
    budgetRoutes,
    peopleRoutes,
    tradingRoutes,
    agentRoutes,
    onboardingRoutes,
    helpRoutes,
    designCatalogueRoutes(), // debug builds only
  ]);

  /// Joins registries in order. A pattern registered twice is a programming error (the later one
  /// would silently win), so debug builds stop on it.
  @visibleForTesting
  static Map<String, OrbitPageBuilder> merge(List<Map<String, OrbitPageBuilder>> registries) {
    final all = <String, OrbitPageBuilder>{};
    for (final r in registries) {
      for (final e in r.entries) {
        assert(!all.containsKey(e.key), 'Route pattern "${e.key}" is registered twice.');
        all[e.key] = e.value;
      }
    }
    return all;
  }

  /// The builder and parsed route for [settings], or null when no session has ported it yet.
  static (OrbitPageBuilder, OrbitRoute)? match(RouteSettings settings) => matchIn(_all, settings);

  /// The spec of the route line [name] matches; [OrbitRouteSpec.plain] when none matches.
  static OrbitRouteSpec specOf(String name) => specIn(_all, name);

  @visibleForTesting
  static OrbitRouteSpec specIn(Map<String, OrbitPageBuilder> all, String name) {
    final m = matchIn(all, RouteSettings(name: name));
    return m == null ? OrbitRouteSpec.plain : orbitRouteSpecOf(m.$1);
  }

  @visibleForTesting
  static (OrbitPageBuilder, OrbitRoute)? matchIn(Map<String, OrbitPageBuilder> all, RouteSettings settings) {
    final uri = Uri.parse(settings.name ?? '');
    final segments = uri.pathSegments;
    for (final e in all.entries) {
      final pattern = Uri.parse(e.key.split('?').first).pathSegments;
      if (pattern.length != segments.length) continue;
      final params = <String, String>{};
      var ok = true;
      for (var i = 0; i < pattern.length && ok; i++) {
        final p = pattern[i];
        if (p.startsWith('{') && p.endsWith('}')) {
          params[p.substring(1, p.length - 1)] = segments[i];
        } else {
          ok = p == segments[i];
        }
      }
      if (ok) return (e.value, OrbitRoute(settings.name!, params, uri.queryParameters, settings.arguments));
    }
    return null;
  }

  static Set<String> get patterns => _all.keys.toSet();
}
