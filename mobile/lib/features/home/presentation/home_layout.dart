import 'dart:convert';

import 'package:orbit/features/home/presentation/home_catalogue.dart';

/// The user's Home layout (F7 PLAN section 6): card order, hidden cards and chosen quick actions.
/// Saved as one text setting (`Settings.homeLayout`, decision D1 = B); empty text = default layout.
///
/// [cards] holds every card id the user has seen, shown or hidden, in their order. A catalogue card
/// missing from it is new since the last save and is placed at its default slot (see [resolve]).
class HomeLayout {
  const HomeLayout({this.cards = const [], this.hidden = const {}, this.actions, this.offered = const {}});

  /// The default layout: nothing saved yet.
  static const empty = HomeLayout();

  static const maxActions = 4;

  final List<String> cards;
  final Set<String> hidden;

  /// Chosen quick-action ids in order; null = the catalogue's default actions.
  final List<String>? actions;

  /// Quick actions already offered to a saved list once ([offerAction]); optional key, older builds ignore it.
  final Set<String> offered;

  bool get isDefault => cards.isEmpty && hidden.isEmpty && actions == null && offered.isEmpty;

  /// Compact JSON for the settings key; '' for the default layout.
  String encode() {
    if (isDefault) return '';
    return jsonEncode({
      'v': 1,
      'cards': cards,
      'hidden': hidden.toList()..sort(),
      'actions': ?actions,
      if (offered.isNotEmpty) 'offered': offered.toList()..sort(),
    });
  }

  /// Never throws: missing, malformed or unknown text gives the default layout.
  static HomeLayout decode(String? text) {
    if (text == null || text.isEmpty) return empty;
    try {
      final o = jsonDecode(text);
      if (o is! Map || o['v'] != 1) return empty;
      List<String>? ids(Object? v) => v is List
          ? [
              for (final e in v)
                if (e is String) e,
            ]
          : null;
      final cards = ids(o['cards']) ?? const [];
      return HomeLayout(
        cards: _unique(cards),
        hidden: (ids(o['hidden']) ?? const []).toSet(),
        actions: switch (ids(o['actions'])) {
          final a? => _unique(a).take(maxActions).toList(),
          null => null,
        },
        offered: (ids(o['offered']) ?? const []).toSet(),
      );
    } on FormatException {
      return empty;
    }
  }

  /// The cards Home draws or lists, in order, against what the catalogue has today:
  /// unknown ids are dropped; a card new since the last save goes in at its default slot,
  /// without moving the cards the user placed, and starts shown or hidden per its default.
  List<HomeCardPlacement> resolve(List<HomeCatalogueCard> catalogue) {
    final byId = {for (final c in catalogue) c.id: c};
    final order = [
      for (final id in cards)
        if (byId.containsKey(id)) id,
    ];
    final known = cards.toSet();
    final fresh = catalogue.where((c) => !known.contains(c.id)).toList()..sort((a, b) => a.slot.compareTo(b.slot));
    for (final c in fresh) {
      // After the placed card with the highest default slot below this card's; else first.
      var at = 0;
      var best = -1 << 31;
      for (var i = 0; i < order.length; i++) {
        final s = byId[order[i]]!.slot;
        if (s < c.slot && s >= best) {
          best = s;
          at = i + 1;
        }
      }
      order.insert(at, c.id);
    }
    return [
      for (final id in order)
        HomeCardPlacement(
          byId[id]!,
          shown: known.contains(id) ? !hidden.contains(id) : !byId[id]!.defaultHidden,
        ),
    ];
  }

  /// Chosen quick actions that still exist, at most [maxActions].
  List<HomeQuickActionEntry> resolveActions(List<HomeQuickActionEntry> catalogue) {
    final byId = {for (final a in catalogue) a.action.id: a};
    final chosen =
        actions ??
        [
          for (final a in catalogue)
            if (a.byDefault) a.action.id,
        ];
    return [for (final id in chosen) ?byId[id]].take(maxActions).toList();
  }

  /// Offers quick action [id] once to a saved action list (DESIGN-OVERHAUL §3.6): appended when the list
  /// lacks it and has a free slot, never past [maxActions], and recorded in [offered] either way so it is not
  /// re-added after the person removes it. Null when there is nothing to change (default list, or offered).
  HomeLayout? offerAction(String id) {
    final list = actions;
    if (list == null || offered.contains(id)) return null;
    final add = !list.contains(id) && list.length < maxActions;
    return HomeLayout(cards: cards, hidden: hidden, actions: add ? [...list, id] : list, offered: {...offered, id});
  }

  /// The layout as the user left it in Edit Home; [offered] carries over from the layout it started from.
  static HomeLayout fromPlacements(
    List<HomeCardPlacement> placements,
    List<String> actions, {
    Set<String> offered = const {},
  }) => HomeLayout(
    cards: [for (final p in placements) p.card.id],
    hidden: {
      for (final p in placements)
        if (!p.shown) p.card.id,
    },
    actions: _unique(actions).take(maxActions).toList(),
    offered: offered,
  );

  @override
  bool operator ==(Object other) => other is HomeLayout && encode() == other.encode();
  @override
  int get hashCode => encode().hashCode;
}

class HomeCardPlacement {
  const HomeCardPlacement(this.card, {required this.shown});
  final HomeCatalogueCard card;
  final bool shown;

  HomeCardPlacement withShown(bool value) => HomeCardPlacement(card, shown: value);
}

List<String> _unique(List<String> ids) {
  final seen = <String>{};
  return [
    for (final id in ids)
      if (seen.add(id)) id,
  ];
}
