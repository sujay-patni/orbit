/// Record trade as steps (0.6 F5, ORB-014/015): Buy or sell → what kind → platform → holding → details →
/// review. Pure Dart: the screen keeps no rules of its own. Changing an answer clears every answer after it;
/// re-choosing the same answer keeps them. Drafts go to the unchanged `InvestmentLedger.planTrade`.
library;

import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

enum TradeStep { side, kind, platform, holding, details, review }

/// Which value a mutual fund (units mode) entry starts from, besides the amount (D2).
enum FundInput { units, nav }

/// Text fields of the details step and the new-holding name.
enum TradeField { quantity, price, amount, charges, pnl, note, newName }

/// An answer the person can choose, or see disabled with the reason.
class TradeChoice<T> {
  const TradeChoice(this.value, this.label, {this.detail, this.disabledReason});
  final T value;
  final String label;
  final String? detail;
  final String? disabledReason;
  bool get enabled => disabledReason == null;
}

/// What the details step produced: a draft for the ledger, or messages keyed by field.
class TradeWizardDraft {
  const TradeWizardDraft._(this.draft, this.newInstrument, this.errors, this.recordedPaise, this.enteredPaise);
  final TradeDraft? draft;

  /// The holding first named in this flow; saved with the trade (D3).
  final Instrument? newInstrument;
  final Map<TradeField, String> errors;

  /// Mutual fund (units mode): the amount the ledger will record (units × NAV) and the amount typed.
  /// They differ when the derived value does not reproduce the amount to the paisa (D2).
  final int? recordedPaise, enteredPaise;
  bool get amountDiffers => recordedPaise != null && enteredPaise != null && recordedPaise != enteredPaise;
}

String kindLabel(AssetKind k) => switch (k) {
  AssetKind.stock => 'Stock',
  AssetKind.mf => 'Mutual fund',
  AssetKind.other => 'Other, e.g. PF',
};

String kindPlural(AssetKind k) => switch (k) {
  AssetKind.stock => 'stocks',
  AssetKind.mf => 'mutual funds',
  AssetKind.other => 'other holdings',
};

/// The platform account that holds [kind], if the platform holds it at all.
String? holdingAccountFor(Platform p, AssetKind kind) => switch (kind) {
  AssetKind.stock => p.stocksAccountId,
  AssetKind.mf => p.mfAccountId,
  AssetKind.other => p.otherAccountId,
};

class TradeWizardController {
  TradeWizardController({required this.newId, LocalDate? today}) : day = today ?? LocalDate.today();

  /// Id for a holding first named here; fixed once made so a restored draft keeps it.
  final String Function() newId;

  TradeStep step = TradeStep.side;
  TradeSide? side;
  AssetKind? kind;
  String? platformId;

  /// An existing holding, or null with [newHolding] for one named here.
  String? holdingId;
  bool newHolding = false;
  String? newHoldingId;
  HoldingMode newMode = HoldingMode.units;

  LocalDate day;
  FundInput fundInput = FundInput.nav;
  bool totalMode = false;
  String? cashAccountId;

  /// Investments rework (PLAN R.3 E, G): the money comes from, or goes to, this holding account's
  /// Unaccounted instead of a bank. No money moves for a buy; a sale writes only its profit or loss.
  String? unaccountedAccountId;

  /// The person accepted the recorded amount when units × NAV does not reproduce what they typed (D2).
  bool amountAccepted = false;

  /// Editing this recorded trade (B1): steps 1–4 are answered and locked; Back from Details closes.
  String? editTradeId;
  bool get editing => editTradeId != null;

  /// The platform selected on Investments home (B2): answers the Platform step when it holds the kind.
  String? presetPlatformId;

  /// The Platform step was answered by [presetPlatformId], so Back from Holding skips it.
  bool platformPreset = false;
  final Map<TradeField, String> text = {for (final f in TradeField.values) f: ''};

  static const total = 6;
  int get number => step.index + 1;

  // ---------------------------------------------------------------- navigation

  /// Previous step; false on the first step (the flow closes).
  bool back() {
    if (step == TradeStep.side) return false;
    if (editing && step.index <= TradeStep.details.index) return false;
    step = step == TradeStep.holding && platformPreset ? TradeStep.kind : TradeStep.values[step.index - 1];
    return true;
  }

  /// Steps an edit keeps fixed: to move a trade to another holding, delete it and record it again.
  bool locked(TradeStep s) => editing && s.index < TradeStep.details.index;

