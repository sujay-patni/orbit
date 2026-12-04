import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/amount_pool.dart';
import 'package:orbit/features/investments/domain/fifo.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';

/// Whether a sale is a converted write-off with no proceeds.
bool isWriteOff(Trade t) => t.side == TradeSide.sell && t.legs.any((l) => l.role == PostingRole.writeOff);

/// What is held, at recorded cost (never market value).
class Holding {
  const Holding(
    this.instrument,
    this.quantity,
    this.costPaise,
    this.chargesPaise,
    this.lots,
    this.realisedPaise,
    this.trades, {
    this.problem,
    this.followsAccount = false,
  });
  final Instrument instrument;

  /// Null when units are unknown (amount-mode funds).
  final ExactDecimal? quantity;
  final int costPaise;

  /// Buy charges still attached to remaining lots; only for the labelled broker-style average.
  final int chargesPaise;
  final List<Lot> lots;

  /// Gross realised P/L over all sales (before charges).
  final int realisedPaise;
  final List<Trade> trades;

  /// Set when replay fails; the holding is shown as needing attention, never as zero.
  final String? problem;

  /// An "other" holding (PF) shown at its account's balance, so contributions posted by repeats count too.
  final bool followsAccount;

  bool get open => (quantity?.signum ?? 0) > 0 || costPaise > 0;

  /// Average cost per unit in rupees (display only; sales use FIFO lots).
  ExactDecimal? average({bool includeCharges = false}) =>
      quantity == null ? null : Fifo.averagePrice(FifoOk(lots, const []), includeCharges: includeCharges);

  Holding _following(int balance) => Holding(
    instrument,
    quantity,
    balance,
    chargesPaise,
    lots,
    realisedPaise,
    trades,
    problem: problem,
    followsAccount: true,
  );
}

/// What was sold of one investment, over its life.
class Sold {
  const Sold(this.holding, this.soldQuantity, this.soldPaise, this.soldCostPaise, this.realisedPaise, this.lastSaleAt);
  final Holding holding;

  /// Null for amount-only funds.
  final ExactDecimal? soldQuantity;

  /// Excludes write-offs (no money came back).
  final int soldPaise;

  /// The cost of what left the holding.
  final int soldCostPaise;
  final int realisedPaise;
  final int? lastSaleAt;

  bool get stillHeld => holding.open;

  /// Realised P/L as a percentage of the cost sold; null when that cost is zero.
  ExactDecimal? get returnPercent => soldCostPaise <= 0
      ? null
      : (ExactDecimal.fromInt(realisedPaise) * ExactDecimal.fromInt(100)).divideToScale(
          ExactDecimal.fromInt(soldCostPaise),
          2,
          Rounding.halfUp,
        );
}

enum HoldingSort { invested, name, recent }

enum HistorySort { recent, profit, loss, name }

class HoldingsSummary {
  const HoldingsSummary(this.investedPaise, this.count);
  final int investedPaise, count;
}

abstract final class Holdings {
  /// [accountBalances]: ledger balance per account. An "other" holding (PF) that is the only one on its
  /// account is shown at that account's balance.
  static List<Holding> of(InvestmentSnapshot s, {String? platformId, Map<String, int> accountBalances = const {}}) => [
    for (final i in s.instruments.where((i) => platformId == null || i.platformId == platformId))
      _followAccount(s, i, accountBalances, _holding(s, i)),
  ];

  static Holding _followAccount(InvestmentSnapshot s, Instrument i, Map<String, int> balances, Holding h) {
    if (i.kind != AssetKind.other || h.problem != null) return h;
    final account = s.platforms.where((p) => p.id == i.platformId).firstOrNull?.otherAccountId;
    if (account == null) return h;
    final balance = balances[account];
    if (balance == null) return h;
    final sharing = s.instruments
        .where(
          (o) =>
              o.kind == AssetKind.other &&
              s.platforms.where((p) => p.id == o.platformId).firstOrNull?.otherAccountId == account,
        )
        .length;
    return sharing == 1 ? h._following(balance) : h;
  }

