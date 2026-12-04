import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/core/utils/india_market.dart';
import 'package:orbit/features/investments/domain/amount_pool.dart';
import 'package:orbit/features/investments/domain/fifo.dart';
import 'package:orbit/features/investments/domain/holdings.dart' show isWriteOff;
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/ipo.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/sip.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

export 'package:orbit/features/investments/domain/holdings.dart' show isWriteOff;

/// Checks investment records against the ledger and plans whole-trade changes.
/// Callers write the planned rows in one transaction.
abstract final class InvestmentLedger {
  static const currency = IndiaMarket.currency;

  /// Ledger entries that belong to a live trade or an IPO application.
  static Set<String> ownedTxIds(InvestmentSnapshot s) => {
    for (final t in s.trades.where((t) => !t.trashed))
      for (final l in t.legs) l.txId,
    ..._ipoTxIds(s),
  };

  static List<String> _ipoTxIds(InvestmentSnapshot s) => [
    for (final a in s.ipos)
      for (final e in a.events) ...[?e.txId, ?e.pnlTxId],
  ];

  /// Trades that share a recorded entry with [tradeId] (directly or through each other), itself included.
  static List<Trade> sharingGroup(InvestmentSnapshot s, String tradeId, {required bool trashed}) {
    final pool = s.trades.where((t) => t.trashed == trashed).toList();
    final start = pool.where((t) => t.id == tradeId).firstOrNull;
    if (start == null) return const [];
    final found = <String, Trade>{};
    final queue = [start];
    while (queue.isNotEmpty) {
      final t = queue.removeAt(0);
      if (found.containsKey(t.id)) continue;
      found[t.id] = t;
      final ids = {for (final l in t.legs) l.txId};
      queue.addAll(pool.where((o) => !found.containsKey(o.id) && o.legs.any((l) => ids.contains(l.txId))));
    }
    return found.values.toList();
  }

  static Set<String> trashedLegIds(InvestmentSnapshot s) => {
    for (final t in s.trades.where((t) => t.trashed))
      for (final l in t.legs) l.txId,
  };

  static String? investmentAccountId(InvestmentSnapshot s, Instrument instrument) {
    final p = s.platforms.where((p) => p.id == instrument.platformId).firstOrNull;
    if (p == null) return null;
    return switch (instrument.kind) {
      AssetKind.stock => p.stocksAccountId,
      AssetKind.mf => p.mfAccountId,
      AssetKind.other => p.otherAccountId,
    };
  }

  /// A buy with no outside money: the trade's cash account is the holding account itself (e.g. PF).
  static bool _isContribution(Trade t, String investAccount) =>
      t.side == TradeSide.buy && t.cashAccountId == investAccount && t.origin != TradeOrigin.unaccounted;

  /// Entries of a trade funded from or received into the holding account's Unaccounted (no money moves).
  static List<Leg>? _unaccountedLegs(Trade t, String investAccount, int? saleCost) {
    if (t.chargesPaise != 0) return null;
    if (t.side == TradeSide.buy) return const [];
    if (saleCost == null) return null;
    final pnl = t.grossPaise - saleCost;
    return [
      if (pnl > 0) Leg(PostingRole.realisedGain, TxType.income, investAccount, amountPaise: pnl),
      if (pnl < 0) Leg(PostingRole.realisedLoss, TxType.expense, investAccount, amountPaise: -pnl),
    ];
  }

  static bool _sameDay(int x, int y) => LocalDate.fromEpochMs(x) == LocalDate.fromEpochMs(y);

  // ---------------- Validation ----------------

