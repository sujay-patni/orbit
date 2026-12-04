import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/investments/investments.dart'
    show InvestmentLedger, InvestmentLegs, InvestmentLegsLoading, InvestmentLegsState;
import 'package:orbit/features/shared_money/domain/personal_report_inputs.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/trading/trading.dart' show TradingRecords;
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

/// A typed reporting row, never a fabricated ledger transaction.
class PersonalReportEntry {
  const PersonalReportEntry(
    this.id,
    this.date,
    this.categoryId,
    this.label,
    this.flow,
    this.sourceTxId,
    this.itemId, {
    this.source,
    this.originalDate,
    this.createdAt,
    this.addedLate,
  });
  final String id, label;
  final int date;
  final String? categoryId, sourceTxId, itemId;
  final Flow flow;
  final String? source;

  /// Original bill date in epoch milliseconds when its own-share month was overridden.
  final int? originalDate;

  /// Legacy virtual 0.4 rows did not store creation time; null explicitly means unknown.
  final int? createdAt;

  /// Whether creation was at/after the end of this row's configured monthly period; unknown if no timestamp.
  final bool? addedLate;
}

sealed class PersonalReport {
  const PersonalReport();
}

class PersonalLoading extends PersonalReport {
  const PersonalLoading();
}

class PersonalReady extends PersonalReport {
  const PersonalReady(
    this.entries,
    this.currency, {
    this.ledger,
    this.generation,
    this.excludedTxIds = const {},
    this.excludedEntries = const [],
    this.investmentLegs,
    this.tradingTxIds = const {},
  });
  final List<PersonalReportEntry> excludedEntries;
  final InvestmentLegs? investmentLegs;
  final Set<String> tradingTxIds;
  final Set<String> excludedTxIds;
  final LedgerView? ledger;
  final int? generation;
  final List<PersonalReportEntry> entries;
  final String currency;
}

class PersonalUnavailable extends PersonalReport {
  const PersonalUnavailable(this.message);
  final String message;
}