  static Holding _holding(InvestmentSnapshot s, Instrument i) {
    final trades = sortedStable(s.trades.where((t) => !t.trashed && t.instrumentId == i.id), (a, b) {
      final c = a.at.compareTo(b.at);
      return c != 0 ? c : a.seq.compareTo(b.seq);
    });
    switch (i.mode) {
      case HoldingMode.units:
        final events = <FifoEvent>[
          for (final t in trades)
            t.side == TradeSide.buy
                ? FifoBuy(t.id, t.at, t.seq, ExactDecimal.parse(t.quantity!), t.grossPaise, t.chargesPaise)
                : FifoSell(t.id, t.at, t.seq, ExactDecimal.parse(t.quantity!)),
        ];
        final r = Fifo.replay(events);
        if (r is FifoOk) {
          final costs = {for (final sale in r.sales) sale.sellTradeId: sale.costPaise};
          // A write-off's recorded loss is the expense itself.
          final realised = trades
              .where((t) => t.side == TradeSide.sell)
              .fold(
                0,
                (sum, t) =>
                    sum + (isWriteOff(t) ? -t.grossPaise : t.brokerPnlPaise ?? (t.grossPaise - (costs[t.id] ?? 0))),
              );
          return Holding(i, r.quantity, r.costPaise, r.chargesPaise, r.lots, realised, trades);
        }
        return Holding(i, null, 0, 0, const [], 0, trades, problem: "Trades for this investment don't add up");
      case HoldingMode.amount:
        final events = <PoolEvent>[
          for (final t in trades)
            t.side == TradeSide.buy
                ? PoolPurchase(t.id, t.at, t.seq, t.grossPaise)
                : PoolRedemption(t.id, t.at, t.seq, t.grossPaise, t.brokerPnlPaise ?? 0),
        ];
        switch (AmountPool.replay(events)) {
          case PoolOk(:final costPaise):
            return Holding(
              i,
              null,
              costPaise,
              0,
              const [],
              trades.where((t) => t.side == TradeSide.sell).fold(0, (sum, t) => sum + (t.brokerPnlPaise ?? 0)),
              trades,
            );
          case PoolInvalid(:final reason):
            return Holding(i, null, 0, 0, const [], 0, trades, problem: reason);
        }
    }
  }

  /// Held now, or needing attention (never hidden as zero).
  static List<Holding> current(List<Holding> list) => list.where((h) => h.open || h.problem != null).toList();

  /// Investments with at least one sale, fully or partly sold: shown in History.
  static List<Holding> withSales(List<Holding> list) =>
      list.where((h) => h.problem == null && h.trades.any((t) => t.side == TradeSide.sell)).toList();

  static Sold sold(Holding h) {
    final sells = h.trades.where((t) => t.side == TradeSide.sell).toList();
    final soldPaise = sells.where((t) => !isWriteOff(t)).fold(0, (s, t) => s + t.grossPaise);
    final qty = h.instrument.mode == HoldingMode.units
        ? sells.fold(ExactDecimal.zero, (a, t) => a + ExactDecimal.parse(t.quantity!))
        : null;
    final last = sells.isEmpty ? null : sells.map((t) => t.at).reduce((a, b) => a > b ? a : b);
    return Sold(h, qty, soldPaise, soldPaise - h.realisedPaise, h.realisedPaise, last);
  }

  static String _name(Holding h) => h.instrument.name.toLowerCase();

  /// Holdings order; ties fall back to name so the list never jumps.
  static List<Holding> sorted(List<Holding> list, HoldingSort sort) {
    int lastBuy(Holding h) {
      final buys = h.trades.where((t) => t.side == TradeSide.buy).map((t) => t.at);
      return buys.isEmpty ? 0 : buys.reduce((a, b) => a > b ? a : b);
    }

    return switch (sort) {
      HoldingSort.invested => sortedStable(list, (a, b) {
        final c = b.costPaise.compareTo(a.costPaise);
        return c != 0 ? c : _name(a).compareTo(_name(b));
      }),
      HoldingSort.name => sortedStable(list, (a, b) => _name(a).compareTo(_name(b))),
      HoldingSort.recent => sortedStable(list, (a, b) {
        final c = lastBuy(b).compareTo(lastBuy(a));
        return c != 0 ? c : _name(a).compareTo(_name(b));
      }),
    };
  }

  /// Holdings tab summary: only what is still held. Realised P/L belongs to History.
  static HoldingsSummary summary(List<Holding> list) {
    final c = current(list);
    return HoldingsSummary(totalCost(c), c.length);
  }

  /// History order; ties fall back to name. PROFIT puts the biggest gain first, LOSS the biggest loss.
  static List<Sold> sortedSold(List<Sold> list, HistorySort sort) {
    int name(Sold a, Sold b) => _name(a.holding).compareTo(_name(b.holding));
    int then(int c, Sold a, Sold b) => c != 0 ? c : name(a, b);
    return switch (sort) {
      HistorySort.recent => sortedStable(list, (a, b) => then((b.lastSaleAt ?? 0).compareTo(a.lastSaleAt ?? 0), a, b)),
      HistorySort.profit => sortedStable(list, (a, b) => then(b.realisedPaise.compareTo(a.realisedPaise), a, b)),
      HistorySort.loss => sortedStable(list, (a, b) => then(a.realisedPaise.compareTo(b.realisedPaise), a, b)),
      HistorySort.name => sortedStable(list, name),
    };
  }

  /// Total recorded cost of what is held; amount-mode funds included at cost.
  static int totalCost(List<Holding> list) => list.fold(0, (s, h) => s + h.costPaise);
}