  /// Jump back to an answered step (tapping an answer row). Answers stay until one changes.
  void goTo(TradeStep target) {
    if (locked(target)) return;
    if (target == TradeStep.platform) {
      // Asked for the list: the home filter no longer answers it.
      presetPlatformId = null;
      platformPreset = false;
    }
    if (target.index < step.index) step = target;
  }

  void _clearFrom(TradeStep from) {
    if (from.index <= TradeStep.kind.index) kind = null;
    if (from.index <= TradeStep.platform.index) {
      platformId = null;
      platformPreset = false;
      unaccountedAccountId = null;
    }
    if (from.index <= TradeStep.holding.index) {
      holdingId = null;
      newHolding = false;
      newHoldingId = null;
      newMode = HoldingMode.units;
      text[TradeField.newName] = '';
    }
    if (from.index <= TradeStep.details.index) {
      for (final f in TradeField.values) {
        if (f != TradeField.newName) text[f] = '';
      }
      totalMode = false;
      cashAccountId = null;
      fundInput = FundInput.nav;
      amountAccepted = false;
    }
  }

  void chooseSide(TradeSide v) {
    if (side != v) _clearFrom(TradeStep.kind);
    side = v;
    step = TradeStep.kind;
  }

  /// With [s], a [presetPlatformId] that holds [v] (and on Sell has some to sell) answers the Platform step.
  void chooseKind(AssetKind v, [InvestmentSnapshot? s]) {
    if (kind != v) _clearFrom(TradeStep.platform);
    kind = v;
    step = TradeStep.platform;
    final preset = presetPlatformId;
    if (s != null && preset != null && platformChoices(s).any((c) => c.value == preset && c.enabled)) {
      choosePlatform(preset);
      platformPreset = true;
    }
  }

  /// Opened from an account's Unaccounted page: side, type and platform are answered by [accountId].
  bool presetUnaccounted(InvestmentSnapshot s, String accountId, TradeSide v) {
    for (final p in s.platforms) {
      final k = p.stocksAccountId == accountId
          ? AssetKind.stock
          : p.mfAccountId == accountId
          ? AssetKind.mf
          : null;
      if (k == null) continue;
      side = v;
      kind = k;
      platformId = p.id;
      presetPlatformId = p.id;
      platformPreset = true;
      unaccountedAccountId = accountId;
      step = TradeStep.holding;
      return true;
    }
    return false;
  }

  void choosePlatform(String id) {
    if (platformId != id) _clearFrom(TradeStep.holding);
    platformId = id;
    platformPreset = false;
    step = TradeStep.holding;
  }

  void chooseHolding(String id) {
    if (holdingId != id || newHolding) _clearFrom(TradeStep.details);
    holdingId = id;
    newHolding = false;
    newHoldingId = null;
    text[TradeField.newName] = '';
    step = TradeStep.details;
  }

  /// Opens the new-holding row; [confirmNewHolding] moves on once it has a name.
  void startNewHolding() {
    if (!newHolding) {
      _clearFrom(TradeStep.details);
      holdingId = null;
      newHolding = true;
      newMode = kind == AssetKind.mf
          ? HoldingMode.units
          : (kind == AssetKind.other ? HoldingMode.amount : HoldingMode.units);
    }
  }

  void setNewMode(HoldingMode m) {
    if (kind != AssetKind.mf || newMode == m) return;
    newMode = m;
    _clearFrom(TradeStep.details);
  }

  String? get newNameError => text[TradeField.newName]!.trim().isEmpty ? 'Enter a name' : null;

  bool confirmNewHolding() {
    if (!newHolding || newNameError != null) return false;
    newHoldingId ??= newId();
    step = TradeStep.details;
    return true;
  }

  void setFundInput(FundInput v) {
    if (fundInput == v) return;
    fundInput = v;
    text[TradeField.quantity] = '';
    text[TradeField.price] = '';
    amountAccepted = false;
  }

  void setText(TradeField f, String v) {
    if (f == TradeField.amount || f == TradeField.quantity || f == TradeField.price) amountAccepted = false;
    text[f] = v;
  }

  /// "Buy more" / "Sell" from a holding: steps 1–4 answered, opens on details. Back still walks to step 1.
  void prefill(InvestmentSnapshot s, String instrumentId, TradeSide initialSide) {
    final i = s.instruments.where((x) => x.id == instrumentId).firstOrNull;
    if (i == null) return;
    side = initialSide;
    kind = i.kind;
    platformId = i.platformId;
    holdingId = i.id;
    step = TradeStep.details;
  }

