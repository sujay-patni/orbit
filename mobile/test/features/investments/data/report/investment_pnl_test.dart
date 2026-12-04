import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/data/investment_legs.dart';
import 'package:orbit/features/investments/data/report/investment_pnl.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../domain/report/amount_realised_report_test.dart' as amount;
import '../../domain/report/ipo_realised_report_test.dart' as ipo;
import '../../domain/report/realised_report_test.dart' as units;
import '../../fixture.dart';

LocalDate date(String s) => LocalDate.parse(s);
int day(String s) => date(s).startOfDayEpochMs;
InvestmentPnl report(Book b, String from, String to) => InvestmentPnl.summary(b.$1, b.$2, date(from), date(to));
InvestmentPnlReady ready(Book b, String from, String to) => report(b, from, to) as InvestmentPnlReady;

void main() {
  test('E2 actual booked charges differ from attributed sale charges across months', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, day('2026-10-01'), '10', '100', fee: 10000),
      Fixture.units(TradeSide.sell, day('2026-11-01'), '10', '150', fee: 2000),
    ]);
    final originalTrades = List<Trade>.of(b.$1.trades), originalTxs = List<Tx>.of(b.$2.txs);
    final october = ready(b, '2026-10-01', '2026-10-31');
    expect(october.recordedGrossPaise, 0);
    expect(october.buyChargesBookedPaise, 10000);
    expect(october.periodLedgerNetPaise, -10000);
    expect(october.recalculatedPeriodLedgerNetPaise, -10000);
    final november = ready(b, '2026-11-01', '2026-11-30');
    expect(november.recordedGrossPaise, 50000);
    expect(november.recalculatedGrossPaise, 50000);
    expect(november.differencePaise, 0);
    expect(november.buyChargesBookedPaise, 0);
    expect(november.sellChargesBookedPaise, 2000);
    expect(november.periodLedgerNetPaise, 48000);
    expect(november.recalculatedPeriodLedgerNetPaise, 48000);
    expect(november.sales.single.unitSale!.recordedSaleNetPaise, 38000);
    expect(
      november.bookedCharges.single.txId,
      b.$1.trades.last.legs.singleWhere((l) => l.role == PostingRole.sellCharges).txId,
    );
    expect(
      november.bookedCharges.single.owners.single.tradeId,
      b.$1.trades.last.id,
    );
    expect(
      november.chargesCoverage,
      InvestmentChargeCoverage.linkedLedgerEntriesOnly,
    );
    expect(
      () => november.bookedCharges.single.owners.clear(),
      throwsUnsupportedError,
    );
    expect(b.$1.trades, originalTrades);
    expect(b.$2.txs, originalTxs);
  });
  test('D9 second number: charges allocated to period sales sit beside booked charges, never in a net', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, day('2026-10-01'), '10', '100', fee: 10000),
      Fixture.units(TradeSide.sell, day('2026-11-01'), '4', '150', fee: 2000),
      Fixture.units(TradeSide.sell, day('2026-12-01'), '6', '150', fee: 3000),
    ]);
    final october = ready(b, '2026-10-01', '2026-10-31');
    expect(october.chargesBookedPaise, 10000);
    expect(october.saleAllocatedChargesPaise, 0);
    final november = ready(b, '2026-11-01', '2026-11-30');
    expect(november.saleAllocatedBuyChargesPaise, 4000);
    expect(november.saleAllocatedSellChargesPaise, 2000);
    expect(november.saleAllocatedChargesPaise, 6000);
    expect(november.chargesBookedPaise, 2000);
    // Nets subtract booked charges only (ruling 31); the allocated figure changes nothing.
    expect(november.recordedGrossPaise, 20000);
    expect(november.periodLedgerNetPaise, 18000);
    expect(november.recalculatedPeriodLedgerNetPaise, 18000);
    expect(
      november.sales.single.allocatedBuyChargesPaise,
      november.sales.single.unitSale!.buyChargesPaise,
    );
    final all = ready(b, '2026-10-01', '2026-12-31');
    expect(all.saleAllocatedBuyChargesPaise, 10000);
    expect(all.saleAllocatedSellChargesPaise, 5000);
    expect(all.saleAllocatedChargesPaise, all.chargesBookedPaise);
    expect(all.periodLedgerNetPaise, 50000 - 15000);

    final a = amount.normal();
    final on = LocalDate.fromEpochMs(a.$1.trades.last.at).toString();
    final ar = ready(a, on, on);
    expect(ar.sales.single.allocatedBuyChargesPaise, 0);
    expect(ar.saleAllocatedSellChargesPaise, 100);
    expect(ar.saleAllocatedChargesPaise, 100);
    expect(
      ar.periodLedgerNetPaise,
      ar.recordedGrossPaise! - ar.chargesBookedPaise,
    );

    final ir = ready(ipo.sample().book(), '2026-01-01', '2026-12-31');
    expect(ir.saleAllocatedChargesPaise, 0);
  });
  test('civil dates inclusive at midnight/end of day; charges use actual linked entry timestamps', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, day('2026-03-31'), '2', '100', fee: 10),
      Fixture.units(TradeSide.sell, day('2026-04-01'), '1', '120', fee: 20),
      Fixture.units(
        TradeSide.sell,
        day('2026-04-30') + 86399999,
        '1',
        '80',
        fee: 30,
      ),
    ]);
    final charge = b.$1.trades[1].legs.singleWhere((l) => l.role == PostingRole.sellCharges).txId;
    final next = (
      b.$1,
      b.$2.copyWith(
        txs: b.$2.txs
            .map(
              (t) => t.id == charge ? t.copyWith(date: day('2026-04-01') + 86399999) : t,
            )
            .toList(),
      ),
    );
    expect(
      report(next, '2026-04-01', '2026-04-30'),
      isA<InvestmentPnlUnavailable>(),
    );
    final r = ready(b, '2026-04-01', '2026-04-30');
    expect(r.sales.length, 2);
    expect(r.recordedGrossPaise, 0);
    expect(r.sellChargesBookedPaise, 50);
    expect(r.bookedCharges.first.bookedOn, date('2026-04-01'));
    expect(ready(b, '2026-03-31', '2026-03-31').sales, isEmpty);
  });
  test('converted recorded and recalculated gross remain distinct; unsafe attribution stays null', () {
    final r = ready(units.converted(), '2025-02-01', '2025-02-01');
    expect(r.recordedGrossPaise, 231000);
    expect(r.recalculatedGrossPaise, 230000);
    expect(r.differencePaise, 1000);
    expect(r.periodLedgerNetPaise, 231000);
    expect(r.recalculatedPeriodLedgerNetPaise, 230000);
    expect(r.sales.single.unitSale!.brokerNetPnlPaise, 229500);
    expect(r.shortTermGrossPaise, isNull);
    expect(r.longTermGrossPaise, isNull);
    expect(r.unknownGrossPaise, 231000);
    expect(r.unclassifiedSaleCount, 1);
    expect(r.trading, isA<InvestmentTradingUnavailable>());
  });
  test(
    'missing recorded P/L never turns into zero gross or net or Difference',
    () {
      final r = ready(
        units.converted(linked: false),
        '2025-02-01',
        '2025-02-01',
      );
      expect(r.recordedGrossPaise, isNull);
      expect(r.periodLedgerNetPaise, isNull);
      expect(r.differencePaise, isNull);
      expect(r.recalculatedGrossPaise, 230000);
      expect(r.unknownGrossPaise, isNull);
      expect(r.missingRecordedSaleCount, 1);
    },
  );
  test('amount and IPO sales retain original provenance with unavailable grand recalculation/attribution', () {
    final a = amount.normal();
    final r = ready(a, '2027-01-01', '2028-01-01');
    // Use the fixture's actual civil redemption date rather than assume its year.
    final on = LocalDate.fromEpochMs(a.$1.trades.last.at).toString();
    final actual = ready(a, on, on);
    expect(r.currency, 'INR');
    expect(actual.recordedGrossPaise, 10000);
    expect(actual.recalculatedGrossPaise, isNull);
    expect(actual.recalculatedPeriodLedgerNetPaise, isNull);
    expect(actual.sales.single.redemption!.brokerPnlPaise, 10000);
    final i = ipo.sample().book();
    final ir = ready(i, '2026-01-01', '2026-12-31');
    expect(ir.recordedGrossPaise, 600);
    expect(ir.recalculatedGrossPaise, isNull);
    expect(ir.differencePaise, isNull);
    expect(ir.sales.single.ipoSale!.recordedCostPaise, 2400);
    expect(
      ir.sales.single.ipoSale!.dateAllocations.map(
        (x) => x.quantity.toPlainString(),
      ),
      ['10', '2'],
    );
  });
  test('mixed unit and amount gross does not substitute a partial unit recalculation', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', '100'),
      const TradeDraft(
        instrumentId: 'f',
        side: TradeSide.buy,
        at: 1,
        amountPaise: 10000,
      ),
      Fixture.units(TradeSide.sell, 2, '1', '110'),
      const TradeDraft(
        instrumentId: 'f',
        side: TradeSide.sell,
        at: 2,
        amountPaise: 11000,
        brokerPnlPaise: 1000,
      ),
    ]);
    final r = ready(b, '1970-01-01', '1970-01-01');
    expect(r.recordedGrossPaise, 2000);
    expect(r.periodLedgerNetPaise, 2000);
    expect(r.recalculatedGrossPaise, isNull);
    expect(r.recalculatedPeriodLedgerNetPaise, isNull);
    expect(r.differencePaise, isNull);
    expect(r.unknownGrossPaise, 2000);
    expect(r.unclassifiedSaleCount, 2);
    expect(r.sales.every((s) => s.term == InvestmentPnlTerm.unknown), isTrue);
  });
  test('IPO Difference stays separate from recorded gross and both nets', () {
    final f = ipo.IpoFixture()
      ..apply(1, 1200)
      ..allot('held', 2, '10', 1000)
      ..sale('sale', 3, '10', 1000, 150)
      ..adjust('difference', 4, 200);
    final r = ready(f.book(closed: true), '1970-01-01', '1970-01-01');
    expect(r.recordedGrossPaise, 150);
    expect(r.periodLedgerNetPaise, 150);
    expect(r.ipoDifferencePaise, -200);
    expect(r.adjustments.single.entryIds, {'difference'});
    expect(r.writeOffPaise, 0);
    expect(r.writeOffEntries, isEmpty);
    expect(r.ipoAdjustmentEntries.single.txId, 'difference');
  });
  test(
    'unit write-off is a ledger-backed adjustment; no sale result fabricated',
    () {
      final b = Fixture().run([
        Fixture.units(TradeSide.buy, 1, '1', '100'),
        Fixture.units(TradeSide.sell, 2, '1', '100'),
      ]);
      final old = b.$1.trades.last;
      final id = old.legs.single.txId;
      final next = (
        b.$1.copyWith(
          trades: [
            b.$1.trades.first,
            old.copyWith(
              origin: TradeOrigin.converted,
              legs: [LegLink(PostingRole.writeOff, id)],
            ),
          ],
          conversions: [
            ConversionBatch(
              id: 'c',
              at: 0,
              platformId: 'p',
              tradeIds: [old.id],
            ),
          ],
        ),
        b.$2.copyWith(
          txs: b.$2.txs
              .map(
                (t) => t.id == id
                    ? t.copyWith(
                        type: TxType.expense,
                        toAccountId: null,
                        categoryId: 'loss',
                      )
                    : t,
              )
              .toList(),
        ),
      );
      final r = ready(next, '1970-01-01', '1970-01-01');
      expect(r.recordedGrossPaise, 0);
      expect(r.sales, isEmpty);
      expect(r.writeOffPaise, -10000);
      expect(r.adjustments.single.owners.single.tradeId, old.id);
      expect(r.writeOffEntries.single.txId, id);
      expect(r.ipoDifferencePaise, 0);
      expect(r.ipoAdjustmentEntries, isEmpty);
      expect(r.saleAllocatedChargesPaise, 0);
    },
  );
  test(
    'PF contribution remains separate positive adjustment, excluded from P/L',
    () {
      final f = Fixture();
      final initial = (
        f.empty.copyWith(
          platforms: [Fixture.platform.copyWith(otherAccountId: 'other')],
          instruments: [
            ...f.empty.instruments,
            const Instrument(
              id: 'pf',
              platformId: 'p',
              name: 'PF',
              kind: AssetKind.other,
              mode: HoldingMode.amount,
            ),
          ],
        ),
        f.data,
      );
      final b = f.trade(
        initial,
        const TradeDraft(
          instrumentId: 'pf',
          side: TradeSide.buy,
          at: 1,
          amountPaise: 10000,
          cashAccountId: 'other',
        ),
      );
      final r = ready(b, '1970-01-01', '1970-01-01');
      expect(r.recordedGrossPaise, 0);
      expect(r.contributionPaise, 10000);
      expect(
        r.adjustments.single.owners.single.role,
        InvestmentLegRole.contribution,
      );
    },
  );
  test('shared converted result entry keeps allocated provenance without double-counting', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '2', '100', fee: 100),
      Fixture.units(TradeSide.sell, 2, '1', '120'),
      Fixture.units(TradeSide.sell, 2, '1', '130'),
    ]);
    final first = b.$1.trades[1], last = b.$1.trades[2];
    final saleId = first.legs.singleWhere((l) => l.role == PostingRole.sale).txId;
    final pnlId = first.legs.singleWhere((l) => l.role == PostingRole.realisedGain).txId;
    final removed = last.legs.map((l) => l.txId).toSet();
    final a = first.copyWith(
      origin: TradeOrigin.converted,
      brokerPnlPaise: 2000,
      legs: [
        LegLink(PostingRole.sale, saleId, 12000),
        LegLink(PostingRole.realisedGain, pnlId, 2000),
      ],
    );
    final c = last.copyWith(
      origin: TradeOrigin.converted,
      brokerPnlPaise: 3000,
      legs: [
        LegLink(PostingRole.sale, saleId, 13000),
        LegLink(PostingRole.realisedGain, pnlId, 3000),
      ],
    );
    final next = (
      b.$1.copyWith(
        trades: [b.$1.trades.first, a, c],
        conversions: [
          ConversionBatch(
            id: 'c',
            at: 0,
            platformId: 'p',
            tradeIds: [a.id, c.id],
          ),
        ],
      ),
      b.$2.copyWith(
        txs: [
          for (final tx in b.$2.txs)
            if (!removed.contains(tx.id))
              tx.id == saleId
                  ? tx.copyWith(amount: 25000)
                  : tx.id == pnlId
                  ? tx.copyWith(amount: 5000)
                  : tx,
        ],
      ),
    );
    final r = ready(next, '1970-01-01', '1970-01-01');
    expect(r.recordedGrossPaise, 5000);
    expect(r.differencePaise, 0);
    expect(r.buyChargesBookedPaise, 100);
    expect(r.bookedCharges.length, 1);
    expect(r.sales.map((s) => s.pnlEntryIds), [
      {pnlId},
      {pnlId},
    ]);
    expect(r.sales.map((s) => s.unitSale!.recordedGrossPaise), [2000, 3000]);
    expect(
      r.sales.last.owners.singleWhere((o) => o.role == InvestmentLegRole.realisedGain).allocatedPaise,
      3000,
    );
    expect(() => r.sales.last.owners.clear(), throwsUnsupportedError);
  });
  test('unlinked manual fee and ordinary income never enter linked investment totals', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', '100'),
      Fixture.units(TradeSide.sell, 2, '1', '110'),
    ]);
    final gain = b.$2.txs.singleWhere((t) => t.type == TxType.income);
    const manual = Tx(
      id: 'manual-fee',
      type: TxType.expense,
      date: 2,
      accountId: 'wallet',
      amount: 9999,
      categoryId: 'fees',
      note: 'Broker charges',
      description: '',
      createdAt: 0,
      updatedAt: 0,
    );
    final next = (
      b.$1,
      b.$2.copyWith(
        txs: [
          ...b.$2.txs,
          manual,
          gain.copyWith(id: 'ordinary-income', amount: 99999),
        ],
      ),
    );
    final r = ready(next, '1970-01-01', '1970-01-01');
    expect(r.recordedGrossPaise, 1000);
    expect(r.chargesBookedPaise, 0);
    expect(r.periodLedgerNetPaise, 1000);
    expect(r.chargesCoverage, InvestmentChargeCoverage.linkedLedgerEntriesOnly);
    expect(r.sales.single.pnlEntryIds, {gain.id});
  });
  test('coherent Unavailable for invalid range, duplicate ledger identity and unrelated damage', () {
    final b = units.example1();
    expect(
      report(b, '2026-02-01', '2026-01-01'),
      isA<InvestmentPnlUnavailable>(),
    );
    expect(
      report(
        (b.$1, b.$2.copyWith(txs: [...b.$2.txs, b.$2.txs.first])),
        '2026-01-01',
        '2026-12-31',
      ),
      isA<InvestmentPnlUnavailable>(),
    );
    expect(
      report(
        (
          b.$1.copyWith(
            platforms: [Fixture.platform.copyWith(mfAccountId: 'missing')],
          ),
          b.$2,
        ),
        '2026-01-01',
        '2026-12-31',
      ),
      isA<InvestmentPnlUnavailable>(),
    );
  });
  test('checked gross and actually booked charge totals cannot overflow into Ready', () {
    const max = 0x7fffffffffffffff;
    final gross = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', '0.01'),
      Fixture.units(TradeSide.sell, 2, '1', '92233720368547758.07'),
      Fixture.units(TradeSide.buy, 3, '1', '0.01'),
      Fixture.units(TradeSide.sell, 4, '1', '92233720368547758.07'),
    ]);
    expect(InvestmentLedger.validate(gross.$1, gross.$2), isEmpty);
    expect(
      report(gross, '1970-01-01', '1970-01-01'),
      isA<InvestmentPnlUnavailable>(),
    );
    final fees = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', '1', fee: max - 100),
      Fixture.units(TradeSide.buy, 2, '1', '1', fee: max - 100),
    ]);
    expect(
      report(fees, '1970-01-01', '1970-01-01'),
      isA<InvestmentPnlUnavailable>(),
    );
  });
  test('known empty values and immutable results; input not mutated', () {
    final b = Fixture().initial;
    final r = ready(b, '2026-01-01', '2026-12-31');
    expect(r.recordedGrossPaise, 0);
    expect(r.periodLedgerNetPaise, 0);
    expect(r.recalculatedPeriodLedgerNetPaise, 0);
    expect(r.unclassifiedSaleCount, 0);
    expect(r.sales.clear, throwsUnsupportedError);
    expect(r.bookedCharges.clear, throwsUnsupportedError);
    expect(r.adjustments.clear, throwsUnsupportedError);
    expect(b.$1.trades, isEmpty);
    expect(b.$2.txs, isEmpty);
  });
}