  /// Every problem found; empty means the records and ledger agree.
  static List<String> validate(InvestmentSnapshot s, OrbitData data) {
    final issues = <String>[];
    void dupes(List<String> ids, String what) {
      if (ids.length != ids.toSet().length) issues.add('Duplicate $what');
    }

    dupes(s.platforms.map((p) => p.id).toList(), 'platform');
    dupes(s.instruments.map((i) => i.id).toList(), 'instrument');
    dupes(s.trades.map((t) => t.id).toList(), 'trade');

    final accounts = {for (final a in data.accounts) a.id: a};
    final categories = {for (final c in data.categories) c.id};
    for (final p in s.platforms) {
      for (final a in p.accountIds) {
        if (accounts[a]?.currency != currency) issues.add('Platform ${p.id}: account $a is missing or not $currency');
      }
      for (final c in p.categoryIds) {
        if (!categories.contains(c)) issues.add('Platform ${p.id}: category $c is missing');
      }
      if (p.accountIds.length != p.accountIds.toSet().length) {
        issues.add('Platform ${p.id}: the same account is mapped twice');
      }
      if (p.stocksAccountId == null && p.mfAccountId == null && p.otherAccountId == null) {
        issues.add('Platform ${p.id}: needs a shares, funds or other holdings account');
      }
      if (p.fundingAccountId == null &&
          (p.stocksAccountId != null || p.mfAccountId != null || p.ipoAccountId != null)) {
        issues.add('Platform ${p.id}: choose the account that pays for buys');
      }
    }
    final platforms = {for (final p in s.platforms) p.id: p};
    for (final i in s.instruments) {
      final p = platforms[i.platformId];
      if (p == null) {
        issues.add('Instrument ${i.id}: platform missing');
        continue;
      }
      if (i.kind == AssetKind.mf && p.mfAccountId == null) {
        issues.add('Instrument ${i.id}: platform has no mutual fund account');
      }
      if (i.kind == AssetKind.stock && p.stocksAccountId == null) {
        issues.add('Instrument ${i.id}: platform has no shares account');
      }
      if (i.kind == AssetKind.other && p.otherAccountId == null) {
        issues.add('Instrument ${i.id}: platform has no other holdings account');
      }
      if (i.kind == AssetKind.stock && i.mode != HoldingMode.units) {
        issues.add('Instrument ${i.id}: shares must be held in units');
      }
      if (i.kind == AssetKind.other && i.mode != HoldingMode.amount) {
        issues.add('Instrument ${i.id}: other holdings are amount only');
      }
    }

    final instruments = {for (final i in s.instruments) i.id: i};
    final txs = {for (final t in data.txs) t.id: t};
    final linked = <String, List<(Trade, LegLink)>>{};
    final live = s.trades.where((t) => !t.trashed).toList();
    for (final t in s.trades) {
      final i = instruments[t.instrumentId];
      if (i == null) {
        issues.add('Trade ${t.id}: instrument missing');
        continue;
      }
      final shape = _shapeIssue(t, i);
      if (shape != null) issues.add('Trade ${t.id}: $shape');
      if (t.legs.map((l) => l.role).toSet().length != t.legs.length) issues.add('Trade ${t.id}: a role appears twice');
      if (t.legs.map((l) => l.txId).toSet().length != t.legs.length) {
        issues.add('Trade ${t.id}: an entry appears twice');
      }
      if (t.legs.any((l) => l.allocatedPaise != null) && t.origin != TradeOrigin.converted) {
        issues.add('Trade ${t.id}: only converted trades can share an entry');
      }
      if (t.legs.any((l) => (l.allocatedPaise ?? 1) <= 0)) {
        issues.add("Trade ${t.id}: a shared entry's part must be more than zero");
      }
      if (!t.trashed) {
        if (accounts[t.cashAccountId]?.currency != currency) {
          issues.add('Trade ${t.id}: cash account missing or not $currency');
        }
        for (final l in t.legs) {
          linked.putIfAbsent(l.txId, () => []).add((t, l));
        }
      }
    }
    // One entry may back several converted trades only with explicit parts that add up to the whole entry.
    for (final MapEntry(key: txId, value: links) in linked.entries) {
      if (!links.any((l) => l.$2.allocatedPaise != null)) {
        if (links.length > 1) {
          for (var k = 0; k + 1 < links.length; k++) {
            issues.add('Entry $txId belongs to trades ${links[k].$1.id} and ${links[k + 1].$1.id}');
          }
        }
        continue;
      }
      if (links.any((l) => l.$2.allocatedPaise == null)) {
        issues.add('Entry $txId: every trade sharing it needs its part');
        continue;
      }
      if (links.map((l) => l.$2.role).toSet().length != 1) issues.add('Entry $txId: shared with different roles');
      final tx = txs[txId];
      final total = links.fold(0, (sum, l) => addExact(sum, l.$2.allocatedPaise!));
      if (tx != null && total != tx.amount) issues.add("Entry $txId: the trades' parts don't add up to the entry");
    }
    final ipoIds = _ipoTxIds(s);
    if (ipoIds.length != ipoIds.toSet().length) issues.add('An IPO entry is used twice');
    for (final id in ipoIds.where(linked.containsKey)) {
      issues.add('Entry $id belongs to an IPO and a trade');
    }
    issues.addAll(_sipIssues(s));
    for (final c in s.conversions) {
      if (c.tradeIds.any((id) => !s.trades.any((t) => t.id == id && t.origin == TradeOrigin.converted))) {
        issues.add('Conversion ${c.id}: trade missing');
      }
    }
    if (s.trades.any(
      (t) => t.origin == TradeOrigin.converted && !s.conversions.any((c) => c.tradeIds.contains(t.id)),
    )) {
      issues.add('Converted trade outside a conversion');
    }
    issues.addAll(_ipoIssues(s, data));
    if (issues.isNotEmpty) return issues;

    // Replay every instrument, then check each live trade's entries match what it should post.
    for (final MapEntry(key: instrumentId, value: trades) in groupByOrdered(live, (t) => t.instrumentId).entries) {
      final i = instruments[instrumentId]!;
      final Map<String, int> costs;
      switch (_replay(i, trades)) {
        case _ReplayedOk(:final saleCosts):
          costs = saleCosts;
        case _ReplayedFailed(:final reason):
          issues.add(reason);
          continue;
      }
      final investAccount = investmentAccountId(s, i);
      if (investAccount == null) continue;
      for (final t in trades) {
        if (t.origin == TradeOrigin.unaccounted && t.cashAccountId != investAccount) {
          issues.add("Trade ${t.id}: Unaccounted belongs to the holding's own account");
          continue;
        }
        if (_isContribution(t, investAccount) && i.mode != HoldingMode.amount) {
          issues.add('Trade ${t.id}: contributions are for amount-only holdings');
          continue;
        }
        final converted = t.origin == TradeOrigin.converted;
        final expected = converted ? _convertedLegs(t, investAccount) : _expectedLegs(t, investAccount, costs[t.id]);
        if (expected == null) {
          issues.add("Trade ${t.id}: amounts don't add up");
          continue;
        }
        final byRole = {for (final l in t.legs) l.role: l};
        final expectedRoles = expected.map((e) => e.role).toSet();
        if (byRole.length != expectedRoles.length || !expectedRoles.containsAll(byRole.keys)) {
          issues.add("Trade ${t.id}: entries don't match the trade");
          continue;
        }
        for (final e in expected) {
          final link = byRole[e.role]!;
          final tx = txs[link.txId];
          final ok = converted && (e.role == PostingRole.realisedGain || e.role == PostingRole.realisedLoss)
              ? tx != null && _convertedPnlMatches(tx, link, investAccount, t)
              : tx != null && _matches(tx, link, e, t.at, converted);
          if (!ok) issues.add('Trade ${t.id}: entry for ${e.role.code} is missing or changed');
        }
      }
    }
    return issues;
  }

  static bool _validDate(String s) {
    try {
      LocalDate.parse(s);
      return true;
    } on FormatException {
      return false;
    }
  }

