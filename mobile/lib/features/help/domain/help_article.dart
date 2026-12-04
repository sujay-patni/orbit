/// Help articles (F8 PLAN §8): one Markdown file per article under `assets/help/`, with front matter.
/// This file is pure: parsing, the strict Markdown subset and search. No Flutter.
library;

/// One parsed article.
class HelpArticle {
  const HelpArticle({
    required this.id,
    required this.title,
    required this.section,
    required this.blocks,
    this.module,
    this.routes = const [],
    this.needs = const [],
    this.keywords = const [],
    this.related = const [],
    this.order = 100,
  });

  final String id, title;

  /// The Help home section it is listed under ("Getting started", "Money", …).
  final String section;

  /// The optional module it belongs to (`OrbitModule.id`); listed only while that module is on.
  final String? module;

  /// Screens whose `?` opens this article.
  final List<String> routes;

  /// Prerequisites in rule form (`account`, `account:investment`, `category:expense`, `platform:stock`…).
  final List<String> needs;
  final List<String> keywords, related;
  final int order;
  final List<HelpBlock> blocks;

  /// Every heading's text, in order.
  Iterable<String> get headings => blocks.whereType<HelpHeading>().map((h) => h.text);

  /// The plain text of the body, for search.
  String get plainText => blocks.map((b) => b.plainText).join('\n');
}

/// A block of the Markdown subset: headings (##, ###), paragraphs, numbered and bulleted lists.
sealed class HelpBlock {
  const HelpBlock();
  String get plainText;
}

class HelpHeading extends HelpBlock {
  const HelpHeading(this.level, this.text);
  final int level;
  final String text;
  @override
  String get plainText => text;
}

class HelpParagraph extends HelpBlock {
  const HelpParagraph(this.spans);
  final List<HelpSpan> spans;
  @override
  String get plainText => spans.map((s) => s.text).join();
}

class HelpList extends HelpBlock {
  const HelpList({required this.ordered, required this.items});
  final bool ordered;
  final List<List<HelpSpan>> items;
  @override
  String get plainText => items.map((i) => i.map((s) => s.text).join()).join('\n');
}

/// Inline text: plain, **bold**, *italic*, or a `[label](target)` link. Links are `help:<id>` (another
/// article) or `orbit:<route>` (a screen, opened through the navigator).
class HelpSpan {
  const HelpSpan(this.text, {this.bold = false, this.italic = false, this.link});
  final String text;
  final bool bold, italic;
  final String? link;

  @override
  bool operator ==(Object other) =>
      other is HelpSpan && other.text == text && other.bold == bold && other.italic == italic && other.link == link;
  @override
  int get hashCode => Object.hash(text, bold, italic, link);
  @override
  String toString() =>
      'HelpSpan($text${bold ? ', bold' : ''}${italic ? ', italic' : ''}${link == null ? '' : ', $link'})';
}

class HelpFormatException implements Exception {
  const HelpFormatException(this.message);
  final String message;
  @override
  String toString() => 'HelpFormatException: $message';
}

abstract final class HelpParser {
  /// Parses one article file. Throws [HelpFormatException] on anything outside the subset, so a broken
  /// article fails its test instead of rendering oddly.
  static HelpArticle parse(String source) {
    final lines = source.replaceAll('\r\n', '\n').split('\n');
    if (lines.isEmpty || lines.first.trim() != '---') throw const HelpFormatException('Missing front matter.');
    final end = lines.indexWhere((l) => l.trim() == '---', 1);
    if (end < 0) throw const HelpFormatException('Front matter is not closed.');
    final meta = <String, String>{};
    for (final line in lines.sublist(1, end)) {
      if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
      final i = line.indexOf(':');
      if (i <= 0) throw HelpFormatException('Bad front matter line: $line');
      meta[line.substring(0, i).trim()] = line.substring(i + 1).trim();
    }
    String required(String key) => meta[key] ?? (throw HelpFormatException('Front matter needs "$key".'));
    List<String> list(String key) {
      final v = meta[key];
      if (v == null || v.isEmpty) return const [];
      if (!v.startsWith('[') || !v.endsWith(']')) throw HelpFormatException('"$key" must be a [list].');
      return [
        for (final p in v.substring(1, v.length - 1).split(','))
          if (p.trim().isNotEmpty) p.trim(),
      ];
    }

    return HelpArticle(
      id: required('id'),
      title: required('title'),
      section: required('section'),
      module: meta['module'],
      routes: list('routes'),
      needs: list('needs'),
      keywords: list('keywords'),
      related: list('related'),
      order: int.tryParse(meta['order'] ?? '') ?? 100,
      blocks: parseBody(lines.sublist(end + 1)),
    );
  }

  static final _numbered = RegExp(r'^(\d+)\.\s+(.*)$');

