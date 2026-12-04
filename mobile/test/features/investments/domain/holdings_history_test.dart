// Ported from app/src/test/java/app/orbit/investments/HoldingsHistoryTest.kt.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Synthetic: one held stock, one sold-out stock (profit), one untouched instrument. Money in paise.
void main() {
  Account acc(String id) => Account(id: id, name: id, groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
  final base = OrbitData(
    groups: const [AccountGroup(id: 'g', name: 'G', kind: GroupKind.bank, sortOrder: 0)],
    accounts: ['wallet', 'stocks'].map(acc).toList(),
    categories: const [],
    txs: const [],
    recurring: const [],
    currencies: const [Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1.0, main: true)],
  );
  const platform = Platform(id: 'p', name: 'Broker', fundingAccountId: 'wallet', stocksAccountId: 'stocks');
  const held = Instrument(id: 'h', platformId: 'p', name: 'Held', kind: AssetKind.stock, mode: HoldingMode.units);
  const sold = Instrument(id: 's', platformId: 'p', name: 'Sold', kind: AssetKind.stock, mode: HoldingMode.units);
  const idle = Instrument(
    id: 'i',
    platformId: 'p',
    name: 'Never traded',
    kind: AssetKind.stock,
    mode: HoldingMode.units,
  );
  var n = 0;
  String ids() => 'id${n++}';

  (InvestmentSnapshot, OrbitData) trade((InvestmentSnapshot, OrbitData) st, TradeDraft d) {
    final p = InvestmentLedger.planTrade(st.$1, st.$2, d, ids, 0) as PlanOk;
    return (p.snapshot, st.$2.copyWith(txs: [...st.$2.txs, ...p.upsertTxs]));
  }

  TradeDraft units(String id, TradeSide side, int at, String q, String price) => TradeDraft(
    instrumentId: id,
    side: side,
    at: at,
    quantity: ExactDecimal.parse(q),
    price: ExactDecimal.parse(price),
  );

  List<Holding> holdings() {
    var st = (const InvestmentSnapshot(platforms: [platform], instruments: [held, sold, idle]), base);
    st = trade(st, units('h', TradeSide.buy, 1000, '4', '100')); // cost 40,000
    st = trade(st, units('h', TradeSide.sell, 2000, '1', '150')); // partial: +5,000
    st = trade(st, units('s', TradeSide.buy, 1000, '2', '100')); // cost 20,000
    st = trade(st, units('s', TradeSide.sell, 3000, '2', '125')); // sold out: +5,000
    return Holdings.of(st.$1);
  }

  test('history includes partly sold and holdings keeps remainder', () {
    final list = holdings();
    expect(Holdings.current(list).map((it) => it.instrument.id).toList(), ['h']);
    expect(Holdings.withSales(list).map((it) => it.instrument.id).toSet(), {'h', 's'});
    final partly = Holdings.sold(list.singleWhere((it) => it.instrument.id == 'h'));
    expect(partly.soldQuantity, ExactDecimal.parse('1'));
    expect(partly.holding.quantity, ExactDecimal.parse('3'));
    expect(partly.stillHeld, isTrue);
    expect(partly.realisedPaise, 5000);
    expect(partly.soldCostPaise, 10000);
  });

  test('sold out figures and return', () {
    final c = Holdings.sold(holdings().singleWhere((it) => it.instrument.id == 's'));
    expect(c.stillHeld, isFalse);
    expect(c.soldQuantity, ExactDecimal.parse('2'));
    expect(c.soldPaise, 25000);
    expect(c.soldCostPaise, 20000);
    expect(c.realisedPaise, 5000);
    expect(c.lastSaleAt, 3000);
    expect(c.returnPercent, ExactDecimal.parse('25.00'));
  });

  test('summary covers only what is held', () {
    final sum = Holdings.summary(holdings());
    expect(sum.investedPaise, 30000); // 3 of 4 shares left at 100
    expect(sum.count, 1);
  });

  test('history sorts by latest, profit, loss and name', () {
    final soldList = Holdings.withSales(holdings()).map(Holdings.sold).toList();
    final f = soldList.first;
    final h = f.holding;
    final loss = Sold(
      Holding(
        idle,
        h.quantity,
        h.costPaise,
        h.chargesPaise,
        h.lots,
        h.realisedPaise,
        h.trades,
        problem: h.problem,
        followsAccount: h.followsAccount,
      ),
      f.soldQuantity,
      f.soldPaise,
      f.soldCostPaise,
      -2000,
      500,
    );
    final all = [...soldList, loss];
    List<String> idsOf(List<Sold> l) => l.map((it) => it.holding.instrument.id).toList();
    expect(idsOf(Holdings.sortedSold(all, HistorySort.recent)), ['s', 'h', 'i']);
    expect(idsOf(Holdings.sortedSold(all, HistorySort.profit)), ['h', 's', 'i']);
    expect(Holdings.sortedSold(all, HistorySort.loss).first.holding.instrument.id, 'i');
    expect(idsOf(Holdings.sortedSold(all, HistorySort.name)), ['h', 'i', 's']);
  });

  test('sort defaults by invested then name', () {
    final a = Holding(held, ExactDecimal.one, 5000, 0, const [], 0, const []);
    final b = Holding(sold, ExactDecimal.one, 9000, 0, const [], 0, const []);
    final c = Holding(idle, ExactDecimal.one, 5000, 0, const [], 0, const []);
    expect(Holdings.sorted([a, b, c], HoldingSort.invested).map((it) => it.instrument.id).toList(), ['s', 'h', 'i']);
    expect(Holdings.sorted([a, b, c], HoldingSort.name).map((it) => it.instrument.id).toList(), ['h', 'i', 's']);
  });

  test('untraded is in neither list', () {
    final list = holdings();
    expect(Holdings.current(list).every((it) => it.instrument.id != 'i'), isTrue);
    expect(Holdings.withSales(list).every((it) => it.instrument.id != 'i'), isTrue);
  });
}