  static List<String> _sipIssues(InvestmentSnapshot s) {
    final issues = <String>[];
    final instruments = {for (final i in s.instruments) i.id: i};
    final sips = {for (final p in s.sips) p.id: p};
    if (sips.length != s.sips.length) issues.add('Duplicate SIP');
    for (final p in s.sips) {
      final i = instruments[p.instrumentId];
      if (i == null || i.kind != AssetKind.mf || i.mode != HoldingMode.amount) {
        issues.add('SIP ${p.id}: needs an amount-only mutual fund');
      }
      if (p.amountPaise <= 0) issues.add('SIP ${p.id}: amount must be more than zero');
      final start = _validDate(p.start) ? LocalDate.parse(p.start) : null;
      LocalDate? end;
      if (p.end != null) {
        if (_validDate(p.end!)) {
          end = LocalDate.parse(p.end!);
        } else {
          issues.add('SIP ${p.id}: invalid end');
        }
      }
      if (start == null) issues.add('SIP ${p.id}: invalid start');
      if (start != null && end != null && end.isBefore(start)) issues.add('SIP ${p.id}: ends before it starts');
      if (p.skipped.any((d) => !_validDate(d))) issues.add('SIP ${p.id}: invalid skipped date');
    }
    final keys = <String>{};
    for (final t in s.trades) {
      if ((t.sipScheduleId == null) != (t.sipDate == null)) {
        issues.add('Trade ${t.id}: incomplete SIP link');
        continue;
      }
      if (t.sipScheduleId == null) {
        if (!t.confirmed) issues.add('Trade ${t.id}: only SIP instalments can be unconfirmed');
        continue;
      }
      final p = sips[t.sipScheduleId];
      if (p == null) {
        issues.add('Trade ${t.id}: SIP missing');
        continue;
      }
      if (t.origin != TradeOrigin.sip || t.side != TradeSide.buy || t.instrumentId != p.instrumentId) {
        issues.add("Trade ${t.id}: doesn't match its SIP");
      }
      if (!keys.add(Sip.key(p.id, LocalDate.parse(t.sipDate!)))) {
        issues.add('SIP ${p.id}: instalment ${t.sipDate} recorded twice');
      }
      if (p.skipped.contains(t.sipDate)) {
        issues.add('SIP ${p.id}: instalment ${t.sipDate} is both recorded and skipped');
      }
    }
    return issues;
  }

  static List<String> _ipoIssues(InvestmentSnapshot s, OrbitData data) {
    final issues = <String>[];
    final txs = {for (final t in data.txs) t.id: t};
    final trades = {for (final t in s.trades) t.id: t};
    if (s.ipos.map((a) => a.id).toSet().length != s.ipos.length) issues.add('Duplicate IPO');
    for (final a in s.ipos) {
      final i = s.instruments.where((i) => i.id == a.instrumentId).firstOrNull;
      final p = i == null ? null : s.platforms.where((pl) => pl.id == i.platformId).firstOrNull;
      final ipoAccount = p?.ipoAccountId;
      if (i == null || i.kind != AssetKind.stock || ipoAccount == null) {
        issues.add('IPO ${a.id}: needs shares on a platform with an IPO account');
        continue;
      }
      if (data.accounts.where((x) => x.id == a.fundingAccountId).firstOrNull?.currency != currency) {
        issues.add('IPO ${a.id}: funding account missing or not $currency');
      }
      if (a.events.firstOrNull?.kind != IpoEventKind.apply) issues.add('IPO ${a.id}: must start with the application');
      final events = <IpoStep>[];
      ExactDecimal? shares(String? q) {
        if (q == null) return null;
        final parsed = InvestmentDecimal.parseQuantity(q, wholeOnly: true);
        if (parsed is! ParsedOk) return null;
        return InvestmentDecimal.canonical(parsed.value) == q ? parsed.value : null;
      }

      for (final e in a.events) {
        switch (e.kind) {
          case IpoEventKind.apply || IpoEventKind.refund:
            final kindName = e.kind.code.toLowerCase();
            if (e.tradeId != null || e.pnlTxId != null || e.quantity != null) {
              issues.add('IPO ${a.id}: $kindName has unexpected details');
            }
            final tx = e.txId == null ? null : txs[e.txId];
            final (from, to) = e.kind == IpoEventKind.apply
                ? (a.fundingAccountId, ipoAccount)
                : (ipoAccount, a.fundingAccountId);
            if (tx == null ||
                tx.type != TxType.transfer ||
                tx.accountId != from ||
                tx.toAccountId != to ||
                tx.amount != e.amountPaise ||
                (tx.toAmount != null && tx.toAmount != e.amountPaise) ||
                tx.date != e.at ||
                tx.currency != null) {
              issues.add('IPO ${a.id}: $kindName entry is missing or changed');
            }
            events.add(
              e.kind == IpoEventKind.apply
                  ? IpoApply(e.at, e.seq, e.amountPaise)
                  : IpoRefund(e.at, e.seq, e.amountPaise),
            );
          case IpoEventKind.allot:
            if (e.tradeId == null) {
              // Shares kept in the IPO account: no entry moves them.
              final q = shares(e.quantity);
              if (q == null || e.txId != null || e.pnlTxId != null) {
                issues.add('IPO ${a.id}: allotment kept in the IPO account needs its shares');
              } else {
                events.add(IpoAllotHeld(e.at, e.seq, q, e.amountPaise));
              }
            } else {
              final t = trades[e.tradeId];
              if (t == null ||
                  t.trashed ||
                  t.ipoId != a.id ||
                  t.side != TradeSide.buy ||
                  t.cashAccountId != ipoAccount ||
                  e.quantity != null ||
                  t.instrumentId != a.instrumentId ||
                  t.grossPaise != e.amountPaise ||
                  t.chargesPaise != 0 ||
                  t.at != e.at) {
                issues.add('IPO ${a.id}: allotment trade is missing or changed');
              } else {
                events.add(IpoAllot(e.at, e.seq, ExactDecimal.parse(t.quantity!), e.amountPaise));
              }
            }
          case IpoEventKind.sell:
            final tx = e.txId == null ? null : txs[e.txId];
            final q = shares(e.quantity);
            if (tx == null ||
                q == null ||
                e.tradeId != null ||
                tx.type != TxType.transfer ||
                tx.accountId != ipoAccount ||
                tx.toAccountId == null ||
                tx.toAccountId == ipoAccount ||
                data.accounts.where((x) => x.id == tx.toAccountId).firstOrNull?.currency != currency ||
                (tx.toAmount != null && tx.toAmount != tx.amount) ||
                tx.date != e.at ||
                tx.currency != null ||
                tx.splitId != null) {
              issues.add('IPO ${a.id}: sale entry is missing or changed');
              continue;
            }
            int? pnl;
            if (e.pnlTxId != null) {
              final p = txs[e.pnlTxId];
              if (p != null &&
                  p.accountId == ipoAccount &&
                  p.currency == null &&
                  p.splitId == null &&
                  _sameDay(p.date, e.at)) {
                pnl = switch (p.type) {
                  TxType.income => p.amount,
                  TxType.expense => -p.amount,
                  _ => null,
                };
              }
            }
            // The sale money minus its recorded profit (plus its loss) is the allotment cost sold.
            if (e.pnlTxId != null && pnl == null) {
              issues.add('IPO ${a.id}: sale profit or loss entry is missing or changed');
            } else if (tx.amount - (pnl ?? 0) != e.amountPaise) {
              issues.add("IPO ${a.id}: sale and its profit or loss don't match the cost sold");
            } else {
              events.add(IpoSell(e.at, e.seq, q, e.amountPaise));
            }
          case IpoEventKind.adjust:
            final tx = e.txId == null ? null : txs[e.txId];
            if (tx == null ||
                e.tradeId != null ||
                e.pnlTxId != null ||
                e.quantity != null ||
                tx.type != TxType.expense ||
                tx.accountId != ipoAccount ||
                tx.amount != e.amountPaise ||
                tx.date != e.at ||
                tx.currency != null ||
                tx.splitId != null) {
              issues.add('IPO ${a.id}: adjustment entry is missing or changed');
            } else {
              events.add(IpoAdjust(e.at, e.seq, e.amountPaise));
            }
        }
      }
      switch (Ipo.replay(events)) {
        case IpoReplayInvalid(:final reason):
          issues.add('IPO ${a.id}: $reason');
        case IpoReplayOk(:final state):
          if (a.closed && !state.canClose) issues.add('IPO ${a.id}: closed with money still outstanding');
      }
    }
    for (final t in s.trades) {
      if (t.ipoId != null && !s.ipos.any((a) => a.id == t.ipoId && a.events.any((e) => e.tradeId == t.id))) {
        issues.add('Trade ${t.id}: IPO link missing');
      }
    }
    return issues;
  }

