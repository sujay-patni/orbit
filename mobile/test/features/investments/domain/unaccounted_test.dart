import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/data/report/investment_pnl.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/unaccounted.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../fixture.dart';

/// 0.6 investments rework (PLAN R.3 D, E, G; owner "Allow, go negative"). Synthetic data only.
void main() {
  final d1 = LocalDate(2026, 10, 1).startOfDayEpochMs;
  final d2 = LocalDate(2026, 10, 3).startOfDayEpochMs;
  final d3 = LocalDate(2026, 10, 5).startOfDayEpochMs;

  Map<String, int> balances(OrbitData data) {
    final sum = <String, int>{};
    void add(String a, int v) => sum[a] = (sum[a] ?? 0) + v;
    for (final t in data.txs) {
      switch (t.type) {
        case TxType.transfer:
          add(t.accountId, -t.amount);
          add(t.toAccountId!, t.amount);
        case TxType.expense:
          add(t.accountId, -t.amount);
        case TxType.income:
          add(t.accountId, t.amount);
      }
    }
    return sum;
  }

  TypeAccount row(Book b, String account) =>
      Unaccounted.of(b.$1, balances(b.$2)).firstWhere((r) => r.accountId == account);

  Book direct(Book b, Tx tx) => (b.$1, b.$2.copyWith(txs: [...b.$2.txs, tx]));
  Tx transfer(String id, String from, String to, int amount, int at) => Tx(
    id: id,
    type: TxType.transfer,
    date: at,
    accountId: from,
    toAccountId: to,
    amount: amount,
    createdAt: 0,
    updatedAt: 0,
  );

  TradeDraft fromUnaccounted(TradeSide side, int at, String q, String p) => TradeDraft(
    instrumentId: 'x',
    side: side,
    at: at,
    quantity: ExactDecimal.parse(q),
    price: ExactDecimal.parse(p),
    cashAccountId: 'stocks',
    origin: TradeOrigin.unaccounted,
  );

  test('trades with charges and a sale leave Unaccounted at zero', () {
    final f = Fixture();
    final b = f.run([
      Fixture.units(TradeSide.buy, d1, '10', '100', fee: 50),
      Fixture.units(TradeSide.buy, d2, '5', '120', fee: 20),
      Fixture.units(TradeSide.sell, d3, '8', '150', fee: 30),
    ]);
    final r = row(b, 'stocks');
    expect(r.kind, AssetKind.stock);
    expect(r.investedPaise, r.balancePaise);
    expect(r.unaccountedPaise, 0);
  });

  test('a direct transfer from the Transactions page lands on Unaccounted, and a direct withdrawal goes negative', () {
    final f = Fixture();
    var b = f.run([Fixture.units(TradeSide.buy, d1, '10', '100')]);
    b = direct(b, transfer('t1', 'bank', 'stocks', 500000, d2));
    expect(row(b, 'stocks').unaccountedPaise, 500000);
    b = direct(b, transfer('t2', 'stocks', 'bank', 700000, d3));
    expect(row(b, 'stocks').unaccountedPaise, -200000);
    expect(Unaccounted.total(Unaccounted.of(b.$1, balances(b.$2))), -200000);
  });

  test('a buy from Unaccounted writes no entry, keeps the balance and moves the amount into the holding', () {
    final f = Fixture();
    var b = direct(f.initial, transfer('t1', 'bank', 'stocks', 500000, d1));
    final before = balances(b.$2)['stocks'];
    final plan = InvestmentLedger.planTrade(b.$1, b.$2, fromUnaccounted(TradeSide.buy, d2, '20', '100'), f.ids, 0);
    expect(plan, isA<PlanOk>());
    expect((plan as PlanOk).upsertTxs, isEmpty);
    b = f.apply(b, plan);
    final t = b.$1.trades.single;
    expect(t.origin, TradeOrigin.unaccounted);
    expect(t.legs, isEmpty);
    expect(balances(b.$2)['stocks'], before);
    expect(row(b, 'stocks').unaccountedPaise, 300000);
    expect(Holdings.of(b.$1).firstWhere((h) => h.instrument.id == 'x').costPaise, 200000);
    expect(InvestmentLedger.validate(b.$1, b.$2), isEmpty);
  });

  test('allocating more than Unaccounted holds is allowed and goes negative (owner "Allow, go negative")', () {
    final f = Fixture();
    var b = direct(f.initial, transfer('t1', 'bank', 'stocks', 100000, d1));
    b = f.trade(b, fromUnaccounted(TradeSide.buy, d2, '30', '100'));
    expect(row(b, 'stocks').unaccountedPaise, -200000);
  });

  test('a sale into Unaccounted writes only the profit entry with a category and cancels a direct withdrawal', () {
    final f = Fixture();
    var b = f.run([Fixture.units(TradeSide.buy, d1, '10', '100')]);
    b = direct(b, transfer('t1', 'stocks', 'bank', 150000, d2));
    expect(row(b, 'stocks').unaccountedPaise, -150000);
    final plan = InvestmentLedger.planTrade(b.$1, b.$2, fromUnaccounted(TradeSide.sell, d3, '10', '150'), f.ids, 0);
    final ok = plan as PlanOk;
    expect(ok.upsertTxs, hasLength(1));
    final pnl = ok.upsertTxs.single;
    expect(pnl.type, TxType.income);
    expect(pnl.accountId, 'stocks');
    expect(pnl.amount, 50000);
    expect(pnl.categoryId, 'gain');
    b = f.apply(b, plan);
    expect(row(b, 'stocks').unaccountedPaise, 0);
    expect(balances(b.$2)['stocks'], 0);
    expect(InvestmentLedger.validate(b.$1, b.$2), isEmpty);
  });

  test('an Unaccounted trade with charges is refused', () {
    final f = Fixture();
    final plan = InvestmentLedger.planTrade(
      f.empty,
      f.data,
      TradeDraft(
        instrumentId: 'x',
        side: TradeSide.buy,
        at: d1,
        quantity: ExactDecimal.parse('1'),
        price: ExactDecimal.parse('10'),
        charges: const ChargesAmount(5),
        cashAccountId: 'stocks',
        origin: TradeOrigin.unaccounted,
      ),
      f.ids,
      0,
    );
    expect(plan, isA<PlanFailed>());
  });

  test('an Unaccounted buy can be edited and later sales are re-planned', () {
    final f = Fixture();
    var b = f.trade(f.initial, fromUnaccounted(TradeSide.buy, d1, '10', '100'));
    b = f.trade(b, Fixture.units(TradeSide.sell, d3, '5', '150'));
    final id = b.$1.trades.first.id;
    final plan = InvestmentLedger.planEditTrade(
      b.$1,
      b.$2,
      id,
      fromUnaccounted(TradeSide.buy, d1, '10', '120'),
      f.ids,
      9,
    );
    expect(plan, isA<PlanOk>());
    b = f.apply(b, plan);
    expect(InvestmentLedger.validate(b.$1, b.$2), isEmpty);
    final changed = InvestmentLedger.planEditTrade(
      b.$1,
      b.$2,
      id,
      Fixture.units(TradeSide.buy, d1, '10', '120'),
      f.ids,
      9,
    );
    expect(changed, isA<PlanFailed>());
  });

  test('a platform with no P/L or charges categories writes Orbit Unaccounted categories, never none', () {
    final f = Fixture();
    const bare = Platform(
      id: 'p',
      name: 'Broker',
      fundingAccountId: 'wallet',
      stocksAccountId: 'stocks',
      mfAccountId: 'mf',
    );
    var b = (f.empty.copyWith(platforms: [bare]), f.data);
    b = f.trade(b, Fixture.units(TradeSide.buy, d1, '10', '100', fee: 50));
    b = f.trade(b, Fixture.units(TradeSide.sell, d2, '10', '90', fee: 30));
    for (final t in b.$2.txs.where((t) => t.type != TxType.transfer)) {
      expect(t.categoryId, isNotNull, reason: '${t.type} ${t.amount}');
    }
    expect(b.$2.txs.where((t) => t.type == TxType.expense).map((t) => t.categoryId).toSet(), {
      SystemCategories.unaccountedExpense,
    });
  });

  test('P&L reads Unaccounted buys and sales: the sale is realised, the buy invests no new money', () {
    final f = Fixture();
    var b = direct(f.initial, transfer('t1', 'bank', 'stocks', 100000, d1));
    b = f.trade(b, fromUnaccounted(TradeSide.buy, d1, '10', '100'));
    b = f.trade(b, fromUnaccounted(TradeSide.sell, d3, '4', '130'));
    b = f.trade(b, Fixture.units(TradeSide.sell, d3, '6', '90'));
    final pnl = InvestmentPnl.summary(b.$1, b.$2, LocalDate(2026, 10, 1), LocalDate(2026, 10, 31));
    expect(pnl, isA<InvestmentPnlReady>());
    final ready = pnl as InvestmentPnlReady;
    expect(ready.sales, hasLength(2));
  });
}