abstract final class SharedReports {
  static PersonalReport personal(
    LedgerView s,
    SharedLoadState load, {
    SourcesLoadState sources = const SourcesLoading(),
    InvestmentLegsState legs = const InvestmentLegsLoading(),
    TradingOwnedState trading = const TradingOwnedLoading(),
    int? generation,
  }) {
    if (!s.loaded ||
        load is SharedLoading ||
        sources is SourcesLoading ||
        legs is InvestmentLegsLoading ||
        trading is TradingOwnedLoading) {
      return const PersonalLoading();
    }
    if (load is! SharedReady) {
      return const PersonalUnavailable('Personal spending is unavailable until shared records are reviewed.');
    }
    if (sources is! SourcesReady || legs is! PersonalInvestmentsReady || trading is! TradingOwnedReady) {
      return const PersonalUnavailable(
        'Shared, investment or trading records need review before personal spending is available.',
      );
    }
    try {
      final data = load.snapshot;
      require(
        sameReportLedger(
          load.ledger,
          OrbitData(
            groups: s.groups,
            accounts: s.accounts,
            categories: s.categories,
            txs: s.txs,
            recurring: s.recurring,
            currencies: s.currencies,
            tags: s.tags,
            budgets: s.budgets,
            bookmarks: s.bookmarks,
            memos: s.memos,
          ),
        ),
        'Refreshing personal spending after a ledger change…',
      );
      final expectedGeneration = generation ?? load.generation;
      for (final (ledger, ownerGeneration) in [
        (load.ledger, load.generation),
        (sources.ledger, sources.generation),
        (legs.ledger, legs.generation),
        (trading.ledger, trading.generation),
      ]) {
        require(
          ownerGeneration == expectedGeneration && sameReportLedger(ledger, load.ledger),
          'Refreshing personal spending after the data changed…',
        );
      }
      require(
        InvestmentLedger.validate(legs.snapshot, load.ledger).isEmpty,
        'Investment records do not match the ledger. Review Investments.',
      );
      TradingRecords.validate(trading.snapshot, load.ledger);
      SourcesEngine.validate(sources.snapshot, load.ledger, unavailable: SharedEngine.ownedTxIds(data));
      final excluded = {...legs.legs.outOfIncomeAndSpending, ...TradingRecords.ownedTxIds(trading.snapshot)};
      final investmentOwned = InvestmentLedger.ownedTxIds(legs.snapshot);
      final tradingOwned = TradingRecords.ownedTxIds(trading.snapshot);
      final owned = {...investmentOwned, ...tradingOwned};
      require(
        !investmentOwned.any(tradingOwned.contains) &&
            !SharedEngine.ownedTxIds(data).any(owned.contains) &&
            !sources.snapshot.linkedTxIds.any(owned.contains),
        'An entry has conflicting owners. Review its records.',
      );
      final sourceBills = {for (final role in sources.snapshot.roles) role.txId: sources.snapshot.bill(role.billId)!};
      bool? late(int date, int? createdAt) => createdAt == null
          ? null
          : createdAt >= monthPeriod(monthOf(LocalDate.fromEpochMs(date), s.settings), s.settings).endEpoch;
      SharedEngine.validate(data, s.txs, s.accounts);
      final projection = SharedEngine.personalProjection(data, s.txs);
      final mains = s.currencies.where((c) => c.main).toList();
      require(mains.length == 1, 'Choose one main currency.');
      final currency = mains.single.code;
      int checkedConversion(int amount, String from) =>
          switch (convertAtSavedRates(amount, from, currency, s.currencies)) {
            ConversionComplete(:final minor) => minor,
            ConversionIncomplete() => throw RuleViolation(
              'Saved currency rates are missing. Personal spending is unavailable.',
            ),
            ConversionInvalid() => throw RuleViolation(
              'Saved currency rates are invalid. Personal spending is unavailable.',
            ),
          };
      final owners = {
        for (final i in data.items)
          if (i.sourceTxId != null) i.sourceTxId!: i.id,
      };
      final paymentOwners = {
        for (final p in data.settlements)
          p.txId: data.debts
              .singleWhere((d) => d.id == data.applications.firstWhere((a) => a.settlementId == p.id).debtId)
              .itemId,
      };
      final actual = [
        for (final t in s.txs)
          (() {
            final account = s.accountById[t.accountId];
            require(account != null, 'A report entry references a missing account.');
            checkedConversion(t.amount, account!.currency);
            if (t.type == TxType.transfer) {
              final to = s.accountById[t.toAccountId];
              require(to != null, 'A transfer account is missing.');
              checkedConversion(t.toAmount ?? t.amount, to!.currency);
            }
            return PersonalReportEntry(
              'actual:${t.id}',
              t.date,
              t.categoryId,
              t.note.trim().isEmpty ? s.categoryLabel(t.categoryId) : t.note,
              sourceBills.containsKey(t.id) && t.type == TxType.transfer
                  ? Flow.none
                  : s.flowOf(t.copyWith(amount: projection.amountByTxId[t.id] ?? t.amount), lump: false),
              t.id,
              owners[t.id] ?? paymentOwners[t.id] ?? sourceBills[t.id]?.id,
              source:
                  sourceBills[t.id]?.source.code ??
                  (owners.containsKey(t.id) || paymentOwners.containsKey(t.id) ? 'orbit' : null),
              originalDate:
                  sourceBills[t.id]?.privateDate != null &&
                      sourceBills[t.id]?.privateDate != sourceBills[t.id]?.date &&
                      t.type == TxType.expense
                  ? LocalDate.ofEpochDay(sourceBills[t.id]!.date).startOfDayEpochMs
                  : null,
              createdAt: t.createdAt,
              addedLate: late(t.date, t.createdAt),
            );
          })(),
      ];
      final extra = [
        for (final e in projection.extraExpenses)
          PersonalReportEntry(
            e.id,
            e.date,
            e.categoryId,
            data.items.singleWhere((i) => i.id == e.itemId).title,
            Flow(0, checkedConversion(e.amount, e.currency)),
            null,
            e.itemId,
            source: 'orbit',
            // This legacy virtual row has no stored creation timestamp. Keep that fact explicit.
            createdAt: null,
            addedLate: null,
          ),
      ];
      return PersonalReady(
        sortedByStable(
          [...actual.where((e) => !excluded.contains(e.sourceTxId)), ...extra],
          (e) => e.date,
          descending: true,
        ),
        currency,
        ledger: s,
        generation: expectedGeneration,
        excludedTxIds: Set.unmodifiable(excluded),
        excludedEntries: List.unmodifiable(actual.where((e) => excluded.contains(e.sourceTxId))),
        investmentLegs: legs.legs,
        tradingTxIds: Set.unmodifiable(tradingOwned),
      );
    } catch (e) {
      return PersonalUnavailable(e is RuleViolation ? e.message : 'Personal spending could not be calculated safely.');
    }
  }