  static String? _shapeIssue(Trade t, Instrument i) {
    if (t.grossPaise <= 0) return 'amount must be more than zero';
    if (t.chargesPaise < 0) return 'charges cannot be negative';
    if (t.origin == TradeOrigin.unaccounted && t.chargesPaise != 0) return 'Unaccounted trades have no charges';
    final converted = t.origin == TradeOrigin.converted;
    if (!converted && (t.brokerGrossPaise != null || t.brokerChargesPaise != null || t.brokerNetPnlPaise != null)) {
      return 'broker figures are only for converted trades';
    }
    if ((t.brokerGrossPaise ?? 1) <= 0) return 'broker amount must be more than zero';
    if ((t.brokerChargesPaise ?? 0) < 0) return 'broker charges cannot be negative';
    if (t.legs.any((l) => l.role == PostingRole.writeOff)) {
      if (!converted || t.side != TradeSide.sell) return 'only a converted sale can be written off';
      if (i.mode == HoldingMode.units && t.brokerPnlPaise != null) return 'a write-off has no separate profit or loss';
    }
    switch (i.mode) {
      case HoldingMode.units:
        final q = t.quantity == null
            ? null
            : InvestmentDecimal.parseQuantity(t.quantity!, wholeOnly: i.kind == AssetKind.stock);
        final p = t.price == null ? null : InvestmentDecimal.parsePrice(t.price!);
        if (q is! ParsedOk) return 'quantity missing or invalid';
        if (p is! ParsedOk) return 'price missing or invalid';
        if (InvestmentDecimal.canonical(q.value) != t.quantity || InvestmentDecimal.canonical(p.value) != t.price) {
          return 'quantity or price not stored canonically';
        }
        if (t.brokerPnlPaise != null && !(t.origin == TradeOrigin.converted && t.side == TradeSide.sell)) {
          return 'broker P/L is only for amount-mode funds';
        }
        if (t.origin == TradeOrigin.converted && t.chargesPaise != 0) {
          return 'converted trades keep their charges as separate entries';
        }
        return null;
      case HoldingMode.amount:
        if (t.quantity != null || t.price != null) return 'amount-mode trades have no quantity or price';
        if (t.side == TradeSide.sell && t.brokerPnlPaise == null) return "amount-mode sale needs the broker's P/L";
        if (t.side == TradeSide.buy && t.brokerPnlPaise != null) return 'a purchase has no P/L';
        return null;
    }
  }

  static _Replayed _replay(Instrument i, List<Trade> trades) {
    switch (i.mode) {
      case HoldingMode.units:
        final events = <FifoEvent>[
          for (final t in trades)
            t.side == TradeSide.buy
                ? FifoBuy(t.id, t.at, t.seq, ExactDecimal.parse(t.quantity!), t.grossPaise, t.chargesPaise)
                : FifoSell(t.id, t.at, t.seq, ExactDecimal.parse(t.quantity!)),
        ];
        return switch (Fifo.replay(events)) {
          FifoOk(:final sales) => _ReplayedOk({for (final s in sales) s.sellTradeId: s.costPaise}),
          FifoOversold(:final sellTradeId, :final requested, :final available) => _ReplayedFailed(
            'Sale $sellTradeId sells ${requested.toPlainString()} of ${i.name} but only ${available.toPlainString()} was held then',
            sellTradeId,
          ),
          FifoInvalid(:final reason) => _ReplayedFailed('${i.name}: $reason'),
        };
      case HoldingMode.amount:
        final events = <PoolEvent>[
          for (final t in trades)
            t.side == TradeSide.buy
                ? PoolPurchase(t.id, t.at, t.seq, t.grossPaise)
                : PoolRedemption(t.id, t.at, t.seq, t.grossPaise, t.brokerPnlPaise!),
        ];
        return switch (AmountPool.replay(events)) {
          PoolOk(:final disposed) => _ReplayedOk(disposed),
          PoolInvalid(:final tradeId, :final reason) => _ReplayedFailed('Sale $tradeId of ${i.name}: $reason', tradeId),
        };
    }
  }

