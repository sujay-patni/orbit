// 0.5 trade-path parity (0.6 F5 PLAN §8.2). A scripted synthetic history, written as the text a person
// types, is turned into drafts and replayed through the unchanged ledger. The result (drafts, trades,
// ledger entries, holdings, lots and realised P/L) is compared with a fixture captured on the 0.5 path.
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../fixture.dart';

const parityFixturePath = 'test/fixtures/investments_0_5_trades.json';

/// The platform used by the script: every holding type, including an other-holdings (PF) account.
const parityPlatform = Platform(
  id: 'p',
  name: 'Broker',
  fundingAccountId: 'wallet',
  stocksAccountId: 'stocks',
  mfAccountId: 'mf',
  ipoAccountId: 'ipo',
  otherAccountId: 'other',
  chargesCategoryId: 'fees',
  gainCategoryId: 'gain',
  lossCategoryId: 'loss',
);

const parityInstruments = [
  Instrument(id: 'x', platformId: 'p', name: 'Example', kind: AssetKind.stock, mode: HoldingMode.units),
  Instrument(id: 'u', platformId: 'p', name: 'Unit fund', kind: AssetKind.mf, mode: HoldingMode.units),
  Instrument(id: 'f', platformId: 'p', name: 'Amount fund', kind: AssetKind.mf, mode: HoldingMode.amount),
  Instrument(id: 'pf', platformId: 'p', name: 'Provident fund', kind: AssetKind.other, mode: HoldingMode.amount),
];

/// One trade as typed into a form: every value is the text in its field.
class ParityStep {
  const ParityStep(
    this.instrumentId,
    this.side,
    this.day, {
    this.quantity = '',
    this.price = '',
    this.amount = '',
    this.charges = '',
    this.actualMode = false,
    this.pnl = '',
    this.cashAccountId,
    this.note = '',
  });
  final String instrumentId;
  final TradeSide side;
  final LocalDate day;
  final String quantity, price, amount, charges, pnl, note;
  final bool actualMode;
  final String? cashAccountId;
}

final paritySteps = [
  ParityStep('x', TradeSide.buy, LocalDate(2026, 1, 5), quantity: '10', price: '100.50', charges: '15.25'),
  ParityStep('u', TradeSide.buy, LocalDate(2026, 1, 6), quantity: '12.345', price: '45.6789'),
  ParityStep('f', TradeSide.buy, LocalDate(2026, 1, 7), amount: '5000'),
  ParityStep('pf', TradeSide.buy, LocalDate(2026, 1, 8), amount: '1500', note: 'January'),
  ParityStep(
    'x',
    TradeSide.buy,
    LocalDate(2026, 1, 10),
    quantity: '5',
    price: '120',
    charges: '605.40',
    actualMode: true,
  ),
  ParityStep('x', TradeSide.sell, LocalDate(2026, 2, 1), quantity: '12', price: '130.75', charges: '20'),
  ParityStep(
    'u',
    TradeSide.sell,
    LocalDate(2026, 2, 2),
    quantity: '5.5',
    price: '50',
    charges: '270',
    actualMode: true,
  ),
  ParityStep('f', TradeSide.sell, LocalDate(2026, 2, 3), amount: '2000', pnl: '-150.50'),
  ParityStep('x', TradeSide.sell, LocalDate(2026, 3, 1), quantity: '3', price: '90', charges: '5', note: 'Loss'),
  ParityStep('x', TradeSide.buy, LocalDate(2026, 3, 2), quantity: '2', price: '80', cashAccountId: 'bank'),
  ParityStep('f', TradeSide.sell, LocalDate(2026, 3, 3), amount: '1000', pnl: '75', charges: '10'),
];

