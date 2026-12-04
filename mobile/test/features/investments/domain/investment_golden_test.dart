// Expected results come from an independently generated fixture.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/fifo.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/sip.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

void main() {
  final golden = jsonDecode(
    File('test/golden/investments.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  List<Map<String, dynamic>> rows(Map<String, dynamic> c, String key) => (c[key] as List).cast<Map<String, dynamic>>();
  String? plain(ExactDecimal? d) => d?.toPlainString();
  test('rounding preserves saturation, ties and large integral doubles', () {
    for (final c in rows(golden, 'rounding')) {
      expect(roundHalfUp(double.parse(c['input'] as String)), c['result']);
    }
  });
  test('month comparison retains signed 32-bit narrowing', () {
    const bank = Account(id: 'bank', name: 'Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
    for (final c in rows(golden, 'monthComparisons')) {
      final state = LedgerView(
        accounts: [bank],
        txs: [
          Tx(
            id: 'previous',
            type: TxType.expense,
            date: LocalDate(2026, 9, 5).startOfDayEpochMs,
            accountId: 'bank',
            amount: 1,
            createdAt: 0,
            updatedAt: 0,
          ),
          Tx(
            id: 'current',
            type: TxType.expense,
            date: LocalDate(2026, 10, 5).startOfDayEpochMs,
            accountId: 'bank',
            amount: c['amount'] as int,
            createdAt: 0,
            updatedAt: 0,
          ),
        ],
      );
      expect(state.monthSummary(YearMonth(2026, 10)).comparedToLastMonth, c['result']);
    }
  });
  test('300 randomized FIFO histories match reference lots and allocations', () {
    for (final c in rows(golden, 'fifo')) {
      final events = <FifoEvent>[
        for (final e in rows(c, 'events'))
          if (e['kind'] == 'buy')
            FifoBuy(
              e['id'] as String,
              e['at'] as int,
              e['seq'] as int,
              ExactDecimal.parse(e['quantity'] as String),
              e['cost'] as int,
              e['charges'] as int,
            )
          else
            FifoSell(e['id'] as String, e['at'] as int, e['seq'] as int, ExactDecimal.parse(e['quantity'] as String)),
      ];
      final r = Fifo.replay(events);
      switch (r) {
        case FifoInvalid(:final reason):
          expect(c['result'], 'invalid');
          expect(reason, c['reason']);
        case FifoOversold():
          expect(c['result'], 'oversold');
          expect(r.sellTradeId, c['id']);
          expect(plain(r.requested), c['requested']);
          expect(plain(r.available), c['available']);
        case FifoOk():
          expect(c['result'], 'ok');
          expect(plain(r.quantity), c['quantity']);
          expect(r.costPaise, c['cost']);
          expect(r.chargesPaise, c['charges']);
          expect(plain(Fifo.averagePrice(r)), c['average']);
          expect(
            plain(Fifo.averagePrice(r, includeCharges: true)),
            c['averageWithCharges'],
          );
          expect([
            for (final l in r.lots)
              {
                'id': l.buyTradeId,
                'at': l.at,
                'seq': l.seq,
                'quantity': plain(l.quantity),
                'cost': l.costPaise,
                'charges': l.chargesPaise,
              },
          ], c['lots']);
          expect([
            for (final s in r.sales)
              {
                'id': s.sellTradeId,
                'cost': s.costPaise,
                'allocations': [
                  for (final a in s.allocations)
                    {
                      'id': a.buyTradeId,
                      'quantity': plain(a.quantity),
                      'cost': a.costPaise,
                      'charges': a.chargesPaise,
                    },
                ],
              },
          ], c['sales']);
      }
    }
  });
  test('600 randomized purchase and sale postings match the reference', () {
    for (final c in rows(golden, 'posting')) {
      final charges = c['actual'] == 1 ? ChargesActualCash(c['paid'] as int) : ChargesAmount(c['paid'] as int);
      final r = c['sell'] == 1
          ? Posting.sell('stocks', 'wallet', c['gross'] as int, c['cost'] as int, charges)
          : Posting.buy('wallet', 'stocks', c['gross'] as int, charges);
      switch (r) {
        case PostingInvalid(:final reason):
          expect(c['result'], 'invalid');
          expect(reason, c['reason']);
        case PostingOk():
          expect(c['result'], 'ok');
          expect(r.chargesPaise, c['charges']);
          expect(r.netCashPaise, c['netCash']);
          expect(Posting.effectOn(r.legs, 'wallet'), c['wallet']);
          expect(Posting.effectOn(r.legs, 'stocks'), c['stocks']);
          expect([
            for (final l in r.legs)
              {
                'role': l.role.code,
                'type': l.type,
                'account': l.accountId,
                'to': l.toAccountId,
                'amount': l.amountPaise,
              },
          ], c['legs']);
      }
    }
  });
  test(
    '500 investment decimals preserve canonical values, rounding and overflow',
    () {
      for (final c in rows(golden, 'decimals')) {
        final q = ExactDecimal.parse(c['quantity'] as String), p = ExactDecimal.parse(c['price'] as String);
        expect(InvestmentDecimal.canonical(q), c['canonical']);
        if (c['result'] == 'overflow') {
          expect(
            () => InvestmentDecimal.grossPaise(q, p),
            throwsA(isA<ArithmeticException>()),
          );
        } else {
          expect(
            InvestmentDecimal.grossPaise(q, p),
            c['gross'],
            reason: '${c['quantity']} × ${c['price']}',
          );
        }
      }
    },
  );
  test(
    '100 anchored SIP schedules match reference catch-up and duplicate skipping',
    () {
      for (final c in rows(golden, 'sips')) {
        final schedule = SipPlan(
          id: c['id'] as String,
          start: LocalDate.parse(c['start'] as String),
          frequency: SipFrequency.fromCode(c['frequency'] as String),
          amountPaise: c['amount'] as int,
        );
        final due = Sip.due(
          schedule,
          rows(c, 'existing').map((e) => e['key'] as String).toSet(),
          LocalDate.parse(c['today'] as String),
        );
        expect([
          for (final o in due) {'key': o.key, 'date': '${o.date}', 'amount': o.amountPaise},
        ], c['due']);
      }
    },
  );
}