  static String _minorText(int minor) {
    final a = minor.abs();
    return '${minor < 0 ? '-' : ''}${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')}';
  }

  /// Edit a recorded trade (B1): steps 1–4 answered and locked, the details filled from the trade.
  /// False when it can't be edited; [InvestmentLedger.editIssue] says why.
  bool prefillEdit(InvestmentSnapshot s, OrbitData data, Trade t) {
    final i = s.instruments.where((x) => x.id == t.instrumentId).firstOrNull;
    if (i == null || InvestmentLedger.editIssue(s, t) != null) return false;
    _clearFrom(TradeStep.kind);
    editTradeId = t.id;
    presetPlatformId = null;
    side = t.side;
    kind = i.kind;
    platformId = i.platformId;
    holdingId = i.id;
    day = LocalDate.fromEpochMs(t.at);
    cashAccountId = t.cashAccountId;
    unaccountedAccountId = t.origin == TradeOrigin.unaccounted ? t.cashAccountId : null;
    totalMode = false;
    text[TradeField.charges] = t.chargesPaise == 0 ? '' : _minorText(t.chargesPaise);
    text[TradeField.note] = InvestmentLedger.editableNote(s, data, t);
    switch (i.mode) {
      case HoldingMode.units when i.kind == AssetKind.mf:
        // D2 fields: the amount plus units (or NAV), whichever reproduces the recorded units and NAV.
        text[TradeField.amount] = _minorText(t.grossPaise);
        fundInput = FundInput.units;
        text[TradeField.quantity] = t.quantity ?? '';
        final d = draft(s).draft;
        if (d?.price == null || InvestmentDecimal.canonical(d!.price!) != t.price) {
          fundInput = FundInput.nav;
          text[TradeField.quantity] = '';
          text[TradeField.price] = t.price ?? '';
        }
      case HoldingMode.units:
        text[TradeField.quantity] = t.quantity ?? '';
        text[TradeField.price] = t.price ?? '';
      case HoldingMode.amount:
        text[TradeField.amount] = _minorText(t.grossPaise);
        if (t.brokerPnlPaise != null) text[TradeField.pnl] = _minorText(t.brokerPnlPaise!);
    }
    amountAccepted = false;
    step = TradeStep.details;
    return true;
  }

  // ---------------------------------------------------------------- eligibility

  Holding? _holding(InvestmentSnapshot s, String id) => Holdings.of(s).where((h) => h.instrument.id == id).firstOrNull;

  static bool sellable(Holding h) => h.problem == null && h.open;

  /// Kinds offered. Other (PF) only when a platform holds it (D1), and never on Sell.
  List<TradeChoice<AssetKind>> kindChoices(InvestmentSnapshot s) {
    final holdings = Holdings.of(s);
    return [
      for (final k in AssetKind.values)
        if (k != AssetKind.other || (side == TradeSide.buy && s.platforms.any((p) => p.otherAccountId != null)))
          TradeChoice(
            k,
            kindLabel(k),
            disabledReason: side == TradeSide.sell && !holdings.any((h) => h.instrument.kind == k && sellable(h))
                ? 'Nothing to sell'
                : null,
          ),
    ];
  }

  /// Platforms that hold [kind]. On Sell, platforms with nothing of it to sell are disabled.
  List<TradeChoice<String>> platformChoices(InvestmentSnapshot s) {
    final k = kind;
    if (k == null) return const [];
    final holdings = Holdings.of(s);
    final list = [
      for (final p in s.platforms)
        if (holdingAccountFor(p, k) != null)
          TradeChoice(
            p.id,
            p.name,
            disabledReason:
                side == TradeSide.sell &&
                    !holdings.any((h) => h.instrument.platformId == p.id && h.instrument.kind == k && sellable(h))
                ? 'Nothing to sell'
                : null,
          ),
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return list;
  }

  /// Holdings of this kind on this platform. Buy: current first, then previously held. Sell: only sellable.
  List<Holding> holdingChoices(InvestmentSnapshot s) {
    final k = kind, p = platformId;
    if (k == null || p == null) return const [];
    final mine = Holdings.of(s, platformId: p).where((h) => h.instrument.kind == k).toList()
      ..sort((a, b) => a.instrument.name.toLowerCase().compareTo(b.instrument.name.toLowerCase()));
    if (side == TradeSide.sell) return mine.where(sellable).toList();
    return [...mine.where((h) => h.open), ...mine.where((h) => !h.open)];
  }

  /// The holding being traded: an existing one, or the one named here.
  Instrument? instrument(InvestmentSnapshot s) {
    if (newHolding) {
      final k = kind, p = platformId;
      if (k == null || p == null) return null;
      return Instrument(
        id: newHoldingId ?? 'new',
        platformId: p,
        name: text[TradeField.newName]!.trim(),
        kind: k,
        mode: k == AssetKind.stock ? HoldingMode.units : (k == AssetKind.other ? HoldingMode.amount : newMode),
      );
    }
    return s.instruments.where((i) => i.id == holdingId).firstOrNull;
  }

  /// Units held today, for the Sell helper ("You hold 40").
  /// When editing a sale, what it sold counts as held again.
  ExactDecimal? heldQuantity(InvestmentSnapshot s) {
    final held = holdingId == null ? null : _holding(s, holdingId!)?.quantity;
    final edited = editing ? s.trades.where((t) => t.id == editTradeId && !t.trashed).firstOrNull : null;
    if (edited == null || edited.side != TradeSide.sell || edited.quantity == null) return held;
    return (held ?? ExactDecimal.zero) + ExactDecimal.parse(edited.quantity!);
  }

  int? heldCostPaise(InvestmentSnapshot s) => holdingId == null ? null : _holding(s, holdingId!)?.costPaise;

  // ---------------------------------------------------------------- details

  /// Builds the draft from the details step, or says what to fix next to each field.
  TradeWizardDraft draft(InvestmentSnapshot s) {
    final i = instrument(s), sd = side;
    final errors = <TradeField, String>{};
    if (i == null || sd == null) return const TradeWizardDraft._(null, null, {}, null, null);
    final units = i.mode == HoldingMode.units;
    final selling = sd == TradeSide.sell;
    ExactDecimal? q, p;
    int? a, recorded, entered;
    String? parsedReason(ParsedDecimal d) => d is ParsedInvalid ? d.reason : null;
    if (units && i.kind == AssetKind.mf) {
      // D2: the amount, then units or NAV; the other is derived. The ledger still gets units and NAV.
      entered = rupeesToPaise(text[TradeField.amount]!);
      if (entered == null || entered <= 0) errors[TradeField.amount] = 'Enter the amount';
      final given = fundInput == FundInput.units
          ? InvestmentDecimal.parseQuantity(text[TradeField.quantity]!, wholeOnly: false)
          : InvestmentDecimal.parsePrice(text[TradeField.price]!);
      final field = fundInput == FundInput.units ? TradeField.quantity : TradeField.price;
      if (parsedReason(given) case final r?) errors[field] = r;
      if (errors.isEmpty) {
        final value = ExactDecimal.fromInt(entered!).movePointLeft(InvestmentDecimal.minorDigits);
        final g = (given as ParsedOk).value;
        if (fundInput == FundInput.units) {
          q = g;
          p = InvestmentDecimal.normalise(value.divideToScale(g, 4, Rounding.halfUp));
          if (p.signum <= 0) errors[TradeField.quantity] = 'Too many units for this amount';
        } else {
          p = g;
          q = InvestmentDecimal.normalise(value.divideToScale(g, 3, Rounding.halfUp));
          if (q.signum <= 0) errors[TradeField.price] = 'NAV is too high for this amount';
        }
        if (errors.isEmpty) {
          try {
            recorded = InvestmentDecimal.grossPaise(q, p);
          } on ArithmeticException {
            errors[TradeField.amount] = 'Amount is too large';
          }
        }
      }
    } else if (units) {
      final qq = InvestmentDecimal.parseQuantity(text[TradeField.quantity]!, wholeOnly: i.kind == AssetKind.stock);
      if (parsedReason(qq) case final r?) errors[TradeField.quantity] = r;
      final pp = InvestmentDecimal.parsePrice(text[TradeField.price]!);
      if (parsedReason(pp) case final r?) errors[TradeField.price] = r;
      if (qq is ParsedOk) q = qq.value;
      if (pp is ParsedOk) p = pp.value;
    } else {
      a = rupeesToPaise(text[TradeField.amount]!);
      if (a == null || a <= 0) errors[TradeField.amount] = 'Enter the amount';
    }
    if (selling && units && q != null) {
      final held = heldQuantity(s);
      if (held == null || q > held) {
        errors[i.kind == AssetKind.mf && fundInput == FundInput.nav ? TradeField.amount : TradeField.quantity] =
            'More than you hold (${held == null ? '0' : InvestmentDecimal.canonical(held)})';
      }
    }
    final fromUnaccounted = unaccountedAccountId != null;
    final c = fromUnaccounted || (text[TradeField.charges]!.trim().isEmpty && !totalMode)
        ? 0
        : rupeesToPaise(text[TradeField.charges]!);
    if (c == null) {
      errors[TradeField.charges] = totalMode
          ? (selling ? 'Enter the amount received' : 'Enter the amount paid')
          : 'Enter the charges';
    }
    final pnl = !units && selling ? signedRupeesToPaise(text[TradeField.pnl]!) : null;
    if (!units && selling && pnl == null) errors[TradeField.pnl] = "Enter the broker's profit or loss";
    final newInstrument = newHolding ? i : null;
    if (newHolding && newNameError != null) errors[TradeField.newName] = newNameError!;
    if (errors.isNotEmpty) return TradeWizardDraft._(null, newInstrument, errors, null, null);
    return TradeWizardDraft._(
      TradeDraft(
        instrumentId: i.id,
        side: sd,
        at: day.startOfDayEpochMs,
        quantity: q,
        price: p,
        amountPaise: a,
        charges: totalMode && !fromUnaccounted ? ChargesActualCash(c!) : ChargesAmount(c!),
        brokerPnlPaise: pnl,
        cashAccountId: unaccountedAccountId ?? cashAccountId,
        origin: fromUnaccounted ? TradeOrigin.unaccounted : TradeOrigin.manual,
        note: text[TradeField.note]!,
      ),
      newInstrument,
      const {},
      recorded,
      entered,
    );
  }

  /// The snapshot the review plans on: with the new holding added, as the repository will save it.
  /// When editing, without the trade being edited (the sell preview's lots).
  InvestmentSnapshot planningSnapshot(InvestmentSnapshot s, Instrument? newInstrument) {
    final base = editing ? s.copyWith(trades: s.trades.where((t) => t.id != editTradeId).toList()) : s;
    return newInstrument == null ? base : base.copyWith(instruments: [...base.instruments, newInstrument]);
  }

  /// The ledger's own plan for this draft (over-sell on that date, accounts, charges; for an edit, the
  /// later sales it re-plans).
  Plan? plan(InvestmentSnapshot s, OrbitData data) {
    final d = draft(s);
    if (d.draft == null) return null;
    var n = 0;
    String preview() => 'preview-${n++}';
    if (editing) return InvestmentLedger.planEditTrade(s, data, editTradeId!, d.draft!, preview, 0);
    return InvestmentLedger.planTrade(planningSnapshot(s, d.newInstrument), data, d.draft!, preview, 0);
  }

  // ---------------------------------------------------------------- saved state

  Map<String, Object?> toMap() => {
    'step': step.index,
    'side': side?.code,
    'kind': kind?.code,
    'platform': platformId,
    'holding': holdingId,
    'newHolding': newHolding,
    'newHoldingId': newHoldingId,
    'newMode': newMode.code,
    'day': day.toString(),
    'fundInput': fundInput.name,
    'totalMode': totalMode,
    'cash': cashAccountId,
    'unaccounted': unaccountedAccountId,
    'amountAccepted': amountAccepted,
    'edit': editTradeId,
    'presetPlatform': presetPlatformId,
    'platformPreset': platformPreset,
    for (final f in TradeField.values) 'text.${f.name}': text[f],
  };

  void restore(Map<String, Object?> m) {
    T? pick<T extends Enum>(List<T> values, Object? code, String Function(T) codeOf) =>
        values.where((v) => codeOf(v) == code).firstOrNull;
    step = TradeStep.values[(m['step'] as int?) ?? 0];
    side = pick(TradeSide.values, m['side'], (v) => v.code);
    kind = pick(AssetKind.values, m['kind'], (v) => v.code);
    platformId = m['platform'] as String?;
    holdingId = m['holding'] as String?;
    newHolding = (m['newHolding'] as bool?) ?? false;
    newHoldingId = m['newHoldingId'] as String?;
    newMode = pick(HoldingMode.values, m['newMode'], (v) => v.code) ?? HoldingMode.units;
    day = LocalDate.parse((m['day'] as String?) ?? day.toString());
    fundInput = pick(FundInput.values, m['fundInput'], (v) => v.name) ?? FundInput.nav;
    totalMode = (m['totalMode'] as bool?) ?? false;
    cashAccountId = m['cash'] as String?;
    unaccountedAccountId = m['unaccounted'] as String?;
    amountAccepted = (m['amountAccepted'] as bool?) ?? false;
    editTradeId = m['edit'] as String?;
    presetPlatformId = m['presetPlatform'] as String?;
    platformPreset = (m['platformPreset'] as bool?) ?? false;
    for (final f in TradeField.values) {
      text[f] = (m['text.${f.name}'] as String?) ?? '';
    }
  }
}
