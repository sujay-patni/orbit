import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show RouteSettings;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/features/help/help.dart' show HelpParser, HelpTopics;

void main() {
  test('Route examples cover all registered routes with resolvable audit paths', () {
    final entries = (jsonDecode(File('test/fixtures/route-examples.json').readAsStringSync()) as Map<String, Object?>)
        .cast<String, String>();
    expect(entries.keys.toSet(), RouteTable.patterns);
    for (final route in entries.entries) {
      expect(RouteTable.match(RouteSettings(name: route.value)), isNotNull, reason: route.key);
    }

    final index = jsonDecode(File('assets/help/index.json').readAsStringSync()) as List<Object?>;
    final articles = [
      for (final id in index.cast<String>()) HelpParser.parse(File('assets/help/$id.md').readAsStringSync()),
    ];
    const noArticle = {'design-catalogue', 'feedback', 'help', 'help/{id}', 'more', 'style'};
    for (final row in entries.entries) {
      final topic = HelpTopics.forRoute(articles, row.value);
      expect(topic, noArticle.contains(row.key) ? isNull : isNotEmpty, reason: row.key);
    }

    // F9 r4 §8.3: each older toolbar reaches its Help through More options or a body link.
    const toolbarArticles = {
      'txs': 'money-views',
      'entries': 'money-views',
      'stats': 'stats-overview',
      'catstats/food/expense': 'stats-overview',
      'totalstats': 'stats-overview',
      'filter/2026-11': 'money-search',
      'investments': 'investments-enable',
      'budgets': 'budgets-alerts',
      'budget/food-budget/2026-11': 'budgets-alerts',
      'budgetEdit/food-budget': 'budgets-alerts',
      'memo/new': 'money-memos',
    };
    for (final MapEntry(key: route, value: article) in toolbarArticles.entries) {
      expect(HelpTopics.forRoute(articles, route), article, reason: route);
    }
  });
}