  static List<HelpBlock> parseBody(List<String> lines) {
    final blocks = <HelpBlock>[];
    final paragraph = <String>[];
    List<List<HelpSpan>>? items;
    bool? ordered;

    void flushParagraph() {
      if (paragraph.isEmpty) return;
      blocks.add(HelpParagraph(parseInline(paragraph.join(' '))));
      paragraph.clear();
    }

    void flushList() {
      if (items == null) return;
      blocks.add(HelpList(ordered: ordered!, items: items!));
      items = null;
      ordered = null;
    }

    for (final raw in lines) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        flushParagraph();
        flushList();
        continue;
      }
      if (line.startsWith('#')) {
        flushParagraph();
        flushList();
        final level = line.indexOf(' ');
        if (level < 2 || level > 3 || line.substring(0, level).replaceAll('#', '').isNotEmpty) {
          throw HelpFormatException('Only ## and ### headings are allowed: $line');
        }
        blocks.add(HelpHeading(level, line.substring(level + 1).trim()));
        continue;
      }
      final number = _numbered.firstMatch(line);
      final bullet = line.startsWith('- ') ? line.substring(2) : null;
      if (number != null || bullet != null) {
        flushParagraph();
        final isOrdered = number != null;
        if (ordered != null && ordered != isOrdered) flushList();
        ordered = isOrdered;
        (items ??= []).add(parseInline(number?.group(2) ?? bullet!));
        continue;
      }
      if (items != null && raw.startsWith('   ')) {
        // A continuation line of the last list item.
        items!.last.addAll(parseInline(' ${line.trim()}'));
        continue;
      }
      flushList();
      paragraph.add(line.trim());
    }
    flushParagraph();
    flushList();
    return blocks;
  }

  static final _inline = RegExp(r'\*\*(.+?)\*\*|\*(.+?)\*|\[([^\]]+)\]\(([^)\s]+)\)');

  /// Bold, italic and links; everything else is plain text. Nesting is not part of the subset.
  static List<HelpSpan> parseInline(String text) {
    final spans = <HelpSpan>[];
    var at = 0;
    for (final m in _inline.allMatches(text)) {
      if (m.start > at) spans.add(HelpSpan(text.substring(at, m.start)));
      if (m.group(1) != null) {
        spans.add(HelpSpan(m.group(1)!, bold: true));
      } else if (m.group(2) != null) {
        spans.add(HelpSpan(m.group(2)!, italic: true));
      } else {
        final target = m.group(4)!;
        if (!target.startsWith('help:') && !target.startsWith('orbit:')) {
          throw HelpFormatException('Links must be help: or orbit: ($target).');
        }
        spans.add(HelpSpan(m.group(3)!, link: target));
      }
      at = m.end;
    }
    if (at < text.length) spans.add(HelpSpan(text.substring(at)));
    return spans;
  }
}

/// D10: in-memory weighted search. Title beats keywords beats body; case- and accent-insensitive.
abstract final class HelpSearch {
  static List<HelpArticle> search(Iterable<HelpArticle> articles, String query) {
    final words = _words(query).toList();
    if (words.isEmpty) return const [];
    final scored = <(int, HelpArticle)>[];
    for (final a in articles) {
      final title = fold(a.title), keys = fold(a.keywords.join(' ')), body = fold(a.plainText);
      var score = 0;
      for (final w in words) {
        final s = title.contains(w)
            ? 100
            : keys.contains(w)
            ? 30
            : body.contains(w)
            ? 5
            : 0;
        if (s == 0) {
          score = 0;
          break;
        }
        score += s;
      }
      if (score > 0) scored.add((score, a));
    }
    scored.sort((x, y) => y.$1 != x.$1 ? y.$1.compareTo(x.$1) : x.$2.order.compareTo(y.$2.order));
    return [for (final (_, a) in scored) a];
  }

  static Iterable<String> _words(String query) => fold(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty);

  /// Match offsets in the displayed title using the same case and accent folding as the search.
  static List<(String, bool)> titleRuns(String title, String query) {
    final folded = fold(title);
    if (folded.length != title.length || title.isEmpty) return [(title, false)];
    final marked = List.filled(title.length, false);
    for (final word in _words(query)) {
      for (var start = folded.indexOf(word); start >= 0; start = folded.indexOf(word, start + 1)) {
        marked.fillRange(start, start + word.length, true);
      }
    }
    final runs = <(String, bool)>[];
    var start = 0;
    for (var end = 1; end <= marked.length; end++) {
      if (end < marked.length && marked[end] == marked[start]) continue;
      runs.add((title.substring(start, end), marked[start]));
      start = end;
    }
    return runs;
  }

  static const _accents = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', //
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', //
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ñ': 'n', 'ç': 'c',
  };

  /// Lower case without accents.
  static String fold(String s) => s.toLowerCase().split('').map((c) => _accents[c] ?? c).join();
}