  /// Converted history keeps the user's recorded entries exactly: the transfer for its recorded amount and,
  /// for a sale, the profit/loss entry recorded that day (if linked). Charges stay separate expenses.
  static List<Leg> _convertedLegs(Trade t, String investAccount) {
    if (_isContribution(t, investAccount)) {
      return [Leg(PostingRole.contribution, TxType.income, investAccount, amountPaise: t.grossPaise)];
    }
    if (t.side == TradeSide.buy) {
      return [
        Leg(
          PostingRole.purchase,
          TxType.transfer,
          t.cashAccountId,
          toAccountId: investAccount,
          amountPaise: t.grossPaise,
        ),
      ];
    }
    if (isWriteOff(t)) return [Leg(PostingRole.writeOff, TxType.expense, investAccount, amountPaise: t.grossPaise)];
    final pnl = t.brokerPnlPaise;
    return [
      Leg(PostingRole.sale, TxType.transfer, investAccount, toAccountId: t.cashAccountId, amountPaise: t.grossPaise),
      if (pnl != null && pnl > 0 && t.legs.any((l) => l.role == PostingRole.realisedGain))
        Leg(PostingRole.realisedGain, TxType.income, investAccount, amountPaise: pnl),
      if (pnl != null && pnl < 0 && t.legs.any((l) => l.role == PostingRole.realisedLoss))
        Leg(PostingRole.realisedLoss, TxType.expense, investAccount, amountPaise: -pnl),
    ];
  }

  static List<Leg>? _expectedLegs(Trade t, String investAccount, int? saleCost) {
    if (t.origin == TradeOrigin.unaccounted) return _unaccountedLegs(t, investAccount, saleCost);
    if (_isContribution(t, investAccount)) {
      return t.chargesPaise != 0
          ? null
          : [Leg(PostingRole.contribution, TxType.income, investAccount, amountPaise: t.grossPaise)];
    }
    final PostingResult r;
    if (t.side == TradeSide.buy) {
      r = Posting.buy(t.cashAccountId, investAccount, t.grossPaise, ChargesAmount(t.chargesPaise));
    } else {
      if (saleCost == null) return null;
      r = Posting.sell(investAccount, t.cashAccountId, t.grossPaise, saleCost, ChargesAmount(t.chargesPaise));
    }
    return r is PostingOk ? r.legs : null;
  }

  /// A converted sale keeps the P/L entry the user recorded that day as-is. It must move the shares
  /// account by exactly the recorded P/L.
  static bool _convertedPnlMatches(Tx tx, LegLink link, String investAccount, Trade t) {
    final amount = link.allocatedPaise ?? tx.amount;
    final int effect;
    switch (tx.type) {
      case TxType.income:
        effect = amount;
      case TxType.expense:
        effect = -amount;
      default:
        return false;
    }
    return tx.accountId == investAccount &&
        tx.currency == null &&
        effect == t.brokerPnlPaise &&
        _sameDay(tx.date, t.at) &&
        tx.splitId == null;
  }

  /// [link]'s part of the entry must be the leg; converted entries may come from a repeat rule.
  static bool _matches(Tx tx, LegLink link, Leg leg, int at, bool converted) =>
      tx.type == leg.type &&
      tx.accountId == leg.accountId &&
      tx.toAccountId == leg.toAccountId &&
      (link.allocatedPaise ?? tx.amount) == leg.amountPaise &&
      (tx.toAmount == null || tx.toAmount == tx.amount) &&
      tx.currency == null &&
      tx.date == at &&
      tx.splitId == null &&
      (converted || tx.recurringId == null);

  // ---------------- Planning ----------------

  /// [link] updates other records that point at the new trade (an IPO allotment) before validation.
  static Plan planTrade(
    InvestmentSnapshot s,
    OrbitData data,
    TradeDraft d,
    String Function() newId,
    int now, {
    InvestmentSnapshot Function(InvestmentSnapshot, Trade)? link,
  }) {
    final i = s.instruments.where((x) => x.id == d.instrumentId).firstOrNull;
    if (i == null) return const PlanFailed('Choose an investment');
    final p = s.platforms.firstWhere((x) => x.id == i.platformId);
    final invest = investmentAccountId(s, i);
    if (invest == null) return const PlanFailed("Set up this platform's accounts first");
    final (built, failed) = _build(i, p, invest, d, d.tradeId ?? newId(), _nextSeq(s.trades, d.at));
    if (failed != null) return PlanFailed(failed);
    final draft = built!;
    final sameInstrument = [...s.trades.where((t) => !t.trashed && t.instrumentId == i.id), draft];
    final int? cost;
    switch (_replay(i, sameInstrument)) {
      case _ReplayedOk(:final saleCosts):
        cost = saleCosts[draft.id];
      case _ReplayedFailed(:final reason):
        return PlanFailed(d.side == TradeSide.sell ? "You don't hold that much ${i.name} on this date" : reason);
    }
    final legs = _expectedLegs(draft, invest, cost);
    if (legs == null) return const PlanFailed("Amounts don't add up");
    // No price in the generated note: notes are shown even when amounts are hidden. The trade keeps the price.
    final note = d.note.trim().isEmpty ? [i.name, ?draft.quantity].join(' | ') : d.note;
    final txs = [
      for (final l in legs)
        Tx(
          id: newId(),
          type: l.type,
          date: d.at,
          accountId: l.accountId,
          toAccountId: l.toAccountId,
          amount: l.amountPaise,
          categoryId: _categoryFor(p, l.role),
          note: note,
          createdAt: now,
          updatedAt: now,
        ),
    ];
    final trade = draft.copyWith(legs: [for (var k = 0; k < legs.length; k++) LegLink(legs[k].role, txs[k].id)]);
    final linkFn = link ?? (snap, _) => snap;
    final next = linkFn(s.copyWith(trades: [...s.trades, trade]), trade);
    final issues = validate(next, data.copyWith(txs: [...data.txs, ...txs]));
    if (issues.isNotEmpty) return PlanFailed(issues.first);
    return PlanOk(next, trade, upsertTxs: txs, saleCostPaise: cost);
  }