  static Flow sums(Iterable<PersonalReportEntry> entries) =>
      entries.fold(Flow.none, (a, e) => Flow(addExact(a.income, e.flow.income), addExact(a.expense, e.flow.expense)));

  static ValuationResult? valuation(
    List<Tx> txs,
    List<Account> accounts,
    List<Currency> currencies,
    SharedSnapshot shared,
    LocalDate date,
    LedgerReadiness readiness,
  ) {
    final value = balanceSnapshot(txs, accounts, date, readiness);
    if (value is SnapshotPending) return null;
    if (value is SnapshotInvalid) {
      return ValuationInvalid(value.reason, accountIds: value.accountIds);
    }
    final base = aggregateBalances((value as SnapshotReady).snapshot, accounts, currencies);
    if (base is! ValuationComplete) return base;
    try {
      SharedEngine.validate(shared, txs, accounts);
      final items = {for (final i in shared.items) i.id: i}, debts = {for (final d in shared.debts) d.id: d};
      final actual = {for (final t in txs) t.id: t}, accts = {for (final a in accounts) a.id: a};
      var assets = base.assets, liabilities = base.liabilities;
      final missing = <String>{};
      for (final owed in SharedEngine.outstanding(shared, through: date.plusDays(1).startOfDayEpochMs - 1)) {
        final item = items[debts[owed.debtId]!.itemId]!;
        final origin = accts[actual[item.sourceTxId]?.accountId];
        if (origin != null && (origin.deleted || !origin.includeInTotals)) {
          continue;
        }
        if (owed.recoverable == 0) continue;
        switch (convertAtSavedRates(owed.recoverable, owed.currency, base.currency, currencies)) {
          case ConversionComplete(:final minor):
            if (owed.direction == DebtDirection.receive) {
              assets = addExact(assets, minor);
            } else {
              liabilities = subtractExact(liabilities, minor);
            }
          case ConversionIncomplete(:final currencyCodes):
            missing.addAll(currencyCodes);
          case ConversionInvalid(:final reason, :final currencyCodes):
            return ValuationInvalid(reason, currencyCodes: currencyCodes);
        }
      }
      if (missing.isNotEmpty) return ValuationIncomplete(missing, {});
      final result = ValuationComplete(base.currency, assets, liabilities);
      result.net;
      return result;
    } catch (_) {
      return const ValuationInvalid('Shared balances could not be valued safely.');
    }
  }
}

/// Financial/reference context must come from one snapshot, including budget rows consumed by review.
bool sameReportLedger(OrbitData a, OrbitData b) {
  bool same<T>(List<T> x, List<T> y, String Function(T) id) {
    final left = {for (final value in x) id(value): value};
    final right = {for (final value in y) id(value): value};
    return left.length == right.length && left.entries.every((e) => right[e.key] == e.value);
  }

  return sameLedgerReferences(a, b) &&
      same(a.groups, b.groups, (v) => v.id) &&
      same(a.budgets, b.budgets, (v) => v.id) &&
      same(a.recurring, b.recurring, (v) => v.id) &&
      same(a.bookmarks, b.bookmarks, (v) => v.id) &&
      same(a.memos, b.memos, (v) => v.id);
}
