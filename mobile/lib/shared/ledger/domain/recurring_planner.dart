import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/seed_currency.dart';
import 'package:orbit/shared/ledger/domain/amount_calculator.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

/// Due recurring entries. Normal generation and restore preview
/// both use this one planner.
class DueRecurringPlan {
  const DueRecurringPlan(this.transactions, this.schedules);
  final List<Tx> transactions;
  final List<Recurring> schedules;

  OrbitData applyTo(OrbitData data) {
    final byId = {for (final s in schedules) s.id: s};
    return data.copyWith(
      txs: [...data.txs, ...transactions],
      recurring: [for (final r in data.recurring) byId[r.id] ?? r],
    );
  }
}

DueRecurringPlan planDueRecurring(OrbitData data, int until, int now, {String Function()? idFactory}) {
  final makeId = idFactory ?? newId;
  final transactions = <Tx>[];
  final schedules = <Recurring>[];
  final currencies = data.currencies;
  final mainCurrency = currencies.where((c) => c.main).firstOrNull?.code ?? SeedCurrency.code;
  final accounts = {for (final a in data.accounts) a.id: a};
  final rates = {for (final c in currencies) c.code: c.main ? 1.0 : c.rate};
  for (final r in data.recurring.where((r) => r.active && r.nextDate <= until)) {
    var next = r.nextDate;
    final created = <Tx>[];
    final acctCur = accounts[r.accountId]?.currency ?? mainCurrency;
    final amount = r.currency == null || r.currency == acctCur
        ? r.amount
        : convertMinor(r.amount, rates[r.currency] ?? 1.0, rates[acctCur] ?? 1.0);
    final toCur = accounts[r.toAccountId]?.currency;
    final received = r.type == TxType.transfer && toCur != null && toCur != acctCur
        ? convertMinor(amount, rates[acctCur] ?? 1.0, rates[toCur] ?? 1.0)
        : null;
    while (next <= until && (r.endDate == null || next <= r.endDate!) && created.length < 400) {
      created.add(
        Tx(
          id: makeId(),
          type: r.type,
          date: LocalDate.fromEpochMs(next).startOfDayEpochMs,
          accountId: r.accountId,
          toAccountId: r.toAccountId,
          amount: amount,
          toAmount: received,
          categoryId: r.categoryId,
          note: r.note,
          description: r.description,
          currency: r.currency != acctCur ? r.currency : null,
          originalAmount: r.currency != null && r.currency != acctCur ? r.amount / 100.0 : null,
          recurringId: r.id,
          tags: r.tags,
          createdAt: now,
          updatedAt: now,
        ),
      );
      next = nextOccurrence(next, r.frequency);
    }
    transactions.addAll(created);
    final ended = r.endDate != null && next > r.endDate!;
    schedules.add(r.copyWith(nextDate: next, active: !ended));
  }
  return DueRecurringPlan(transactions, schedules);
}
