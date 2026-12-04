import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:orbit/features/help/domain/help_article.dart';

/// The bundled Help articles (offline, reviewed in Git). `assets/help/index.json` lists the ids; each
/// article is `assets/help/<id>.md`. Loaded once per bundle and kept in memory (about 55 small files).
class HelpRepository {
  HelpRepository([AssetBundle? bundle]) : _bundle = bundle ?? rootBundle;
  final AssetBundle _bundle;

  static const indexPath = 'assets/help/index.json';
  static String pathOf(String id) => 'assets/help/$id.md';

  static final _cache = Expando<Future<List<HelpArticle>>>();

  /// Every article, in index order.
  Future<List<HelpArticle>> all() => _cache[_bundle] ??= _load();

  Future<List<HelpArticle>> _load() async {
    final ids = (jsonDecode(await _bundle.loadString(indexPath)) as List).cast<String>();
    return [for (final id in ids) HelpParser.parse(await _bundle.loadString(pathOf(id)))];
  }

  Future<HelpArticle?> byId(String id) async => (await all()).where((a) => a.id == id).firstOrNull;
}

/// Route → article, from the articles' `routes:` (F8 PLAN §8.2). Flow tickets add `HelpLink` to their
/// headers with [HelpTopics.forRoute]; a route without an article gets none.
abstract final class HelpTopics {
  static String? forRoute(List<HelpArticle> articles, String route) {
    final path = Uri.parse(route).path;
    for (final a in articles) {
      for (final r in a.routes) {
        if (_matches(r, path)) return a.id;
      }
    }
    return null;
  }

  static bool _matches(String pattern, String path) {
    final p = Uri.parse(pattern).pathSegments, s = Uri.parse(path).pathSegments;
    if (p.length != s.length) return false;
    for (var i = 0; i < p.length; i++) {
      if (!(p[i].startsWith('{') && p[i].endsWith('}')) && p[i] != s[i]) return false;
    }
    return true;
  }
}
