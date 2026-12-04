// Ported from InvestmentFlowsTest.kt. Synthetic accounts and money in paise.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_flows.dart';
import 'package:orbit/features/investments/domain/investment_guard.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/sip.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

import '../fixture.dart';

void main() {
  late Fixture f;
  const sip = SipSchedule(
    id: 'sip',
    instrumentId: 'f',
    frequency: SipFrequency.monthly,
    start: '2026-01-31',
    amountPaise: 500000,
  );
  setUp(() => f = Fixture());
  Book withSip() => f.apply(f.initial, InvestmentFlows.planSaveSip(f.empty, f.data, sip));
  Plan? due(Book st, String date) => InvestmentFlows.planDueSips(
    st.$1,
    st.$2,
    LocalDate.parse(date),
    f.ids,
    0,
  );
  test('catch-up creates unconfirmed amount-only SIP trades once', () {
    final start = withSip();
    final st = f.apply(start, due(start, '2026-03-31'));
    expect(st.$1.trades.map((t) => t.sipDate), [
      '2026-01-31',
      '2026-02-28',
      '2026-03-31',
    ]);
    expect(
      st.$1.trades.every(
        (t) => !t.confirmed && t.origin == TradeOrigin.sip && t.quantity == null,
      ),
      isTrue,
    );
    expect(balances(st.$2.txs)['mf'], 1500000);
    expect(InvestmentLedger.validate(st.$1, st.$2), isEmpty);
    expect(due(st, '2026-03-31'), isNull);
  });
  test('unchanged confirmation only marks confirmed', () {
    final start = withSip();
    final st = f.apply(start, due(start, '2026-01-31'));
    final r = InvestmentFlows.planConfirmSip(
      st.$1,
      st.$2,
      st.$1.trades.single.id,
      null,
      null,
      0,
      f.ids,
      0,
    ) as PlanOk;
    expect(r.snapshot.trades.single.confirmed, isTrue);
    expect(r.upsertTxs, isEmpty);
    expect(r.deleteTxIds, isEmpty);
  });
  test('corrected instalment is replaced without duplication', () {
    final start = withSip();
    final st = f.apply(start, due(start, '2026-01-31'));
    final t = st.$1.trades.single;
    final after = f.apply(
      st,
      InvestmentFlows.planConfirmSip(
        st.$1,
        st.$2,
        t.id,
        null,
        499000,
        1000,
        f.ids,
        0,
      ),
    );
    final fixed = after.$1.trades.single;
    expect(fixed.id, t.id);
    expect(fixed.sipDate, '2026-01-31');
    expect(fixed.confirmed, isTrue);
    expect(balances(after.$2.txs)['mf'], 499000);
    expect(balances(after.$2.txs)['wallet'], -500000);
    expect(InvestmentLedger.validate(after.$1, after.$2), isEmpty);
    expect(due(after, '2026-01-31'), isNull);
  });
  test('failed instalment is removed and never recreated', () {
    final start = withSip();
    final st = f.apply(start, due(start, '2026-02-28'));
    final first = st.$1.trades.firstWhere((t) => t.sipDate == '2026-01-31');
    final after = f.apply(
      st,
      InvestmentFlows.planReverseSip(st.$1, st.$2, first.id),
    );
    expect(after.$1.trades.map((t) => t.sipDate), ['2026-02-28']);
    expect(after.$1.sips.single.skipped, ['2026-01-31']);
    expect(due(after, '2026-02-28'), isNull);
    expect(InvestmentLedger.validate(after.$1, after.$2), isEmpty);
  });
  test('SIP requires an amount-only fund', () {
    const stockSip = SipSchedule(
      id: 'sip',
      instrumentId: 'x',
      frequency: SipFrequency.monthly,
      start: '2026-01-31',
      amountPaise: 500000,
    );
    expect(
      InvestmentFlows.planSaveSip(f.empty, f.data, stockSip),
      isA<PlanFailed>(),
    );
  });
  test('partial allotment then refund closes with conserved balances', () {
    var st = f.apply(
      f.initial,
      InvestmentFlows.planIpoApply(
        f.empty,
        f.data,
        'x',
        'bank',
        1500000,
        1,
        f.ids,
        0,
      ),
    );
    final id = st.$1.ipos.single.id;
    expect(InvestmentFlows.planIpoClose(st.$1, st.$2, id), isA<PlanFailed>());
    st = f.apply(
      st,
      InvestmentFlows.planIpoAllot(
        st.$1,
        st.$2,
        id,
        2,
        ExactDecimal.parse('10'),
        ExactDecimal.parse('500'),
        f.ids,
        0,
      ),
    );
    expect(
      InvestmentFlows.ipoState(st.$1, st.$1.ipos.single)!.outstandingPaise,
      1000000,
    );
    expect(
      InvestmentFlows.planIpoRefund(st.$1, st.$2, id, 3, 1000001, f.ids, 0),
      isA<PlanFailed>(),
    );
    st = f.apply(
      st,
      InvestmentFlows.planIpoRefund(st.$1, st.$2, id, 3, 1000000, f.ids, 0),
    );
    st = f.apply(st, InvestmentFlows.planIpoClose(st.$1, st.$2, id));
    expect(st.$1.ipos.single.closed, isTrue);
    final b = balances(st.$2.txs);
    expect(b['bank'], -500000);
    expect(b['ipo'] ?? 0, 0);
    expect(b['stocks'], 500000);
    expect(InvestmentLedger.validate(st.$1, st.$2), isEmpty);
    expect(
      Holdings.of(st.$1).singleWhere((h) => h.instrument.id == 'x').quantity!.compareTo(ExactDecimal.parse('10')),
      0,
    );
  });
  test('over-allotment is refused', () {
    final st = f.apply(
      f.initial,
      InvestmentFlows.planIpoApply(
        f.empty,
        f.data,
        'x',
        'bank',
        100000,
        1,
        f.ids,
        0,
      ),
    );
    expect(
      InvestmentFlows.planIpoAllot(
        st.$1,
        st.$2,
        st.$1.ipos.single.id,
        2,
        ExactDecimal.parse('3'),
        ExactDecimal.parse('500'),
        f.ids,
        0,
      ),
      isA<PlanFailed>(),
    );
  });
  test('IPO entries cannot be deleted independently', () {
    final st = f.apply(
      f.initial,
      InvestmentFlows.planIpoApply(
        f.empty,
        f.data,
        'x',
        'bank',
        100000,
        1,
        f.ids,
        0,
      ),
    );
    expect(
      InvestmentGuard.trashIssue(st.$1, [st.$2.txs.single.id]),
      InvestmentGuard.deleteMessage,
    );
    expect(
      InvestmentLedger.validate(st.$1, st.$2.copyWith(txs: [])),
      isNotEmpty,
    );
  });
  test('IPO requires a mapped IPO account', () {
    final noIpo = f.empty.copyWith(
      platforms: [Fixture.platform.copyWith(ipoAccountId: null)],
    );
    expect(
      InvestmentFlows.planIpoApply(
        noIpo,
        f.data,
        'x',
        'bank',
        100,
        1,
        f.ids,
        0,
      ),
      isA<PlanFailed>(),
    );
  });
}
