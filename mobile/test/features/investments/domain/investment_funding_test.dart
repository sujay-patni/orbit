// Ported from InvestmentFundingTest.kt; all ledgers synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/domain/investment_flows.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/sip.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

import '../fixture.dart';

void main() {
  late Fixture f;
  late Book initial;
  setUp(() {
    f = Fixture();
    initial = (
      f.empty.copyWith(
        platforms: [Fixture.platform.copyWith(mfFundingAccountId: 'bank')],
      ),
      f.data,
    );
  });
  TradeDraft buyFund([String? cash]) => TradeDraft(
    instrumentId: 'f',
    side: TradeSide.buy,
    at: 1000,
    amountPaise: 500000,
    cashAccountId: cash,
  );
  TradeDraft buyShare([String? cash]) => Fixture.units(TradeSide.buy, 1000, '2', '100', cash: cash);
  test('fund defaults to its own paying account', () {
    final st = f.trade(initial, buyFund());
    expect(st.$1.trades.single.cashAccountId, 'bank');
    expect(balances(st.$2.txs)['bank'], -500000);
    expect(balances(st.$2.txs)['wallet'], isNull);
  });
  test('shares still use platform funding', () {
    final st = f.trade(initial, buyShare());
    expect(st.$1.trades.single.cashAccountId, 'wallet');
    expect(balances(st.$2.txs)['wallet'], -20000);
  });
  test('fund falls back to platform funding', () {
    final st = f.trade(f.initial, buyFund());
    expect(st.$1.trades.single.cashAccountId, 'wallet');
  });
  test('trade can override default funding', () {
    final st = f.trade(initial, buyFund('other'));
    expect(st.$1.trades.single.cashAccountId, 'other');
    expect(balances(st.$2.txs)['other'], -500000);
  });
  test(
    'fund paying account counts as used',
    () => expect(initial.$1.platforms.single.accountIds, contains('bank')),
  );
  test('SIP uses fund paying account', () {
    const sip = SipSchedule(
      id: 'sip',
      instrumentId: 'f',
      frequency: SipFrequency.monthly,
      start: '2026-01-31',
      amountPaise: 300000,
    );
    final withSip = f.apply(
      initial,
      InvestmentFlows.planSaveSip(initial.$1, initial.$2, sip),
    );
    final st = f.apply(
      withSip,
      InvestmentFlows.planDueSips(
        withSip.$1,
        withSip.$2,
        LocalDate(2026, 1, 31),
        f.ids,
        0,
      ),
    );
    expect(st.$1.trades.single.cashAccountId, 'bank');
  });
  test('moving purchase keeps entry IDs and notes', () {
    final recorded = f.trade(initial, buyFund('wallet'));
    final t = recorded.$1.trades.single;
    final noted = (
      recorded.$1,
      recorded.$2.copyWith(
        txs: recorded.$2.txs.map((t) => t.copyWith(note: 'mine')).toList(),
      ),
    );
    final st = f.apply(
      noted,
      InvestmentFlows.planChangeCashAccount(
        noted.$1,
        noted.$2,
        t.id,
        'bank',
        5,
      ),
    );
    final b = balances(st.$2.txs);
    expect(b['bank'], -500000);
    expect(b['wallet'] ?? 0, 0);
    expect(b['mf'], 500000);
    expect(st.$1.trades.single.cashAccountId, 'bank');
    expect(
      st.$2.txs.map((t) => t.id).toSet(),
      t.legs.map((l) => l.txId).toSet(),
    );
    expect(st.$2.txs.every((t) => t.note == 'mine'), isTrue);
    expect(InvestmentLedger.validate(st.$1, st.$2), isEmpty);
  });
  test(
    'moving sale changes proceeds and charges but preserves holding cost',
    () {
      var st = f.trade(initial, buyShare('wallet'));
      st = f.trade(
        st,
        Fixture.units(
          TradeSide.sell,
          2000,
          '2',
          '150',
          fee: 1000,
          cash: 'wallet',
        ),
      );
      final sale = st.$1.trades.singleWhere((t) => t.side == TradeSide.sell);
      final before = balances(st.$2.txs);
      st = f.apply(
        st,
        InvestmentFlows.planChangeCashAccount(st.$1, st.$2, sale.id, 'bank', 5),
      );
      final after = balances(st.$2.txs);
      expect(after['bank'], 29000);
      expect(after['wallet'] ?? 0, (before['wallet'] ?? 0) - 29000);
      expect(after['stocks'], before['stocks']);
      expect(InvestmentLedger.validate(st.$1, st.$2), isEmpty);
    },
  );
  test('moving to same account or unknown trade is refused', () {
    final st = f.trade(initial, buyFund());
    final id = st.$1.trades.single.id;
    expect(
      InvestmentFlows.planChangeCashAccount(st.$1, st.$2, id, 'bank', 5),
      isA<PlanFailed>(),
    );
    expect(
      InvestmentFlows.planChangeCashAccount(st.$1, st.$2, 'nope', 'wallet', 5),
      isA<PlanFailed>(),
    );
  });
  test('trashed trade cannot change funding', () {
    final st = f.trade(initial, buyFund());
    final t = st.$1.trades.single;
    expect(
      InvestmentFlows.planChangeCashAccount(
        st.$1.copyWith(trades: [t.copyWith(trashed: true)]),
        st.$2,
        t.id,
        'wallet',
        5,
      ),
      isA<PlanFailed>(),
    );
  });
}
