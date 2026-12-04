import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show IconData;

import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/utils/dates.dart';

// Home-card types only (contracts/home-cards.md section 1, quick actions section 7; R1 rulings 22).
// Owned by R1 until F7 merges. A feature never draws on Home: it hands Home plain data, and Home
// formats and masks every amount. No screen code and no logic belong in this file.

/// One card (or, with [hasCard] false, attention items only), declared in the owner's
/// `features/<owner>/<owner>_home_card.dart`.
class HomeCardSource {
  const HomeCardSource({
    required this.id,
    required this.title,
    required this.open,
    required this.watch,
    this.hasCard = true,
    this.practice = false,
  });

  /// Stable, lower-case, never reused: 'budgets', 'goals', 'people', ...
  final String id;
  final String title;

  /// Where a tap on the card goes.
  final HomeTarget open;

  /// False = attention items only (e.g. the capture inbox).
  final bool hasCard;

  /// True only for paper trading; never mixed with real money.
  final bool practice;

  /// One shared listenable per runtime; no work until Home listens (section 4).
  final ValueListenable<HomeCardState> Function(OrbitRuntime) watch;
}

sealed class HomeCardState {
  const HomeCardState();
}

/// Still loading: Home shows "Loading…", never 0.
class HomeCardLoading extends HomeCardState {
  const HomeCardLoading();
}

class HomeCardReady extends HomeCardState {
  const HomeCardReady({
    required this.asOf,
    this.freshness,
    this.lines = const [],
    this.attention = const [],
    this.coverage,
    this.open,
  });

  /// The day the figures are for.
  final LocalDate asOf;

  /// Shown only when not "today": 'Synced 3 days ago'.
  final String? freshness;

  /// At most 3; extra lines are dropped, not squeezed.
  final List<HomeLine> lines;
  final List<HomeAttention> attention;

  /// Overrides the source destination while this ready state is shown (e.g. budget setup).
  final HomeTarget? open;

  /// 'Covers 3 of 4 accounts' when partial.
  final String? coverage;
}

/// Cannot be calculated safely. [reason] is plain words, no technical text.
class HomeCardUnavailable extends HomeCardState {
  const HomeCardUnavailable(this.reason, {this.retryable = true});
  final String reason;
  final bool retryable;
}

/// Nothing configured yet: 'Set a budget'.
class HomeCardNotSetUp extends HomeCardState {
  const HomeCardNotSetUp({required this.prompt, required this.target});
  final String prompt;
  final HomeTarget target;
}

class HomeLine {
  const HomeLine({required this.label, this.value, this.note, this.tone = HomeTone.normal});

  /// Never contains a figure: amounts go in [value] so "Hide amounts" can mask them.
  final String label;
  final HomeValue? value;
  final String? note;
  final HomeTone tone;
}

/// Home formats and masks these; owners never pre-format.
sealed class HomeValue {
  const HomeValue();
}

class HomeAmount extends HomeValue {
  const HomeAmount({required this.minor, required this.currency});

  /// Minor units.
  final int minor;
  final String currency;
}

/// Two amounts in one currency, shown as "used of limit" without encoding money in text.
class HomeAmountRatio extends HomeValue {
  const HomeAmountRatio({required this.minor, required this.ofMinor, required this.currency});
  final int minor, ofMinor;
  final String currency;
}

class HomePercent extends HomeValue {
  const HomePercent(this.percent);
  final int percent;
}

/// Not masked.
class HomeCount extends HomeValue {
  const HomeCount(this.count);
  final int count;
}

enum HomeTone { normal, good, bad }

class HomeAttention {
  const HomeAttention({
    required this.id,
    required this.text,
    required this.severity,
    required this.target,
    this.amount,
  });

  /// `<card id>.<what>`, e.g. 'budgets.over.food'; stable across refreshes.
  final String id;

  /// 'Food budget is over by {amount}': {amount} is filled or masked by Home.
  final String text;
  final HomeAmount? amount;

  /// 1 info · 2 act soon · 3 money is wrong or at risk.
  final int severity;

  /// The place to fix it.
  final HomeTarget target;
}

/// Home calls the matching navigator method; nothing else.
sealed class HomeTarget {
  const HomeTarget();
}

/// nav.push('goals')
class PushRoute extends HomeTarget {
  const PushRoute(this.route);
  final String route;
}

/// nav.openMoney('stats')
class MoneyPage extends HomeTarget {
  const MoneyPage(this.page);
  final String page;
}

/// nav.openTab('investments')
class OpenTab extends HomeTarget {
  const OpenTab(this.tab);
  final String tab;
}

/// A quick-action button (section 7): only opens a screen the owner already has, never saves.
/// [id] is what the user's saved choice stores ('capture.review', 'trading.new', 'people.split',
/// 'goals.reserve'); an id Home no longer knows is dropped.
class HomeQuickAction {
  const HomeQuickAction({required this.id, required this.label, required this.icon, required this.target});
  final String id;
  final String label;
  final IconData icon;
  final HomeTarget target;
}
