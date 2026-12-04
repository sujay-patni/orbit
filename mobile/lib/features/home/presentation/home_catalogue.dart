import 'package:flutter/material.dart' show Icons, WidgetBuilder;
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/features/budgets/budgets.dart' show BudgetsHomeCard;
import 'package:orbit/features/capture/capture.dart' show CaptureHomeCard;
import 'package:orbit/features/goals/goals.dart' show GoalsHomeCard;
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/onboarding/onboarding.dart' show SetupChecklistCard;
import 'package:orbit/features/review/review.dart' show ReviewHomeCard;
import 'package:orbit/features/shared_money/shared_money.dart' show PeopleHomeCard;

// The record of every Home card and quick action (contract home-cards.md sections 2 and 7; R1 rulings 19).
// One line per card / action, added by whichever of F7 and the owner merges later; R1 checks it at merge.
// A card or action whose feature is not merged is simply absent from these lists, never an empty box.

/// A card Home can show. [source] is the owner's data; null only for F7's own Shortcuts card.
class HomeCatalogueCard {
  const HomeCatalogueCard({
    required this.id,
    required this.title,
    required this.slot,
    this.source,
    this.defaultHidden = false,
    this.module,
    this.view,
    this.onlyWhenReady = false,
  });

  HomeCatalogueCard.of(
    HomeCardSource this.source, {
    required this.slot,
    this.defaultHidden = false,
    this.module,
    this.onlyWhenReady = false,
  }) : id = source.id,
       title = source.practice ? 'Practice · not real money' : source.title,
       view = null;

  final String id;
  final String title;

  /// Default position, allocated by R1: capture 3 (DESIGN-OVERHAUL §3.6), budgets 10, goals 20, people 30, investments 40, trading 50,
  /// practice 60, monthly-review 70; Shortcuts 900 (always last by default).
  final int slot;
  final bool defaultHidden;
  final HomeCardSource? source;

  /// The optional module this card belongs to (F8): hidden while that module is off.
  final OrbitModule? module;

  /// A card that draws itself and hides itself when it has nothing to say (F8's setup checklist).
  final WidgetBuilder? view;

  /// Draw nothing while the source is loading or not set up (Capture while it is off): no card, no nag.
  final bool onlyWhenReady;
}

class HomeQuickActionEntry {
  const HomeQuickActionEntry(this.action, {this.byDefault = false, this.requiresReadySource, this.offerOnce = false});
  final HomeQuickAction action;

  /// The optional module the action opens, from its route (F8); null for the always-on core.
  OrbitModule? get module => switch (action.target) {
    PushRoute(:final route) => moduleForRoute(route),
    _ => null,
  };

  /// In the row when the user has not chosen (decision D5 = A: Income, Transfer).
  final bool byDefault;
  final HomeCardSource? requiresReadySource;

  /// Added once to a saved action list with a free slot when [requiresReadySource] is ready
  /// (DESIGN-OVERHAUL §3.6); never re-added after the person removes it (`HomeLayout.offered`).
  final bool offerOnce;
}

abstract final class HomeCatalogue {
  static const shortcutsId = 'shortcuts';

  /// Cards, in no particular order (Home orders them by the layout and [HomeCatalogueCard.slot]).
  static final List<HomeCatalogueCard> cards = [
    const HomeCatalogueCard(id: shortcutsId, title: 'Shortcuts', slot: 900),
    HomeCatalogueCard(
      id: SetupChecklistCard.id,
      title: 'Get started',
      slot: 5,
      view: (_) => const SetupChecklistCard(),
    ), // F8
    // Owners' cards, one line each, as they merge, e.g.:
    HomeCatalogueCard.of(CaptureHomeCard.source, slot: 3, module: OrbitModule.capture, onlyWhenReady: true), // F7
    HomeCatalogueCard.of(BudgetsHomeCard.source, slot: 10),
    HomeCatalogueCard.of(GoalsHomeCard.source, slot: 20),
    HomeCatalogueCard.of(PeopleHomeCard.source, slot: 30, module: OrbitModule.shared), // F5
    HomeCatalogueCard.of(
      ReviewHomeCard.source,
      slot: 70,
    ), // F4 monthly review (found missing in the 18 Nov phone session)
    // HomeCatalogueCard.of(tradingHomeCard, slot: 50, defaultHidden: true),
  ];

  /// Sources that supply attention items without a card (`hasCard: false`). Capture has a card since
  /// DESIGN-OVERHAUL §3.6; its attention lines come with the card (shown or hidden, decision D8).
  static final List<HomeCardSource> attentionOnly = [];

  static final List<HomeQuickActionEntry> actions = [
    const HomeQuickActionEntry(
      HomeQuickAction(
        id: 'money.income',
        label: 'Income',
        icon: Icons.south_west,
        target: PushRoute('edit/new?type=income'),
      ),
      byDefault: true,
    ),
    const HomeQuickActionEntry(
      HomeQuickAction(
        id: 'money.transfer',
        label: 'Transfer',
        icon: Icons.swap_horiz,
        target: PushRoute('edit/new?type=transfer'),
      ),
      byDefault: true,
    ),
    // Owners' actions as they merge (R1 record, 12 Nov):
    HomeQuickActionEntry(
      const HomeQuickAction(
        id: 'capture.review',
        label: 'Review captures',
        icon: Icons.move_to_inbox_outlined,
        target: PushRoute('capture'),
      ),
      byDefault: true,
      requiresReadySource: CaptureHomeCard.source,
      offerOnce: true,
    ),
    // F2 trading.new 'Record a trade' Icons.candlestick_chart PushRoute('trading/new')
    // F5 people.split 'Split a bill' Icons.call_split PushRoute('people/add/split/ask')
    const HomeQuickActionEntry(
      HomeQuickAction(
        id: 'goals.reserve',
        label: 'Reserve for a goal',
        icon: Icons.savings_outlined,
        target: PushRoute('goals'),
      ),
    ), // F6
  ];
}