  static int _nextSeq(List<Trade> trades, int at) {
    final sameTime = trades.where((t) => t.at == at).map((t) => t.seq);
    return (sameTime.isEmpty ? -1 : sameTime.reduce((a, b) => a > b ? a : b)) + 1;
  }

  /// Transfers carry no category; every income or expense does (owner: "no transaction can be without
  /// category"), falling back to Orbit's Unaccounted categories when the platform names none.
  static String? _categoryFor(Platform p, PostingRole role) => switch (role) {
    PostingRole.buyCharges || PostingRole.sellCharges => p.chargesCategoryId ?? SystemCategories.unaccountedExpense,
    PostingRole.realisedGain || PostingRole.contribution => p.gainCategoryId ?? SystemCategories.unaccountedIncome,
    PostingRole.realisedLoss || PostingRole.writeOff => p.lossCategoryId ?? SystemCategories.unaccountedExpense,
    _ => null,
  };

  /// The trade [d] describes, with [id] and [seq], before its entries are planned; or why it can't be.
  static (Trade?, String?) _build(Instrument i, Platform p, String invest, TradeDraft d, String id, int seq) {
    // A holding with no outside money (e.g. PF) records contributions on itself.
    final cash = d.cashAccountId ?? p.fundingFor(i.kind) ?? (i.kind == AssetKind.other ? invest : null);
    if (cash == null) return (null, 'Choose the account that pays for buys');
    final int gross;
    switch (i.mode) {
      case HoldingMode.units:
        final q = d.quantity;
        if (q == null) return (null, 'Enter the quantity');
        final pr = d.price;
        if (pr == null) return (null, 'Enter the price');
        try {
          gross = InvestmentDecimal.grossPaise(q, pr);
        } on ArithmeticException {
          return (null, 'Amount is too large');
        }
      case HoldingMode.amount:
        final a = d.amountPaise;
        if (a == null) return (null, 'Enter the amount');
        gross = a;
    }
    final charges = switch (d.charges) {
      ChargesAmount(:final paise) => paise,
      ChargesActualCash(:final paise) => d.side == TradeSide.buy ? paise - gross : gross - paise,
    };
    if (charges < 0) {
      return (
        null,
        d.side == TradeSide.buy
            ? 'Amount paid is less than the trade value'
            : 'Amount received is more than the trade value',
      );
    }
    final trade = Trade(
      id: id,
      instrumentId: i.id,
      side: d.side,
      at: d.at,
      seq: seq,
      quantity: d.quantity == null ? null : InvestmentDecimal.canonical(d.quantity!),
      price: d.price == null ? null : InvestmentDecimal.canonical(d.price!),
      grossPaise: gross,
      chargesPaise: charges,
      brokerPnlPaise: d.brokerPnlPaise,
      cashAccountId: cash,
      origin: d.origin,
      legs: const [],
      sipScheduleId: d.sipScheduleId,
      sipDate: d.sipDate,
      confirmed: d.confirmed,
      ipoId: d.ipoId,
    );
    final shape = _shapeIssue(trade, i);
    return shape == null ? (trade, null) : (null, shape[0].toUpperCase() + shape.substring(1));
  }

  // ---------------- Editing a recorded trade (0.6 F5 B1) ----------------

  /// Why [t] can't be edited as a whole trade, or null when it can.
  static String? editIssue(InvestmentSnapshot s, Trade t) {
    if (t.trashed) return 'Restore the trade first';
    if (t.sipScheduleId != null || t.origin == TradeOrigin.sip) return 'Edit the instalment from SIPs';
    if (t.ipoId != null || t.origin == TradeOrigin.ipo) return 'Edit from the IPO';
    if (t.origin == TradeOrigin.converted) {
      return "Imported history can't be edited. Delete it and record it again.";
    }
    if (t.legs.any((l) => l.allocatedPaise != null) || sharingGroup(s, t.id, trashed: false).length > 1) {
      return 'Shares an entry with other trades. Delete it and record it again.';
    }
    return null;
  }

  static String _autoNote(Instrument i, String? quantity) => [i.name, ?quantity].join(' | ');

  static Tx? _primaryTx(Trade t, Map<String, Tx> txs) {
    const main = {PostingRole.purchase, PostingRole.sale, PostingRole.contribution};
    final link = t.legs.where((l) => main.contains(l.role)).firstOrNull ?? t.legs.firstOrNull;
    return link == null ? null : txs[link.txId];
  }

  /// The note the edit form starts with: the trade's own note, or empty when Orbit wrote it ("Name | 10").
  static String editableNote(InvestmentSnapshot s, OrbitData data, Trade t) {
    final i = s.instruments.where((x) => x.id == t.instrumentId).firstOrNull;
    final note = _primaryTx(t, {for (final x in data.txs) x.id: x})?.note ?? '';
    return i != null && note == _autoNote(i, t.quantity) ? '' : note;
  }

  static String _dayText(int at) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final d = LocalDate.fromEpochMs(at);
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  /// Net realised P/L of a sale for [costPaise] (what the review shows: value − charges − cost).
  static int? _salePnl(Trade t, int? costPaise) => costPaise == null ? null : t.grossPaise - t.chargesPaise - costPaise;

