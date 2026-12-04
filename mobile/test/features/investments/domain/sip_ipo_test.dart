// Ported from SipIpoTest.kt, synthetic amounts in paise.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/ipo.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/sip.dart';

void main() {
  final monthly = SipPlan(
    id: 'sip1',
    start: LocalDate(2026, 1, 31),
    frequency: SipFrequency.monthly,
    amountPaise: 500000,
  );
  test('catch-up records each missed instalment once', () {
    final due = Sip.due(monthly, {}, LocalDate(2026, 4, 30));
    expect(due.map((o) => '${o.date}'), [
      '2026-01-31',
      '2026-02-28',
      '2026-03-31',
      '2026-04-30',
    ]);
    expect(due.every((o) => o.amountPaise == 500000), isTrue);
    expect(
      Sip.due(monthly, due.map((o) => o.key).toSet(), LocalDate(2026, 4, 30)),
      isEmpty,
    );
  });
  test(
    'month-end anchor does not drift',
    () => expect(Sip.dateAt(monthly, 2), LocalDate(2026, 3, 31)),
  );
  test('reversed occurrence is never recreated', () {
    expect(
      Sip.due(monthly, {
        Sip.key('sip1', LocalDate(2026, 1, 31)),
      }, LocalDate(2026, 2, 28)).map((o) => o.date),
      [LocalDate(2026, 2, 28)],
    );
  });
  test('not due before start, after end or while disabled', () {
    expect(Sip.due(monthly, {}, LocalDate(2026, 1, 30)), isEmpty);
    final ended = SipPlan(
      id: 'sip1',
      start: monthly.start,
      frequency: monthly.frequency,
      amountPaise: 500000,
      end: LocalDate(2026, 2, 28),
    );
    expect(Sip.due(ended, {}, LocalDate(2026, 12, 31)), hasLength(2));
    final disabled = SipPlan(
      id: 'sip1',
      start: monthly.start,
      frequency: monthly.frequency,
      amountPaise: 500000,
      active: false,
    );
    expect(Sip.due(disabled, {}, LocalDate(2026, 12, 31)), isEmpty);
  });
  test('catch-up is capped', () {
    final daily = SipPlan(
      id: 'd',
      start: LocalDate(2020, 1, 1),
      frequency: SipFrequency.daily,
      amountPaise: 100,
    );
    expect(Sip.due(daily, {}, LocalDate(2026, 1, 1)), hasLength(Sip.maxPerRun));
  });
  test('amount change applies only to future occurrences', () {
    final recorded = Sip.due(
      monthly,
      {},
      LocalDate(2026, 2, 28),
    ).map((o) => o.key).toSet();
    final raised = SipPlan(
      id: 'sip1',
      start: monthly.start,
      frequency: monthly.frequency,
      amountPaise: 700000,
    );
    final next = Sip.due(raised, recorded, LocalDate(2026, 3, 31)).single;
    expect(next.amountPaise, 700000);
    expect(next.date, LocalDate(2026, 3, 31));
  });
  test('partial allotment waits for refund before closing', () {
    final events = <IpoStep>[
      const IpoApply(1, 0, 1500000),
      IpoAllot(2, 0, ExactDecimal.parse('50'), 500000),
    ];
    final partial = (Ipo.replay(events) as IpoReplayOk).state;
    expect(partial.outstandingPaise, 1000000);
    expect(partial.canClose, isFalse);
    final done = (Ipo.replay([
      ...events,
      const IpoRefund(3, 0, 1000000),
    ]) as IpoReplayOk).state;
    expect(done.outstandingPaise, 0);
    expect(done.canClose, isTrue);
  });
  test('cancelled application still needs the real refund', () {
    final state = (Ipo.replay([const IpoApply(1, 0, 1500000)]) as IpoReplayOk).state;
    expect(state.outstandingPaise, 1500000);
    expect(state.canClose, isFalse);
  });
  test('over-refund and over-allotment are refused', () {
    expect(
      Ipo.replay([const IpoApply(1, 0, 100), const IpoRefund(2, 0, 101)]),
      isA<IpoReplayInvalid>(),
    );
    expect(
      Ipo.replay([
        const IpoApply(1, 0, 100),
        IpoAllot(2, 0, ExactDecimal.one, 101),
      ]),
      isA<IpoReplayInvalid>(),
    );
  });
  test('IPO ledger legs conserve money', () {
    final legs = [
      ...Ipo.applyLegs('bank', 'ipo', 1500000),
      ...(Ipo.allotLegs('ipo', 'stocks', 500000) as PostingOk).legs,
      ...Ipo.refundLegs('ipo', 'bank', 1000000),
    ];
    expect(Posting.effectOn(legs, 'bank'), -500000);
    expect(Posting.effectOn(legs, 'ipo'), 0);
    expect(Posting.effectOn(legs, 'stocks'), 500000);
  });
}
