import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/routing/routes.dart';

void main() {
  test('route patterns match path parameters, query strings and exact segment counts', () {
    Widget page(BuildContext c, OrbitRoute r) => const SizedBox();
    final all = {'edit/{id}?preset={preset}&type={type}': page, 'catstats/{key}/{type}': page, 'txs': page};
    final edit = RouteTable.matchIn(all, const RouteSettings(name: 'edit/new?type=expense'))!.$2;
    expect(edit.params, {'id': 'new'});
    expect(edit.query, {'type': 'expense'});
    expect(RouteTable.matchIn(all, const RouteSettings(name: 'catstats/food/expense'))!.$2.params, {
      'key': 'food',
      'type': 'expense',
    });
    expect(RouteTable.matchIn(all, const RouteSettings(name: 'catstats/food')), isNull);
    expect(RouteTable.matchIn(all, const RouteSettings(name: 'txs', arguments: 1))!.$2.arguments, 1);
    expect(RouteTable.matchIn(all, const RouteSettings(name: 'stats')), isNull);
  });

  test('route lines say bar exactly where the old hand-kept lists did, for every registered route', () {
    // A concrete name per pattern: {param} becomes a sample value, the ?query part is dropped.
    final names = [
      for (final p in RouteTable.patterns) p.split('?').first.replaceAll(RegExp(r'\{[^}]+\}'), 'x1'),
      // Names screens pass to PageFrame that are not the pattern itself.
      'edit', 'filter', 'search', 'edit/new', 'accountEdit/new', 'memo/new', 'investments/ipo/new',
      'categories/expense', 'budget/b1/2026-11', 'unknown/page',
    ];
    expect(RouteTable.patterns.length, greaterThan(40));
    for (final n in names) {
      expect(OrbitRoutes.showsBar(n), _oldShowsBar(n), reason: n);
    }
  });

  test('People and real-trading entry points are wired into the application registry', () {
    for (final route in [
      'people',
      'people?item=bill',
      'people/source/borrow',
      'people/counterparty/person',
      'people/record?mode=lent&person=person',
      'people/new/group',
      'people/older',
    ]) {
      expect(RouteTable.match(RouteSettings(name: route)), isNotNull, reason: route);
      expect(RouteTable.specOf(route).tab, 'more');
      expect(RouteTable.specOf(route).bar, isFalse);
    }
    for (final route in [
      'trading',
      'trading/setup',
      'trading/deleted',
      'trading/position/fill',
      'trading/new',
      'trading/fill/fill',
    ]) {
      expect(RouteTable.match(RouteSettings(name: route)), isNotNull, reason: route);
      expect(RouteTable.specOf(route).tab, 'investments');
      expect(RouteTable.specOf(route).bar, !['trading/new', 'trading/fill/fill'].contains(route));
    }
    expect(RouteTable.match(const RouteSettings(name: 'personal-spending')), isNotNull);
  });

  test('Agents and the legacy PC Manager alias use the More tab without duplicate routes', () {
    for (final route in ['agents', 'agents/connect', 'agents/synthetic-id', 'pcManager']) {
      expect(RouteTable.match(RouteSettings(name: route)), isNotNull, reason: route);
      expect(RouteTable.specOf(route).tab, 'more');
      expect(RouteTable.specOf(route).bar, isFalse);
    }
    expect(RouteTable.match(const RouteSettings(name: 'agents/connect'))!.$2.params, isEmpty);
    expect(RouteTable.match(const RouteSettings(name: 'agents/synthetic-id'))!.$2.params, {'id': 'synthetic-id'});
  });

  test('a plain route line means no bar and no tab; orbitRoute carries both', () {
    Widget page(BuildContext c, OrbitRoute r) => const SizedBox();
    final all = {
      'plain': page,
      'barred/{id}': orbitRoute(page, bar: true, tab: 'more'),
      'tabbed': orbitRoute(page, tab: 'money'),
    };
    expect(RouteTable.specIn(all, 'plain').bar, isFalse);
    expect(RouteTable.specIn(all, 'plain').tab, isNull);
    expect(RouteTable.specIn(all, 'barred/7').bar, isTrue);
    expect(RouteTable.specIn(all, 'barred/7').tab, 'more');
    expect(RouteTable.specIn(all, 'tabbed').bar, isFalse);
    expect(RouteTable.specIn(all, 'tabbed').tab, 'money');
    expect(RouteTable.specIn(all, 'nothing').bar, isFalse);
    // The wrapped builder still builds the page.
    expect(RouteTable.matchIn(all, const RouteSettings(name: 'barred/7'))!.$2.params, {'id': '7'});
  });

  test('a pattern registered twice stops debug builds', () {
    Widget page(BuildContext c, OrbitRoute r) => const SizedBox();
    expect(
      RouteTable.merge([
        {'a': page},
        {'b': page},
      ]).keys,
      ['a', 'b'],
    );
    expect(
      () => RouteTable.merge([
        {'a': page},
        {'a': page},
      ]),
      throwsA(isA<AssertionError>()),
    );
  });
}

/// The hand-kept bar lists that `navigation.dart` used before route lines carried `bar` (0.4.2).
bool _oldShowsBar(String route) {
  const roots = {'home', 'txs', 'accounts', 'stats', 'investments', 'more', 'trading'};
  const pages = {
    'settings',
    'bookmarks',
    'currencies',
    'groups',
    'accountsSetting',
    'backup',
    'trash',
    'budgets',
    'tags',
    'repeats',
    'totalstats',
    'style',
    'help',
    'feedback',
    'investments/setup',
    'investments/pnl',
    'trading/setup',
    'trading/deleted',
  };
  const prefixes = [
    'budget/',
    'budgetEdit/',
    'budgetHistory/',
    'budget-history/',
    'categories/',
    'catstats/',
    'account/',
    'investments/instrument/',
    'investments/trade/',
    'investments/ipo/',
    'trading/position/',
    'investments/pnl/sale/',
  ];
  // Forms under a bar prefix: no bar (0.6 F5 B1 adds the trade edit form).
  return route != 'investments/ipo/new' &&
      !(route.startsWith('investments/trade/') && route.endsWith('/edit')) &&
      (roots.contains(route) || pages.contains(route) || prefixes.any(route.startsWith));
}
