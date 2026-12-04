// F4 Home card (PLAN.md 5.5, test 12). Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/review/data/monthly_review_engine.dart';
import 'package:orbit/features/review/data/review_sources.dart';
import 'package:orbit/features/review/presentation/review_home_card.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../review_test_fixtures.dart';

void main() {
  final asOf = LocalDate(2026, 11, 3);
  final s = ledger([
    tx('salary', TxType.income, 12000000, '2026-10-01', category: 'salary'),
    tx('fly', TxType.expense, 780000, '2026-10-20', category: 'travel', note: 'Goa flights'),
    tx('lunch', TxType.expense, 40000, '2026-10-21', category: 'food', note: 'Lunch'),
  ]);
  HomeCardState card(ReviewInputs input) =>
      ReviewHomeCard.stateOf(MonthlyReviewEngine.build(YearMonth(2026, 10), input), asOf);

  test('the source matches the Home contract row', () {
    final source = ReviewHomeCard.source;
    expect(source.id, 'monthly-review');
    expect(source.hasCard, isTrue);
    expect(source.practice, isFalse);
    expect((source.open as PushRoute).route, 'monthly-review');
  });

  test('ready: spending, left over and the top change, amounts only as values', () {
    final ready = card(inputs(s)) as HomeCardReady;
    expect(ready.asOf, asOf);
    expect(ready.attention, isEmpty);
    expect(ready.lines.map((l) => l.label), ['Your spending', 'Left over', 'Travel, new']);
    expect(ready.lines.first.note, 'October');
    expect([for (final l in ready.lines) (l.value as HomeAmount).minor], [820000, 12000000 - 820000, 780000]);
    for (final l in ready.lines) {
      expect(l.label, isNot(matches(RegExp(r'\d'))), reason: 'amounts never appear in text');
      expect(l.note ?? '', isNot(matches(RegExp(r'\d'))));
    }
  });

  test('loading and unavailable map from the engine; never NotSetUp', () {
    expect(card(inputs(s, legs: const LegsLoading())), isA<HomeCardLoading>());
    final unavailable = card(inputs(s, legs: const LegsUnavailable('Investment entries need review.')));
    expect((unavailable as HomeCardUnavailable).reason, 'Investment entries need review.');
    expect(card(inputs(ledger(const []))), isA<HomeCardReady>());
  });

  test('an over-spent month marks Left over as bad', () {
    final over = ledger([tx('big', TxType.expense, 50000, '2026-10-05', category: 'shop')]);
    final ready = card(inputs(over)) as HomeCardReady;
    expect(ready.lines[1].tone, HomeTone.bad);
  });

  test('the day timer waits until just after the next local midnight', () {
    expect(untilNextDay(DateTime(2026, 11, 10, 23, 59, 59)), const Duration(seconds: 2));
    expect(untilNextDay(DateTime(2026, 11, 10)), const Duration(days: 1, seconds: 1));
    expect(untilNextDay(DateTime(2026, 12, 31, 12)), const Duration(hours: 12, seconds: 1));
  });
}