  /// Replaces a recorded trade as a whole (B1, owner ruling "Recompute after review"): same trade id, same
  /// holding and side. Every later sale of the holding is re-planned from the new lots; the ones whose
  /// entries change are listed in [PlanOk.replanned]. Entry ids, categories, tags and notes are kept by role;
  /// only a role that appears (gain ↔ loss, new charges) gets a new entry and one that disappears is deleted.
  static Plan planEditTrade(
    InvestmentSnapshot s,
    OrbitData data,
    String tradeId,
    TradeDraft d,
    String Function() newId,
    int now,
  ) {
    final old = s.trades.where((t) => t.id == tradeId).firstOrNull;
    if (old == null) return const PlanFailed('This trade no longer exists');
    if (editIssue(s, old) case final issue?) return PlanFailed(issue);
    if (d.instrumentId != old.instrumentId || d.side != old.side) {
      return const PlanFailed('To move a trade to another holding, delete it and record it again');
    }
    if (d.origin != old.origin) {
      return const PlanFailed('To change where the money came from, delete the trade and record it again');
    }
    if ((d.origin != TradeOrigin.manual && d.origin != TradeOrigin.unaccounted) ||
        d.sipScheduleId != null ||
        d.ipoId != null) {
      return const PlanFailed('Only a recorded trade can be edited here');
    }
    final i = s.instruments.where((x) => x.id == old.instrumentId).firstOrNull;
    if (i == null) return const PlanFailed('Choose an investment');
    final p = s.platforms.where((x) => x.id == i.platformId).firstOrNull;
    final invest = p == null ? null : investmentAccountId(s, i);
    if (p == null || invest == null) return const PlanFailed("Set up this platform's accounts first");
    final seq = d.at == old.at ? old.seq : _nextSeq(s.trades.where((t) => t.id != old.id).toList(), d.at);
    final (built, failed) = _build(i, p, invest, d, old.id, seq);
    if (failed != null) return PlanFailed(failed);
    final edited = built!;
    if (_isContribution(edited, invest) && i.mode != HoldingMode.amount) {
      return const PlanFailed('Contributions are for amount-only holdings');
    }

    final before = s.trades.where((t) => !t.trashed && t.instrumentId == i.id).toList();
    final after = [for (final t in before) t.id == old.id ? edited : t];
    final Map<String, int> costs;
    switch (_replay(i, after)) {
      case _ReplayedOk(:final saleCosts):
        costs = saleCosts;
      case _ReplayedFailed(:final reason, :final tradeId):
        final sale = after.where((t) => t.id == tradeId).firstOrNull;
        if (sale == null) return PlanFailed(reason);
        if (sale.id == old.id) return PlanFailed("You don't hold that much ${i.name} on this date");
        final what = sale.quantity == null ? 'the sale on' : 'the sale of ${sale.quantity} on';
        return PlanFailed('This change leaves $what ${_dayText(sale.at)} selling more ${i.name} than you held then');
    }
    final oldCosts = switch (_replay(i, before)) {
      _ReplayedOk(:final saleCosts) => saleCosts,
      _ReplayedFailed() => const <String, int>{},
    };

    final txs = {for (final t in data.txs) t.id: t};
    final oldAuto = _autoNote(i, old.quantity), newAuto = _autoNote(i, edited.quantity);
    final shownNote = editableNote(s, data, old);
    final noteChanged = d.note != shownNote;
    String noteFor(Trade t, Tx? current, Tx? primary) {
      if (t.id != old.id) return current?.note ?? primary?.note ?? '';
      if (noteChanged) return d.note.trim().isEmpty ? newAuto : d.note;
      final kept = current?.note ?? primary?.note ?? '';
      return kept == oldAuto || kept.isEmpty ? newAuto : kept;
    }

    final upserts = <Tx>[], deletes = <String>[], replanned = <ReplannedSale>[];
    final updated = <String, Trade>{};
    for (final t in after) {
      final isEdited = t.id == old.id;
      if (!isEdited && (t.side != TradeSide.sell || t.origin == TradeOrigin.converted)) continue;
      final previous = isEdited ? old : t;
      final expected = _expectedLegs(t, invest, costs[t.id]);
      if (expected == null) return const PlanFailed("Amounts don't add up");
      final byRole = {for (final l in previous.legs) l.role: l};
      final primary = _primaryTx(previous, txs);
      final links = <LegLink>[];
      var changed = false;
      for (final e in expected) {
        final current = byRole[e.role] == null ? null : txs[byRole[e.role]!.txId];
        final note = noteFor(t, current, primary);
        if (current != null) {
          final next = current.copyWith(
            type: e.type,
            date: t.at,
            accountId: e.accountId,
            toAccountId: e.toAccountId,
            amount: e.amountPaise,
            toAmount: current.toAmount == null ? null : e.amountPaise,
            note: note,
          );
          if (next != current) {
            upserts.add(next.copyWith(updatedAt: now));
            changed = true;
          }
          links.add(LegLink(e.role, current.id));
        } else {
          final tx = Tx(
            id: newId(),
            type: e.type,
            date: t.at,
            accountId: e.accountId,
            toAccountId: e.toAccountId,
            amount: e.amountPaise,
            categoryId: _categoryFor(p, e.role),
            note: note,
            createdAt: now,
            updatedAt: now,
          );
          upserts.add(tx);
          links.add(LegLink(e.role, tx.id));
          changed = true;
        }
      }
      for (final l in previous.legs) {
        if (!expected.any((e) => e.role == l.role)) {
          deletes.add(l.txId);
          changed = true;
        }
      }
      final next = t.copyWith(legs: links);
      if (isEdited || changed) updated[t.id] = next;
      if (!isEdited && changed) {
        replanned.add(ReplannedSale(next, _salePnl(t, oldCosts[t.id]), _salePnl(t, costs[t.id])));
      }
    }
    final next = s.copyWith(trades: [for (final t in s.trades) updated[t.id] ?? t]);
    final gone = {...deletes, for (final u in upserts) u.id};
    final ledger = data.copyWith(txs: [...data.txs.where((x) => !gone.contains(x.id)), ...upserts]);
    final issues = validate(next, ledger);
    if (issues.isNotEmpty) return PlanFailed(issues.first);
    return PlanOk(
      next,
      updated[old.id],
      upsertTxs: upserts,
      deleteTxIds: deletes,
      saleCostPaise: costs[old.id],
      replanned: replanned,
    );
  }

