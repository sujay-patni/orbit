// Compares the Dart port with answers the previous Orbit release produced (app/src/test/.../CoreGoldenExport.kt,
// written to test/golden/core.json). Run with TZ=Asia/Kolkata, the zone the answers were made in.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/domain/amount_calculator.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

double? _d(Object? v) => v == null ? null : double.parse(v as String);

void main() {
  final golden = jsonDecode(File('test/golden/core.json').readAsStringSync()) as Map<String, dynamic>;
  List<Map<String, dynamic>> cases(String k) => (golden[k] as List).cast<Map<String, dynamic>>();

  setUpAll(() {
    final offset = DateTime(2026, 11, 5).timeZoneOffset;
    if (offset != const Duration(hours: 5, minutes: 30)) {
      fail('Run golden tests with TZ=Asia/Kolkata (local offset is $offset)');
    }
  });

  test('amount expressions', () {
    for (final c in cases('amount')) {
      expect(evaluateAmount(c['in'] as String), c['out'], reason: 'evaluateAmount("${c['in']}")');
    }
  });

  test('calculator display', () {
    for (final c in cases('calculator')) {
      expect(evaluateCalculator(c['in'] as String), c['out'], reason: 'evaluateCalculator("${c['in']}")');
    }
  });

  test('currency conversion', () {
    for (final c in cases('convert')) {
      int? actual;
      try {
        actual = convertMinor(c['minor'] as int, _d(c['from'])!, _d(c['to'])!);
      } catch (_) {
        actual = null;
      }
      expect(actual, c['out'], reason: 'convertMinor(${c['minor']}, ${c['from']}, ${c['to']})');
    }
  });

  test('formatting', () {
    for (final c in cases('format')) {
      final m = c['minor'] as int;
      // Digit grouping comes from the platform's locale data: the phone (Android ICU) groups en-IN
      // as 1,23,456.78 while the desktop JVM that wrote the answers uses 123,456.78. Compare the rest
      // here; grouping is checked against Android's output in 'Indian grouping' below.
      String plain(String v) => v.replaceAll(',', '');
      expect(plain(money(m)), plain(c['money'] as String), reason: 'money($m)');
      expect(plain(money(m, 'USD')), plain(c['moneyUsd'] as String), reason: 'money($m, USD)');
      expect(plain(money(m, 'JPY')), plain(c['moneyJpy'] as String), reason: 'money($m, JPY)');
      expect(moneyShort(m), c['short'], reason: 'moneyShort($m)');
      expect(minorToInput(m), c['input'], reason: 'minorToInput($m)');
    }
    for (final c in cases('parse')) {
      expect(parseMoney(c['in'] as String), c['out'], reason: 'parseMoney("${c['in']}")');
    }
  });

  test('Indian grouping, as Android shows en-IN amounts', () {
    expect(money(0), '₹0.00');
    expect(money(99), '₹0.99');
    expect(money(100000), '₹1,000.00');
    expect(money(12345678), '₹1,23,456.78');
    expect(money(1234567890), '₹1,23,45,678.90');
    expect(money(-100000000000), '−₹1,00,00,00,000.00');
    expect(money(150, 'USD'), r'$1.50');
    expect(money(150, 'JPY'), 'JPY 1.50');
  });

  test('repeats', () {
    for (final c in cases('repeat')) {
      final start = c['start'] as int, f = c['frequency'] as String;
      expect(firstOccurrence(start, f), c['first'], reason: 'firstOccurrence($start, $f)');
      final next = <int>[];
      var p = start;
      for (var i = 0; i < 40; i++) {
        p = nextOccurrence(p, f);
        next.add(p);
      }
      expect(next, (c['next'] as List).cast<int>(), reason: 'nextOccurrence chain from $start, $f');
    }
  });

  test('installments', () {
    for (final c in cases('installments')) {
      final t = Tx(
        id: 't',
        type: c['type'] as String,
        date: c['date'] as int,
        accountId: 'a',
        toAccountId: c['type'] == TxType.transfer ? 'b' : null,
        amount: c['amount'] as int,
        toAmount: c['toAmount'] as int?,
        originalAmount: _d(c['originalAmount']),
        createdAt: 1,
        updatedAt: 1,
      );
      final parts = installmentParts(t, c['months'] as int, splitId: 's');
      final expected = (c['parts'] as List).cast<Map<String, dynamic>>();
      expect(parts.length, expected.length);
      for (var i = 0; i < parts.length; i++) {
        final p = parts[i], e = expected[i];
        final why = 'installment ${i + 1}/${c['months']} of $c';
        expect(p.date, e['date'], reason: why);
        expect(p.amount, e['amount'], reason: why);
        expect(p.toAmount, e['toAmount'], reason: why);
        expect(p.originalAmount, _d(e['originalAmount']), reason: why);
        expect(p.splitPart, e['splitPart'], reason: why);
      }
    }
  });

  test('periods', () {
    for (final c in cases('periods')) {
      final s = const Settings().copyWith(
        monthStartDay: c['startDay'] as int,
        monthStartWeekend: c['weekend'] as String,
        weekStart: c['weekStart'] as int,
        repeatTiming: c['repeatTiming'] as String,
      );
      final why = 'start ${c['startDay']} ${c['weekend']}';
      for (final m in (c['months'] as List).cast<Map<String, dynamic>>()) {
        final p = monthPeriod(YearMonth.parse(m['ym'] as String), s);
        expect('${p.start}..${p.endExclusive}', '${m['start']}..${m['end']}', reason: '$why month ${m['ym']}');
      }
      for (final y in (c['years'] as List).cast<Map<String, dynamic>>()) {
        final p = yearPeriod(y['year'] as int, s);
        expect('${p.start}..${p.endExclusive}', '${y['start']}..${y['end']}', reason: '$why year ${y['year']}');
      }
      for (final d in (c['dates'] as List).cast<Map<String, dynamic>>()) {
        final date = LocalDate.parse(d['date'] as String);
        expect(monthOf(date, s).toString(), d['monthOf'], reason: '$why monthOf $date');
        expect(weekPeriod(date, s).start.toString(), d['weekStart'], reason: '$why week of $date');
        expect(recurringCutoff(d['now'] as int, s), d['cutoff'], reason: '$why cutoff ${d['now']}');
      }
    }
  });

  test('card cycles', () {
    for (final c in cases('cards')) {
      final settle = c['settle'] as int, pay = c['pay'] as int;
      for (final d in (c['dates'] as List).cast<Map<String, dynamic>>()) {
        final date = LocalDate.parse(d['date'] as String);
        final cycle = cardCycle(date, settle);
        final why = 'settle $settle pay $pay date $date';
        expect('${cycle.start}..${cycle.endExclusive}', '${d['start']}..${d['end']}', reason: why);
        expect(cardCycleMonth(date, settle).toString(), d['month'], reason: why);
        expect(cardDueDate(cycle, pay).toString(), d['due'], reason: why);
      }
      for (final m in (c['months'] as List).cast<Map<String, dynamic>>()) {
        final p = cardCycleOfMonth(YearMonth.parse(m['ym'] as String), settle);
        expect(
          '${p.start}..${p.endExclusive}',
          '${m['start']}..${m['end']}',
          reason: 'settle $settle month ${m['ym']}',
        );
      }
    }
  });
}