/// The 0.5 Record trade form's parsing, copied verbatim from `trade_form.dart` before F5 replaced it.
TradeDraft legacyDraft(ParityStep step, Instrument inst) {
  final units = inst.mode != HoldingMode.amount;
  final q = units ? InvestmentDecimal.parseQuantity(step.quantity, wholeOnly: inst.kind == AssetKind.stock) : null;
  if (q is ParsedInvalid) throw StateError('Quantity: ${q.reason}');
  final p = units ? InvestmentDecimal.parsePrice(step.price) : null;
  if (units && p is! ParsedOk) throw StateError('Enter the price');
  final a = units ? null : rupeesToPaise(step.amount);
  if (!units && (a == null || a <= 0)) throw StateError('Enter the amount');
  final c = step.charges.trim().isEmpty && !step.actualMode ? 0 : rupeesToPaise(step.charges);
  if (c == null) throw StateError('Enter the charges');
  final brokerPnl = !units && step.side == TradeSide.sell ? signedRupeesToPaise(step.pnl) : null;
  if (!units && step.side == TradeSide.sell && brokerPnl == null) throw StateError("Enter the broker's profit or loss");
  return TradeDraft(
    instrumentId: inst.id,
    side: step.side,
    at: step.day.startOfDayEpochMs,
    quantity: q is ParsedOk ? q.value : null,
    price: p is ParsedOk ? p.value : null,
    amountPaise: a,
    charges: step.actualMode ? ChargesActualCash(c) : ChargesAmount(c),
    brokerPnlPaise: brokerPnl,
    cashAccountId: step.cashAccountId,
    note: step.note,
  );
}

OrbitData parityData() => Fixture().data;

InvestmentSnapshot parityStart() =>
    const InvestmentSnapshot(platforms: [parityPlatform], instruments: parityInstruments);

String _day(int ms) => LocalDate.fromEpochMs(ms).toString();
String? _plain(ExactDecimal? d) => d == null ? null : InvestmentDecimal.canonical(d);

Map<String, Object?> draftJson(TradeDraft d) => {
  'instrumentId': d.instrumentId,
  'side': d.side.code,
  'day': _day(d.at),
  'quantity': _plain(d.quantity),
  'price': _plain(d.price),
  'amountPaise': d.amountPaise,
  'charges': {'mode': d.charges is ChargesActualCash ? 'actual' : 'amount', 'paise': d.charges.paise},
  'brokerPnlPaise': d.brokerPnlPaise,
  'cashAccountId': d.cashAccountId,
  'note': d.note,
};

/// Replays [drafts] from [parityStart] and describes everything the ledger produced.
Map<String, Object?> replayParity(List<TradeDraft> drafts) {
  final fixture = Fixture();
  Book book = (parityStart(), parityData());
  for (final d in drafts) {
    book = fixture.apply(book, InvestmentLedger.planTrade(book.$1, book.$2, d, fixture.ids, 0));
  }
  final (s, data) = book;
  final holdings = Holdings.of(s);
  return {
    'drafts': [for (final d in drafts) draftJson(d)],
    'trades': [
      for (final t in s.trades)
        {
          'id': t.id,
          'instrumentId': t.instrumentId,
          'side': t.side.code,
          'day': _day(t.at),
          'seq': t.seq,
          'quantity': t.quantity,
          'price': t.price,
          'grossPaise': t.grossPaise,
          'chargesPaise': t.chargesPaise,
          'brokerPnlPaise': t.brokerPnlPaise,
          'cashAccountId': t.cashAccountId,
          'legs': [
            for (final l in t.legs) {'role': l.role.name, 'txId': l.txId, 'allocatedPaise': l.allocatedPaise},
          ],
        },
    ],
    'entries': [
      for (final tx in data.txs) {...Backup.txJson(tx), 'date': _day(tx.date)},
    ],
    'holdings': [
      for (final h in holdings)
        {
          'instrumentId': h.instrument.id,
          'quantity': _plain(h.quantity),
          'costPaise': h.costPaise,
          'chargesPaise': h.chargesPaise,
          'realisedPaise': h.realisedPaise,
          'open': h.open,
          'problem': h.problem,
          'lots': [
            for (final l in h.lots)
              {
                'buyTradeId': l.buyTradeId,
                'day': _day(l.at),
                'seq': l.seq,
                'quantity': _plain(l.quantity),
                'costPaise': l.costPaise,
                'chargesPaise': l.chargesPaise,
              },
          ],
          'sold': () {
            final sold = Holdings.sold(h);
            return {
              'soldQuantity': _plain(sold.soldQuantity),
              'soldPaise': sold.soldPaise,
              'soldCostPaise': sold.soldCostPaise,
              'realisedPaise': sold.realisedPaise,
            };
          }(),
        },
    ],
    'summary': () {
      final summary = Holdings.summary(holdings);
      return {'investedPaise': summary.investedPaise, 'count': summary.count};
    }(),
  };
}

List<TradeDraft> legacyDrafts() => [
  for (final step in paritySteps) legacyDraft(step, parityInstruments.firstWhere((i) => i.id == step.instrumentId)),
];
