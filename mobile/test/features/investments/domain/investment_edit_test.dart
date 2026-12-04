import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/investments/data/investments_module.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../fixture.dart';

/// 0.6 F5 PLAN r2 B1: a recorded trade is edited as a whole; later sales are re-planned. Synthetic data.
void main() {
  final d1 = LocalDate(2026, 10, 1).startOfDayEpochMs;
  final d2 = LocalDate(2026, 10, 3).startOfDayEpochMs;
  final d3 = LocalDate(2026, 10, 5).startOfDayEpochMs;

  /// Balance of [account] from the ledger entries, in paise.
  int balance(OrbitData data, String account) {
    var sum = 0;
    for (final t in data.txs) {
      switch (t.type) {
        case TxType.transfer:
          if (t.accountId == account) sum -= t.amount;
          if (t.toAccountId == account) sum += t.amount;
        case TxType.expense:
          if (t.accountId == account) sum -= t.amount;
        case TxType.income:
          if (t.accountId == account) sum += t.amount;
      }
    }
    return sum;
  }

  Trade trade(Book b, String id) => b.$1.trades.firstWhere((t) => t.id == id);
  Tx tx(Book b, String id) => b.$2.txs.firstWhere((t) => t.id == id);
  Tx leg(Book b, Trade t, PostingRole role) => tx(b, t.legs.firstWhere((l) => l.role == role).txId);

  Plan edit(Fixture f, Book b, String id, TradeDraft d) => InvestmentLedger.planEditTrade(b.$1, b.$2, id, d, f.ids, 99);

  test('editing a buy with no later sale keeps the trade and entry ids and moves the money', () {
    final f = Fixture();
    final b = f.run([Fixture.units(TradeSide.buy, d1, '10', '100', fee: 50)]);
    final before = b.$1.trades.single;
    final plan = edit(f, b, before.id, Fixture.units(TradeSide.buy, d1, '12', '110', fee: 70));
    final after = f.apply(b, plan);
    final t = after.$1.trades.single;
    expect(t.id, before.id);
    expect(t.seq, before.seq);
    expect([for (final l in t.legs) l.txId], [for (final l in before.legs) l.txId]);
    expect(t.grossPaise, 132000);
    expect(t.chargesPaise, 70);
    expect(leg(after, t, PostingRole.purchase).amount, 132000);
    expect(leg(after, t, PostingRole.buyCharges).amount, 70);
    expect(leg(after, t, PostingRole.purchase).createdAt, leg(b, before, PostingRole.purchase).createdAt);
    expect(leg(after, t, PostingRole.purchase).updatedAt, 99);
    expect(balance(after.$2, 'wallet'), -132070);
    expect(balance(after.$2, 'stocks'), 132000);
    expect((plan as PlanOk).replanned, isEmpty);
    expect(InvestmentLedger.validate(after.$1, after.$2), isEmpty);
  });

  test("editing a buy re-plans a later sale's gain, keeping the sale's entry ids", () {
    final f = Fixture();
    final b = f.run([
      Fixture.units(TradeSide.buy, d1, '10', '100'),
      Fixture.units(TradeSide.sell, d2, '5', '120'),
    ]);
    final buy = b.$1.trades.first, sale = b.$1.trades.last;
    expect(leg(b, sale, PostingRole.realisedGain).amount, 10000);
    final plan = edit(f, b, buy.id, Fixture.units(TradeSide.buy, d1, '10', '110')) as PlanOk;
    expect(plan.replanned.single.sale.id, sale.id);
    expect(plan.replanned.single.beforePnlPaise, 10000);
    expect(plan.replanned.single.afterPnlPaise, 5000);
    final after = f.apply(b, plan);
    final s2 = trade(after, sale.id);
    expect([for (final l in s2.legs) l.txId], [for (final l in sale.legs) l.txId]);
    expect(leg(after, s2, PostingRole.realisedGain).amount, 5000);
    expect(leg(after, s2, PostingRole.sale).amount, 60000);
    expect(InvestmentLedger.validate(after.$1, after.$2), isEmpty);
  });

  test('a gain that becomes a loss deletes the gain entry and creates a loss entry', () {
    final f = Fixture();
    final b = f.run([
      Fixture.units(TradeSide.buy, d1, '10', '100'),
      Fixture.units(TradeSide.sell, d2, '5', '120'),
    ]);
    final buy = b.$1.trades.first, sale = b.$1.trades.last;
    final gainId = sale.legs.firstWhere((l) => l.role == PostingRole.realisedGain).txId;
    final plan = edit(f, b, buy.id, Fixture.units(TradeSide.buy, d1, '10', '130')) as PlanOk;
    expect(plan.deleteTxIds, [gainId]);
    expect(plan.replanned.single.afterPnlPaise, -5000);
    final after = f.apply(b, plan);
    final s2 = trade(after, sale.id);
    expect(s2.legs.map((l) => l.role), [PostingRole.sale, PostingRole.realisedLoss]);
    final loss = leg(after, s2, PostingRole.realisedLoss);
    expect(loss.amount, 5000);
    expect(loss.categoryId, 'loss');
    expect(after.$2.txs.any((t) => t.id == gainId), isFalse);
    expect(InvestmentLedger.validate(after.$1, after.$2), isEmpty);
  });

  test('an edit that makes a later sale sell more than was held is refused, naming the sale', () {
    final f = Fixture();
    final b = f.run([
      Fixture.units(TradeSide.buy, d1, '10', '100'),
      Fixture.units(TradeSide.sell, d2, '5', '120'),
    ]);
    final buy = b.$1.trades.first;
    final fewer = edit(f, b, buy.id, Fixture.units(TradeSide.buy, d1, '4', '100'));
    expect(fewer, isA<PlanFailed>());
    expect((fewer as PlanFailed).reason, contains('the sale of 5 on 3 Oct 2026'));
    expect(fewer.reason, contains('Example'));
    // Moving the buy after the sale is refused the same way.
    final later = edit(f, b, buy.id, Fixture.units(TradeSide.buy, d3, '10', '100'));
    expect((later as PlanFailed).reason, contains('selling more Example than you held then'));
  });

  test('editing a sale recomputes its own gain and refuses selling more than held', () {
    final f = Fixture();
    final b = f.run([
      Fixture.units(TradeSide.buy, d1, '10', '100'),
      Fixture.units(TradeSide.sell, d2, '5', '120'),
    ]);
    final sale = b.$1.trades.last;
    final plan = edit(f, b, sale.id, Fixture.units(TradeSide.sell, d2, '6', '120')) as PlanOk;
    expect(plan.saleCostPaise, 60000);
    final after = f.apply(b, plan);
    expect(leg(after, trade(after, sale.id), PostingRole.realisedGain).amount, 12000);
    final over = edit(f, b, sale.id, Fixture.units(TradeSide.sell, d2, '11', '120'));
    expect((over as PlanFailed).reason, "You don't hold that much Example on this date");
  });

  test("a leg's note, tags and category survive; Orbit's own note follows the new quantity", () {
    final f = Fixture();
    var b = f.run([Fixture.units(TradeSide.buy, d1, '10', '100', fee: 50)]);
    final t = b.$1.trades.single;
    final charges = leg(b, t, PostingRole.buyCharges);
    expect(leg(b, t, PostingRole.purchase).note, 'Example | 10');
    expect(InvestmentLedger.editableNote(b.$1, b.$2, t), '');
    b = (
      b.$1,
      b.$2.copyWith(
        txs: [
          for (final x in b.$2.txs)
            x.id == charges.id ? x.copyWith(note: 'Brokerage bill', tags: 'tax', categoryId: 'fees') : x,
        ],
      ),
    );
    final after = f.apply(b, edit(f, b, t.id, Fixture.units(TradeSide.buy, d1, '12', '100', fee: 60)));
    final t2 = after.$1.trades.single;
    expect(leg(after, t2, PostingRole.purchase).note, 'Example | 12');
    final c2 = leg(after, t2, PostingRole.buyCharges);
    expect((c2.note, c2.tags, c2.categoryId, c2.amount), ('Brokerage bill', 'tax', 'fees', 60));
  });

  test('a changed note in the form is written to every entry of the trade', () {
    final f = Fixture();
    final b = f.run([Fixture.units(TradeSide.buy, d1, '10', '100', fee: 50)]);
    final t = b.$1.trades.single;
    final d = TradeDraft(
      instrumentId: 'x',
      side: TradeSide.buy,
      at: d1,
      quantity: ExactDecimal.parse('10'),
      price: ExactDecimal.parse('100'),
      charges: const ChargesAmount(50),
      note: 'Rebalance',
    );
    final after = f.apply(b, edit(f, b, t.id, d));
    expect({for (final x in after.$2.txs) x.note}, {'Rebalance'});
  });

  test('SIP, IPO, imported, shared and moved-holding edits are refused with their reasons', () {
    final f = Fixture();
    final b = f.run([Fixture.units(TradeSide.buy, d1, '10', '100')]);
    final t = b.$1.trades.single;
    String reason(Trade changed, [TradeDraft? d]) {
      final s = b.$1.copyWith(trades: [changed]);
      final r = InvestmentLedger.planEditTrade(
        s,
        b.$2,
        t.id,
        d ?? Fixture.units(TradeSide.buy, d1, '1', '1'),
        f.ids,
        0,
      );
      return (r as PlanFailed).reason;
    }

    expect(
      reason(t.copyWith(origin: TradeOrigin.sip, sipScheduleId: 's', sipDate: '2026-10-01')),
      'Edit the instalment from SIPs',
    );
    expect(reason(t.copyWith(origin: TradeOrigin.ipo, ipoId: 'i')), 'Edit from the IPO');
    expect(reason(t.copyWith(origin: TradeOrigin.converted)), contains("Imported history can't be edited"));
    expect(
      reason(t.copyWith(legs: [for (final l in t.legs) LegLink(l.role, l.txId, 100)])),
      contains('Shares an entry'),
    );
    expect(reason(t.copyWith(trashed: true)), 'Restore the trade first');
    expect(
      reason(t, TradeDraft(instrumentId: 'f', side: TradeSide.buy, at: d1, amountPaise: 100)),
      contains('another holding'),
    );
    expect(reason(t, Fixture.units(TradeSide.sell, d1, '1', '1')), contains('another holding'));
  });

  test('an amount-only fund purchase edit re-plans a later redemption', () {
    final f = Fixture();
    final b = f.run([
      TradeDraft(instrumentId: 'f', side: TradeSide.buy, at: d1, amountPaise: 100000),
      TradeDraft(instrumentId: 'f', side: TradeSide.sell, at: d2, amountPaise: 30000, brokerPnlPaise: 2000),
    ]);
    final buy = b.$1.trades.first;
    final after = f.apply(
      b,
      edit(f, b, buy.id, TradeDraft(instrumentId: 'f', side: TradeSide.buy, at: d1, amountPaise: 120000)),
    );
    expect(after.$1.trades.first.grossPaise, 120000);
    expect(InvestmentLedger.validate(after.$1, after.$2), isEmpty);
    final tooSmall = edit(f, b, buy.id, TradeDraft(instrumentId: 'f', side: TradeSide.buy, at: d1, amountPaise: 1000));
    expect((tooSmall as PlanFailed).reason, contains('the sale on 3 Oct 2026'));
  });

  test('a backup taken after an edit restores the same trades and entries (no format change)', () {
    final f = Fixture();
    final b = f.run([
      Fixture.units(TradeSide.buy, d1, '10', '100'),
      Fixture.units(TradeSide.sell, d2, '5', '120'),
    ]);
    final after = f.apply(b, edit(f, b, b.$1.trades.first.id, Fixture.units(TradeSide.buy, d1, '10', '130')));
    final rows = [for (final v in InvestmentCodec.encode(after.$1).values) jsonDecode(v) as Map<String, dynamic>];
    final text = Backup.toJson(after.$2, const Settings(), modules: {InvestmentCodec.name: rows}, exportedAt: 0);
    final data = Backup.fromJson(text);
    final module = InvestmentsModule.fromBackup(Backup.modules(text)[InvestmentCodec.name]!);
    expect(InvestmentsModule.staticFindings(module, data), isEmpty);
    final restored = InvestmentCodec.decode(module.rows);
    expect(restored.trades, after.$1.trades);
    expect({for (final t in data.txs) t.id: t.amount}, {for (final t in after.$2.txs) t.id: t.amount});
  });
}
