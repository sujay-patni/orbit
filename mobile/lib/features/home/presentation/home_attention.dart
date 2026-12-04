import 'package:orbit/features/home/presentation/home_card.dart';

/// One attention item with the card it came from (contract section 3).
class HomeAttentionItem {
  const HomeAttentionItem(this.cardId, this.item, this.cardRank);
  final String cardId;
  final HomeAttention item;

  /// The card's position on Home (layout order); attention-only sources rank after every card.
  final int cardRank;
}

class HomeAttentionList {
  const HomeAttentionList(this.shown, this.total);
  static const empty = HomeAttentionList([], 0);

  /// The first [HomeAttentionMerge.cap] items, most severe first.
  final List<HomeAttentionItem> shown;

  /// All items; "View all (n)" appears when it is above [shown.length].
  final int total;
  bool get isEmpty => total == 0;
}

abstract final class HomeAttentionMerge {
  /// Decision D4: three items, then "View all".
  static const cap = 3;

  /// Most severe first, then by card order, then by the owner's own order. Practice sources never
  /// contribute (the caller passes none); duplicate ids keep their first occurrence.
  static List<HomeAttentionItem> sorted(Iterable<HomeAttentionItem> items) {
    final seen = <String>{};
    final unique = [
      for (final i in items)
        if (seen.add(i.item.id)) i,
    ];
    final indexed = unique.indexed.toList()
      ..sort((a, b) {
        final s = b.$2.item.severity.compareTo(a.$2.item.severity);
        if (s != 0) return s;
        final r = a.$2.cardRank.compareTo(b.$2.cardRank);
        return r != 0 ? r : a.$1.compareTo(b.$1);
      });
    return [for (final e in indexed) e.$2];
  }

  static HomeAttentionList merge(Iterable<HomeAttentionItem> items, {int limit = cap}) {
    final all = sorted(items);
    return HomeAttentionList(all.take(limit).toList(), all.length);
  }
}
