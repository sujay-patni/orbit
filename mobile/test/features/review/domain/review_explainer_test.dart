// F4 "What changed" rules (D7) and payee keys (D6), PLAN.md tests 7 and 8. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/review/domain/merchant_key.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/review/domain/review_explainer.dart';

void main() {
  ReviewLine line(String label, int expense) =>
      ReviewLine(id: label, date: 0, label: label, categoryId: 'c', income: 0, expense: expense);
  CategoryRow row(String label, int current, int previous, [List<ReviewLine>? lines]) => CategoryRow(
    key: label.toLowerCase(),
    label: label,
    current: current,
    previous: previous,
    lines: lines ?? [line('Shop', current)],
  );
  String rupees(int minor) => '₹${minor ~/ 100}';

  group('thresholds', () {
    test('₹499 moves are ignored, ₹500 moves count (both well above 15%)', () {
      expect(ReviewExplainer.explain([row('A', 100000 + 49900, 100000)], {}), isEmpty);
      expect(ReviewExplainer.explain([row('A', 100000 + 50000, 100000)], {}), hasLength(1));
      expect(ReviewExplainer.explain([row('A', 1000 + 49900, 1000)], {}), hasLength(0));
      expect(ReviewExplainer.explain([row('A', 1000 + 50000, 1000)], {}), hasLength(1));
    });

    test('14.9% is ignored, 15% counts', () {
      expect(ReviewExplainer.explain([row('A', 1000000 + 149000, 1000000)], {}), isEmpty);
      expect(ReviewExplainer.explain([row('A', 1000000 + 150000, 1000000)], {}), hasLength(1));
      expect(ReviewExplainer.explain([row('A', 1000000 - 150000, 1000000)], {}).single.kind, ChangeKind.down);
    });

    test('new and gone categories need ₹500', () {
      expect(ReviewExplainer.explain([row('New', 49900, 0)], {}), isEmpty);
      expect(ReviewExplainer.explain([row('New', 50000, 0)], {}).single.kind, ChangeKind.added);
      expect(ReviewExplainer.explain([row('Gone', 0, 50000, [])], {}).single.kind, ChangeKind.gone);
    });

    test('at most five lines, largest change first', () {
      final rows = [for (var i = 1; i <= 7; i++) row('C$i', 100000 * i + 100000, 100000)];
      final out = ReviewExplainer.explain(rows, {});
      expect(out.map((c) => c.label), ['C7', 'C6', 'C5', 'C4', 'C3']);
    });
  });

  test('exact sentences', () {
    final up = ReviewExplainer.explain(
      [
        row('Food & dining', 1100000, 780000, [
          for (var i = 0; i < 9; i++) line('SWIGGY*10$i', 30000),
          line('Grocer', 830000),
        ]),
      ],
      {
        'food & dining': [line('Grocer', 780000)],
      },
    ).single;
    expect(up.percent, 41);
    expect(
      ReviewExplainer.sentence(up, rupees, 'September'),
      'Food & dining up ₹3200 (+41%) vs September, mostly SWIGGY (9 entries, ₹2700).',
    );
    final added = ReviewExplainer.explain([
      row('Travel', 780000, 0, [line('Goa flights', 780000)]),
    ], {}).single;
    expect(ReviewExplainer.sentence(added, rupees, 'September'), 'Travel ₹7800, new this month. 1 entry: Goa flights.');
    final down = ReviewExplainer.explain([row('Shopping', 450000, 690000)], {}).single;
    expect(ReviewExplainer.sentence(down, rupees, 'September'), 'Shopping down ₹2400 (−35%) vs September.');
    final gone = ReviewExplainer.explain([row('Rent', 0, 900000, [])], {}).single;
    expect(ReviewExplainer.sentence(gone, rupees, 'September'), 'Rent: nothing this month, ₹9000 in September.');
  });

  test('"mostly" only when one payee explains at least half the change', () {
    final spread = ReviewExplainer.explain(
      [
        row('Food', 200000, 100000, [line('A', 40000), line('B', 40000), line('C', 120000)]),
      ],
      {
        'food': [line('C', 100000)],
      },
    ).single;
    expect(spread.payee, isNull);
    final one = ReviewExplainer.explain(
      [
        row('Food', 200000, 100000, [line('A', 50000), line('C', 150000)]),
      ],
      {
        'food': [line('C', 100000)],
      },
    ).single;
    expect(one.payee, 'A');
  });

  test('merchant keys (D6)', () {
    expect(MerchantKey.of('SWIGGY*1234'), 'swiggy');
    expect(MerchantKey.of('  Swiggy   #88 '), 'swiggy');
    expect(MerchantKey.of('Uber 2026-10-03'), 'uber');
    expect(MerchantKey.of('7-Eleven'), '7-eleven');
    expect(MerchantKey.of('Big  Bazaar'), 'big bazaar');
    expect(MerchantKey.of(''), '');
    expect(MerchantKey.display('   '), MerchantKey.noTitle);
    expect(MerchantKey.display('1234'), '1234');
    expect(MerchantKey.display('Amazon Pay/9876'), 'Amazon Pay');
  });
}
