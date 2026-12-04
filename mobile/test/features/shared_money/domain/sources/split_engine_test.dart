// F4 split engine (0.6 F4 PLAN §4, §10 tests 1–6), synthetic amounts only.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/domain/sources/split_engine.dart';

void main() {
  void rejects(void Function() f, [String? message]) => expect(
    f,
    throwsA(isA<RuleViolation>().having((e) => e.message, 'message', message ?? isNotEmpty)),
  );

  group('equal', () {
    test('100.00 among 3: You (first) take the leftover unit', () {
      expect(SplitEngine.split(10000, SplitMethod.equal, [1, 1, 1]), [3334, 3333, 3333]);
    });
    test('fewer units than people gives zeros (flagged for a warning)', () {
      expect(SplitEngine.split(1, SplitMethod.equal, [1, 1, 1]), [1, 0, 0]);
      expect(SplitEngine.equalHasZero(1, 3), isTrue);
      expect(SplitEngine.equalHasZero(3, 3), isFalse);
    });
    test('two leftover units go to the first two in display order', () {
      expect(SplitEngine.split(10001 + 1, SplitMethod.equal, [1, 1, 1, 1]), [2501, 2501, 2500, 2500]);
    });
    test('one person takes it all', () => expect(SplitEngine.split(999, SplitMethod.equal, [1]), [999]));
  });

  group('exact', () {
    test('sum equal to the total passes unchanged', () {
      expect(SplitEngine.split(10000, SplitMethod.exact, [5000, 2500, 2500]), [5000, 2500, 2500]);
      expect(SplitEngine.split(10000, SplitMethod.exact, [10000, 0]), [10000, 0]);
    });
    test('sum short or over is refused with the difference available', () {
      rejects(() => SplitEngine.split(10000, SplitMethod.exact, [5000, 2500]), 'Assign the rest of the amount.');
      rejects(
        () => SplitEngine.split(10000, SplitMethod.exact, [5000, 5001]),
        'The amounts add up to more than the total.',
      );
      expect(SplitEngine.exactLeft(10000, [5000, 2500]), 2500);
      expect(SplitEngine.exactLeft(10000, [5000, 5001]), -1);
    });
    test('negative refused', () => rejects(() => SplitEngine.split(100, SplitMethod.exact, [150, -50])));
  });

  group('percent', () {
    test('33.33 / 33.33 / 33.34 of 100.00 is exact', () {
      expect(SplitEngine.split(10000, SplitMethod.percent, [3333, 3333, 3334]), [3333, 3333, 3334]);
    });
    test('rounding by largest remainder', () {
      // 33.33% of 1.00 = 33.33 → 33; 66.67% → 66.67 → 67.
      expect(SplitEngine.split(100, SplitMethod.percent, [3333, 6667]), [33, 67]);
      // 50/50 of an odd amount: tie goes to the first.
      expect(SplitEngine.split(101, SplitMethod.percent, [5000, 5000]), [51, 50]);
    });
    test('not 100% refused', () {
      rejects(() => SplitEngine.split(10000, SplitMethod.percent, [5000, 4999]), 'Percentages must add up to 100%.');
      expect(SplitEngine.percentLeft([5000, 4999]), 1);
    });
    test('typed percentages become basis points', () {
      expect(SplitEngine.percentToBasisPoints('33.33'), 3333);
      expect(SplitEngine.percentToBasisPoints('12.5'), 1250);
      expect(SplitEngine.percentToBasisPoints('100'), 10000);
      expect(SplitEngine.percentToBasisPoints('50 %'), 5000);
      expect(SplitEngine.percentToBasisPoints('100.01'), isNull);
      expect(SplitEngine.percentToBasisPoints('1.234'), isNull);
      expect(SplitEngine.percentToBasisPoints('-1'), isNull);
      expect(SplitEngine.percentToBasisPoints('abc'), isNull);
      expect(SplitEngine.basisPointsText(3333), '33.33');
      expect(SplitEngine.basisPointsText(1250), '12.5');
      expect(SplitEngine.basisPointsText(5000), '50');
    });
  });

  group('shares', () {
    test('1:2:3 of 10.00 → 1.67, 3.33, 5.00', () {
      expect(SplitEngine.split(1000, SplitMethod.shares, [1, 2, 3]), [167, 333, 500]);
    });
    test('zero shares refused (leave the person out instead)', () {
      rejects(
        () => SplitEngine.split(1000, SplitMethod.shares, [1, 0]),
        'Give everyone at least 1 share, or leave them out.',
      );
    });
  });

  test('ties are broken by display order and the result is deterministic', () {
    final a = SplitEngine.split(10, SplitMethod.shares, [1, 1, 1]);
    final b = SplitEngine.split(10, SplitMethod.shares, [1, 1, 1]);
    expect(a, [4, 3, 3]);
    expect(b, a);
  });

  test('no participants or no amount refused', () {
    rejects(() => SplitEngine.split(100, SplitMethod.equal, []));
    rejects(() => SplitEngine.split(0, SplitMethod.equal, [1]));
    rejects(() => SplitEngine.split(-5, SplitMethod.equal, [1]));
  });

  test('overflow guard: huge totals refused, never wrap', () {
    rejects(() => SplitEngine.split(SplitEngine.maxTotal + 1, SplitMethod.equal, [1, 1]), SplitEngine.tooLarge);
    rejects(() => SplitEngine.split(9223372036854775807, SplitMethod.percent, [5000, 5000]), SplitEngine.tooLarge);
    rejects(() => SplitEngine.split(1000, SplitMethod.shares, [SplitEngine.maxShareCount + 1, 1]));
    // The largest allowed total with the largest weights still computes exactly.
    final big = SplitEngine.split(SplitEngine.maxTotal, SplitMethod.shares, [SplitEngine.maxShareCount, 1, 1]);
    expect(big.fold(0, (a, b) => a + b), SplitEngine.maxTotal);
    expect(SplitEngine.exactLeft(10, [SplitEngine.maxTotal + 5]), -SplitEngine.maxTotal);
  });

  test('property: Σ = total, each ≥ 0 and within 1 unit of the exact rational share', () {
    final random = Random(20261124);
    for (var run = 0; run < 2000; run++) {
      final n = 1 + random.nextInt(8);
      final total = 1 + random.nextInt(random.nextBool() ? 1000 : 100000000);
      final method = [SplitMethod.equal, SplitMethod.percent, SplitMethod.shares][random.nextInt(3)];
      final List<int> weights;
      switch (method) {
        case SplitMethod.equal:
          weights = List.filled(n, 1);
        case SplitMethod.shares:
          weights = [for (var i = 0; i < n; i++) 1 + random.nextInt(20)];
        case SplitMethod.percent:
          final cuts = [for (var i = 0; i < n - 1; i++) random.nextInt(SplitEngine.fullPercent + 1)]..sort();
          weights = [
            for (var i = 0; i < n; i++) (i == n - 1 ? SplitEngine.fullPercent : cuts[i]) - (i == 0 ? 0 : cuts[i - 1]),
          ];
        case SplitMethod.exact:
          throw StateError('not generated');
      }
      final shares = SplitEngine.split(total, method, weights);
      expect(shares.length, n);
      expect(shares.fold(0, (a, b) => a + b), total);
      final sum = weights.fold(0, (a, b) => a + b);
      for (var i = 0; i < n; i++) {
        expect(shares[i], greaterThanOrEqualTo(0));
        // |share − total·w/sum| < 1  ⇔  |share·sum − total·w| < sum
        expect((shares[i] * sum - total * weights[i]).abs(), lessThan(sum));
      }
      expect(SplitEngine.split(total, method, weights), shares, reason: 'deterministic');
    }
  });
}
