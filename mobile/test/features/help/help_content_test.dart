// F8 PLAN §8.4: every bundled article parses, has the required sections, unique ids, links that resolve
// and needs that match the prerequisite rules; search ranks as expected; content lint.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show RouteSettings;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/features/help/domain/help_article.dart';
import 'package:orbit/features/help/help.dart';
import 'package:orbit/features/help/presentation/help_screens.dart' show helpSections;
import 'package:orbit/shared/prerequisites/prereq_rules.dart';

List<HelpSpan> spansOf(HelpBlock b) => switch (b) {
  HelpParagraph(:final spans) => spans,
  HelpList(:final items) => [for (final i in items) ...i],
  HelpHeading() => const [],
};

void main() {
  final ids = (jsonDecode(File('assets/help/index.json').readAsStringSync()) as List).cast<String>();
  final articles = [for (final id in ids) HelpParser.parse(File('assets/help/$id.md').readAsStringSync())];
  final byId = {for (final a in articles) a.id: a};

  test('the index lists exactly the article files, with matching ids', () {
    final files = Directory('assets/help')
        .listSync()
        .map((f) => f.uri.pathSegments.last)
        .where((n) => n.endsWith('.md'));
    expect(ids.toSet(), {for (final f in files) f.substring(0, f.length - 3)});
    expect(ids.toSet().length, ids.length);
    for (final (i, a) in articles.indexed) {
      expect(a.id, ids[i]);
    }
  });

  test('Phase B indexes every shipped section and assigns one topic to each covered route', () {
    expect({for (final a in articles) a.section}, helpSections.toSet());
    final routes = [for (final a in articles) ...a.routes];
    expect(routes.toSet().length, routes.length);
    for (final section in helpSections) {
      final orders = articles.where((a) => a.section == section).map((a) => a.order).toList();
      expect(orders.toSet().length, orders.length, reason: section);
    }
  });

  test('every article has What it is and numbered Steps', () {
    for (final a in articles) {
      expect(a.headings.first, 'What it is', reason: a.id);
      final steps = a.blocks.indexWhere((b) => b is HelpHeading && b.text == 'Steps');
      expect(steps, greaterThan(0), reason: a.id);
      final list = a.blocks.skip(steps + 1).first;
      expect(list, isA<HelpList>().having((l) => l.ordered, 'ordered', isTrue), reason: a.id);
    }
  });

  test('help: and orbit: links and related ids resolve', () {
    for (final a in articles) {
      for (final link in [for (final b in a.blocks) ...spansOf(b)].map((s) => s.link).whereType<String>()) {
        if (link.startsWith('help:')) {
          expect(byId, contains(link.substring(5)), reason: '${a.id} → $link');
        } else {
          expect(RouteTable.match(RouteSettings(name: link.substring(6))), isNotNull, reason: '${a.id} → $link');
        }
      }
      for (final r in a.related) {
        expect(byId, contains(r), reason: '${a.id} related $r');
      }
      for (final r in a.routes) {
        expect(RouteTable.patterns.map((p) => p.split('?').first), contains(r), reason: '${a.id} route $r');
      }
    }
  });

  test('needs: entries are rule needs, and rules point at articles that exist', () {
    for (final a in articles) {
      for (final n in a.needs) {
        expect(needFromSpec(n), isNotNull, reason: '${a.id} needs $n');
      }
    }
    expect(needFromSpec('accounts:2'), PrereqRules.of(OrbitFeature.transfer).single.need);
    for (final f in OrbitFeature.values) {
      for (final p in PrereqRules.of(f)) {
        if (p.helpId case final id?) expect(byId, contains(id), reason: '$f → $id');
      }
    }
  });

  test('search: title beats keywords beats body', () {
    String? top(String q) => HelpSearch.search(articles, q).firstOrNull?.id;
    expect(top('first transfer'), 'getting-started-transfer');
    expect(top('broker'), 'investments-setup');
    expect(top('teach'), 'capture-teach');
    expect(top('lakh'), 'currency-format');
    expect(top('CATÉGORIES'), 'categories');
    expect(top('split'), 'shared-split');
    expect(top('automatic backup'), 'backup-auto');
    expect(top('gateway'), 'agents-gateway');
    expect(top('USB'), 'agents-usb');
    expect(HelpSearch.search(articles, 'zzzz'), isEmpty);
  });

  test('title highlighting preserves display case, accents, and unmatched text', () {
    expect(HelpSearch.titleRuns('Café and Tea', 'CAFE tea'), [('Café', true), (' and ', false), ('Tea', true)]);
    expect(HelpSearch.titleRuns('Banana', 'ana'), [('B', false), ('anana', true)]);
  });

  test('content lint: short paragraphs, no rupee sign outside India-module articles', () {
    for (final a in articles) {
      for (final b in a.blocks.whereType<HelpParagraph>()) {
        final sentences = RegExp(r'[.?!](\s|$)').allMatches(b.plainText).length;
        expect(sentences, lessThanOrEqualTo(3), reason: '${a.id}: ${b.plainText}');
      }
      if (a.module == null) expect(a.plainText, isNot(contains('₹')), reason: a.id);
    }
  });

  test('parser refuses what the subset does not support', () {
    expect(() => HelpParser.parse('no front matter'), throwsA(isA<HelpFormatException>()));
    expect(
      () => HelpParser.parse('---\nid: x\ntitle: X\nsection: S\n---\n# H1'),
      throwsA(isA<HelpFormatException>()),
    );
    expect(
      () => HelpParser.parse('---\nid: x\ntitle: X\nsection: S\n---\n[web](https://example.com)'),
      throwsA(isA<HelpFormatException>()),
    );
    expect(HelpParser.parseInline('a **b** *c* [d](help:e)'), const [
      HelpSpan('a '),
      HelpSpan('b', bold: true),
      HelpSpan(' '),
      HelpSpan('c', italic: true),
      HelpSpan(' '),
      HelpSpan('d', link: 'help:e'),
    ]);
  });

  test('HelpTopics maps a screen route to its article', () {
    const topics = {
      'home': 'getting-started-welcome',
      'agents/gateway/activity': 'agents-gateway',
      'agents/usb-fixture': 'agents-usb',
      'pcManager': 'agents-usb',
      'capture/sms-scan': 'capture-setup',
      'txs': 'money-views',
      'accounts': 'accounts-add',
      'account/cash': 'accounts-balances',
      'stats': 'stats-overview',
      'investments': 'investments-enable',
      'investments/setup?kind=mf': 'investments-setup',
      'investments/instrument/share': 'investments-buy',
      'trading': 'trading-wallet',
      'people': 'shared-people',
      'goals': 'goals',
      'goal/holiday/link': 'goals-link',
      'budgets': 'budgets-alerts',
      'capture': 'capture-review',
      'capture/teach/abc': 'capture-teach',
      'search': 'money-search',
      'bookmarks': 'money-bookmarks',
      'memo/test': 'money-memos',
      'rules': 'categories',
      'repeats': 'money-repeat',
      'tags': 'money-tags',
      'backup': 'backup-auto',
      'settings/features': 'features',
    };
    for (final entry in topics.entries) {
      expect(HelpTopics.forRoute(articles, entry.key), entry.value, reason: entry.key);
    }
    expect(HelpTopics.forRoute(articles, 'nowhere'), isNull);
  });
}
