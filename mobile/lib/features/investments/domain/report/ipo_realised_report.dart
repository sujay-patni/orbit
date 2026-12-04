/// Recorded IPO-account sales with quantity/date attribution, not Trade/FIFO cost allocation.
library;

import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

sealed class IpoRealisedReport {
  const IpoRealisedReport();

  static IpoRealisedReport of(
    InvestmentSnapshot snapshot,
    OrbitData ledger,
    String instrumentId,
  ) {
    final instruments = snapshot.instruments.where((i) => i.id == instrumentId).toList();
    if (instruments.length != 1 || instruments.single.kind != AssetKind.stock) {
      return const IpoRealisedUnavailable(
        'IPO investment is missing, duplicated or not shares',
      );
    }
    try {
      if (InvestmentLedger.validate(snapshot, ledger).isNotEmpty) {
        return const IpoRealisedUnavailable(
          'Investment records need attention',
        );
      }
      final platform = snapshot.platforms.singleWhere(
        (p) => p.id == instruments.single.platformId,
      );
      if (platform.ipoAccountId == null) {
        return const IpoRealisedUnavailable(
          'Investment platform has no IPO account',
        );
      }
      // Event IDs identify provenance within their application, including otherwise unrelated apps.
      if (snapshot.ipos.any(
        (a) => a.events.map((e) => e.id).toSet().length != a.events.length,
      )) {
        return const IpoRealisedUnavailable('IPO event identity is ambiguous');
      }
      final txs = {for (final tx in ledger.txs) tx.id: tx};
      final sales = <IpoRealisedSale>[], adjustments = <IpoRealisedAdjustment>[];
      for (final application in snapshot.ipos.where(
        (a) => a.instrumentId == instrumentId,
      )) {
        final open = <_KeptAllotment>[];
        final events = sortedStable(
          application.events,
          (a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.seq.compareTo(b.seq),
        );
        for (final event in events) {
          switch (event.kind) {
            case IpoEventKind.allot:
              if (event.tradeId == null) {
                open.add(
                  _KeptAllotment(event, ExactDecimal.parse(event.quantity!)),
                );
              }
            case IpoEventKind.sell:
              final proceeds = txs[event.txId]!.amount;
              final pnlTx = txs[event.pnlTxId];
              final profit = pnlTx == null
                  ? 0
                  : pnlTx.type == TxType.income
                  ? pnlTx.amount
                  : subtractExact(0, pnlTx.amount);
              // Canonical validation uses unchecked subtraction; verify representability as well.
              if (subtractExact(proceeds, profit) != event.amountPaise) {
                return const IpoRealisedUnavailable(
                  'IPO sale does not match its recorded cost',
                );
              }
              var need = ExactDecimal.parse(event.quantity!);
              final parts = <IpoSaleDateAllocation>[];
              final soldOn = LocalDate.fromEpochMs(event.at);
              while (need.signum > 0) {
                if (open.isEmpty) {
                  return const IpoRealisedUnavailable(
                    'Kept allotments do not cover the recorded IPO sale',
                  );
                }
                final lot = open.first;
                final take = need < lot.remaining ? need : lot.remaining;
                final allottedOn = LocalDate.fromEpochMs(lot.event.at);
                parts.add(
                  IpoSaleDateAllocation(
                    lot.event.id,
                    allottedOn,
                    InvestmentDecimal.normalise(take),
                    soldOn.epochDay - allottedOn.epochDay,
                  ),
                );
                need = need - take;
                lot.remaining = lot.remaining - take;
                if (lot.remaining.signum == 0) {
                  open.removeAt(0);
                }
              }
              sales.add(
                IpoRealisedSale(
                  applicationId: application.id,
                  instrumentId: instrumentId,
                  saleEventId: event.id,
                  at: event.at,
                  seq: event.seq,
                  soldOn: soldOn,
                  quantity: ExactDecimal.parse(event.quantity!),
                  recordedCostPaise: event.amountPaise,
                  saleValuePaise: proceeds,
                  recordedGrossPaise: profit,
                  txId: event.txId!,
                  pnlTxId: event.pnlTxId,
                  dateAllocations: List.unmodifiable(parts),
                ),
              );
            case IpoEventKind.adjust:
              adjustments.add(
                IpoRealisedAdjustment(
                  application.id,
                  event.id,
                  event.at,
                  event.seq,
                  LocalDate.fromEpochMs(event.at),
                  event.amountPaise,
                  event.txId!,
                ),
              );
            case IpoEventKind.apply || IpoEventKind.refund:
              break;
          }
        }
      }
      return IpoRealisedReady(
        List.unmodifiable(
          sortedStable<IpoRealisedSale>(
            sales,
            (a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.seq.compareTo(b.seq),
          ),
        ),
        List.unmodifiable(
          sortedStable<IpoRealisedAdjustment>(
            adjustments,
            (a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.seq.compareTo(b.seq),
          ),
        ),
      );
    } on OverflowError {
      return const IpoRealisedUnavailable(
        'Investment amounts cannot be calculated',
      );
    } on ArithmeticException {
      return const IpoRealisedUnavailable(
        'Investment amounts cannot be calculated',
      );
    } on FormatException {
      return const IpoRealisedUnavailable(
        'Investment records contain an invalid number',
      );
    } on ArgumentError {
      return const IpoRealisedUnavailable(
        'Investment records contain an invalid value',
      );
    }
  }
}

class IpoRealisedUnavailable extends IpoRealisedReport {
  const IpoRealisedUnavailable(this.reason);
  final String reason;
}

class IpoRealisedReady extends IpoRealisedReport {
  const IpoRealisedReady(this.sales, this.adjustments);
  final List<IpoRealisedSale> sales;

  /// IPO Difference expenses, never sale P/L.
  final List<IpoRealisedAdjustment> adjustments;
}

class IpoRealisedSale {
  const IpoRealisedSale({
    required this.applicationId,
    required this.instrumentId,
    required this.saleEventId,
    required this.at,
    required this.seq,
    required this.soldOn,
    required this.quantity,
    required this.recordedCostPaise,
    required this.saleValuePaise,
    required this.recordedGrossPaise,
    required this.txId,
    required this.pnlTxId,
    required this.dateAllocations,
  });
  final String applicationId, instrumentId, saleEventId, txId;
  final String? pnlTxId;
  final int at, seq;
  final LocalDate soldOn;
  final ExactDecimal quantity;

  /// Saved sale-level figures. No money is apportioned to the date allocations.
  final int recordedCostPaise, saleValuePaise, recordedGrossPaise;

  /// Oldest-kept-allotment quantity/date provenance ONLY. Canonical partial-sale saved cost may
  /// differ from proportional allotment cost. These rows are not cost-basis/P&L allocations and
  /// cannot be used as a second profit formula or tax term/cost calculation.
  final List<IpoSaleDateAllocation> dateAllocations;

  /// When absent, canonical and checked equality prove zero P/L; an invalid link is Unavailable.
  bool get pnlEntryAbsent => pnlTxId == null;
  Set<String> get entryIds => Set.unmodifiable([txId, ?pnlTxId]);
}

class IpoSaleDateAllocation {
  const IpoSaleDateAllocation(
    this.allotmentEventId,
    this.allottedOn,
    this.quantity,
    this.daysHeld,
  );
  final String allotmentEventId;
  final LocalDate allottedOn;
  final ExactDecimal quantity;
  final int daysHeld;
  // Intentionally no cost, proceeds, P/L, charges or term: dates are not financial FIFO allocation.
}

class IpoRealisedAdjustment {
  const IpoRealisedAdjustment(
    this.applicationId,
    this.eventId,
    this.at,
    this.seq,
    this.on,
    this.amountPaise,
    this.txId,
  );
  final String applicationId, eventId, txId;
  final int at, seq, amountPaise;
  final LocalDate on;
  Set<String> get entryIds => Set.unmodifiable([txId]);
}

class _KeptAllotment {
  _KeptAllotment(this.event, this.remaining);
  final IpoEvent event;
  ExactDecimal remaining;
}