  /// Delete a whole trade: its entries go to the recycle bin together, with any trades sharing an entry.
  static Plan planTrash(InvestmentSnapshot s, OrbitData data, String tradeId) {
    final t = s.trades.where((x) => x.id == tradeId && !x.trashed).firstOrNull;
    if (t == null) return const PlanFailed('Trade not found');
    if (t.sipScheduleId != null) return const PlanFailed('This is a SIP instalment. Use Mark failed on the SIPs tab.');
    if (t.ipoId != null) return const PlanFailed('This is an IPO allotment and stays with its IPO.');
    final group = sharingGroup(s, tradeId, trashed: false);
    if (group.any((g) => g.sipScheduleId != null || g.ipoId != null)) {
      return const PlanFailed('This trade shares an entry with a SIP or IPO trade.');
    }
    final groupIds = {for (final g in group) g.id};
    final next = s.copyWith(
      trades: [for (final x in s.trades) groupIds.contains(x.id) ? x.copyWith(trashed: true) : x],
    );
    final ids = distinctBy([
      for (final g in group)
        for (final l in g.legs) l.txId,
    ], (id) => id);
    final idSet = ids.toSet();
    final issues = validate(next, data.copyWith(txs: data.txs.where((x) => !idSet.contains(x.id)).toList()));
    if (issues.isNotEmpty) {
      return const PlanFailed("Can't delete: a later sale depends on this purchase. Delete that sale first.");
    }
    return PlanOk(next, t.copyWith(trashed: true), trashTxIds: ids);
  }

  /// Restore a deleted trade with all its entries from the recycle bin ([binTxs] are the decoded bin rows).
  static Plan planRestore(InvestmentSnapshot s, OrbitData data, String tradeId, List<Tx> binTxs) {
    final t = s.trades.where((x) => x.id == tradeId && x.trashed).firstOrNull;
    if (t == null) return const PlanFailed('Deleted trade not found');
    final byId = {for (final b in binTxs) b.id: b};
    final group = sharingGroup(s, tradeId, trashed: true);
    final groupIds = {for (final g in group) g.id};
    final legs = <Tx>[];
    for (final id in distinctBy([
      for (final g in group)
        for (final l in g.legs) l.txId,
    ], (id) => id)) {
      final row = byId[id];
      if (row == null) return const PlanFailed("Some of this trade's entries are no longer in the recycle bin");
      legs.add(row);
    }
    final restored = t.copyWith(trashed: false);
    final next = s.copyWith(
      trades: [for (final x in s.trades) groupIds.contains(x.id) ? x.copyWith(trashed: false) : x],
    );
    final issues = validate(next, data.copyWith(txs: [...data.txs, ...legs]));
    if (issues.isNotEmpty) return PlanFailed("Can't restore: ${issues.first}");
    return PlanOk(next, restored, restoreTxIds: legs.map((l) => l.id).toList());
  }
}

sealed class _Replayed {
  const _Replayed();
}

class _ReplayedOk extends _Replayed {
  const _ReplayedOk(this.saleCosts);
  final Map<String, int> saleCosts;
}

class _ReplayedFailed extends _Replayed {
  const _ReplayedFailed(this.reason, [this.tradeId]);
  final String reason;

  /// The sale that could not be replayed, when one is to blame.
  final String? tradeId;
}

sealed class Plan {
  const Plan();
}

/// [snapshot] is the full new snapshot; [upsertTxs]/[trashTxIds]/[restoreTxIds]/[deleteTxIds] are the ledger writes.
class PlanOk extends Plan {
  const PlanOk(
    this.snapshot,
    this.trade, {
    this.upsertTxs = const [],
    this.trashTxIds = const [],
    this.restoreTxIds = const [],
    this.deleteTxIds = const [],
    this.saleCostPaise,
    this.replanned = const [],
  });
  final InvestmentSnapshot snapshot;

  /// The trade created or changed; null for SIP/IPO record changes that create none.
  final Trade? trade;
  final List<Tx> upsertTxs;
  final List<String> trashTxIds, restoreTxIds;

  /// Entries removed outright (an edit replaces them; a failed SIP instalment removes them).
  final List<String> deleteTxIds;

  /// FIFO cost of what a sale used up (null for buys).
  final int? saleCostPaise;

  /// An edit's later sales whose entries change (B1); empty for every other plan. In memory only.
  final List<ReplannedSale> replanned;

  PlanOk copyWith({List<String>? deleteTxIds}) => PlanOk(
    snapshot,
    trade,
    upsertTxs: upsertTxs,
    trashTxIds: trashTxIds,
    restoreTxIds: restoreTxIds,
    deleteTxIds: deleteTxIds ?? this.deleteTxIds,
    saleCostPaise: saleCostPaise,
    replanned: replanned,
  );
}

/// A later sale re-planned by an edit: its net realised P/L before and after (value − charges − cost).
class ReplannedSale {
  const ReplannedSale(this.sale, this.beforePnlPaise, this.afterPnlPaise);
  final Trade sale;
  final int? beforePnlPaise, afterPnlPaise;
}

class PlanFailed extends Plan {
  const PlanFailed(this.reason);
  final String reason;
}

class TradeDraft {
  const TradeDraft({
    required this.instrumentId,
    required this.side,
    required this.at,
    this.quantity,
    this.price,
    this.amountPaise,
    this.charges = const ChargesAmount(0),
    this.brokerPnlPaise,
    this.cashAccountId,
    this.origin = TradeOrigin.manual,
    this.note = '',
    this.tradeId,
    this.sipScheduleId,
    this.sipDate,
    this.confirmed = true,
    this.ipoId,
  });
  final String instrumentId;
  final TradeSide side;
  final int at;

  /// UNITS mode.
  final ExactDecimal? quantity, price;

  /// AMOUNT mode: the money invested or received.
  final int? amountPaise;
  final Charges charges;
  final int? brokerPnlPaise;

  /// Defaults to the platform's funding account for the instrument's kind ([Platform.fundingFor]).
  final String? cashAccountId;
  final TradeOrigin origin;
  final String note;

  /// Keep this id (an edit replaces the trade in place).
  final String? tradeId;
  final String? sipScheduleId, sipDate;
  final bool confirmed;
  final String? ipoId;
}
