import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';

class SharedCurrencySummary {
  const SharedCurrencySummary(
    this.currency,
    this.toReceive,
    this.toPay,
    this.pendingClaims,
  );
  final String currency;
  final int toReceive, toPay, pendingClaims;
  @override
  bool operator ==(Object other) =>
      other is SharedCurrencySummary &&
      other.currency == currency &&
      other.toReceive == toReceive &&
      other.toPay == toPay &&
      other.pendingClaims == pendingClaims;
  @override
  int get hashCode => Object.hash(currency, toReceive, toPay, pendingClaims);
}

sealed class SharedSummary {
  const SharedSummary();

  /// No FX conversion, direction netting or inferred legacy debt.
  static SharedSummary from(
    SharedLoadState load,
    LocalDate asOf,
    LedgerReadiness readiness,
  ) {
    if (load is SharedLoading || readiness != LedgerReadiness.ready) {
      return const SummaryLoading();
    }
    if (load is! SharedReady) {
      return const SummaryUnavailable('Shared amounts need integrity review.');
    }
    try {
      validateSharedSnapshot(load.snapshot, load.ledger);
      final groups = groupByOrdered(
        SharedEngine.outstanding(
          load.snapshot,
          through: asOf.plusDays(1).startOfDayEpochMs - 1,
        ),
        (r) => r.currency,
      );
      final currencies = groups.keys.toList()..sort();
      return SummaryReady(asOf, [
        for (final currency in currencies)
          (() {
            final rows = groups[currency]!;
            int sum(DebtDirection direction) =>
                rows.where((r) => r.direction == direction).fold(0, (a, r) => addExact(a, r.recoverable));
            return SharedCurrencySummary(
              currency,
              sum(DebtDirection.receive),
              sum(DebtDirection.pay),
              rows.fold(0, (a, r) => addExact(a, r.pending)),
            );
          })(),
      ]);
    } catch (_) {
      return const SummaryUnavailable(
        'Shared amounts could not be calculated safely.',
      );
    }
  }
}

class SummaryLoading extends SharedSummary {
  const SummaryLoading();
}

class SummaryReady extends SharedSummary {
  const SummaryReady(this.asOf, this.currencies);
  final LocalDate asOf;
  final List<SharedCurrencySummary> currencies;
}

class SummaryUnavailable extends SharedSummary {
  const SummaryUnavailable(this.message);
  final String message;
}
