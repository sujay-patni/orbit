import 'package:flutter/material.dart';

/// An Orbit route: `edit/{id}?preset={preset}&type={type}` → path params + query.
class OrbitRoute {
  OrbitRoute(this.name, this.params, this.query, this.arguments);
  final String name;
  final Map<String, String> params, query;
  final Object? arguments;
}

typedef OrbitPageBuilder = Widget Function(BuildContext context, OrbitRoute route);

/// What a route line declares besides its builder. A plain `'pattern': builder` entry means
/// [OrbitRouteSpec.plain]: no bottom bar, tab taken from the stack.
class OrbitRouteSpec {
  const OrbitRouteSpec({this.bar = false, this.tab});
  static const plain = OrbitRouteSpec();

  /// The page draws the bottom tab bar.
  final bool bar;

  /// The bottom tab the page belongs to, when it is fixed (`home`, `money`, `investments`, `more`).
  /// Informational today: the bar highlights the tab of the active root on the stack.
  final String? tab;
}

final _specs = Expando<OrbitRouteSpec>('OrbitRouteSpec');

/// Marks a route line: `'budgets': orbitRoute((context, route) => const BudgetScreen(), bar: true)`.
/// Returns a new builder, so one function can be registered under several specs.
OrbitPageBuilder orbitRoute(OrbitPageBuilder builder, {bool bar = false, String? tab}) {
  Widget wrapped(BuildContext context, OrbitRoute route) => builder(context, route);
  _specs[wrapped] = OrbitRouteSpec(bar: bar, tab: tab);
  return wrapped;
}

OrbitRouteSpec orbitRouteSpecOf(OrbitPageBuilder builder) => _specs[builder] ?? OrbitRouteSpec.plain;
