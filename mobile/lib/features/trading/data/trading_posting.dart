import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/trading/data/trading_records.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Pure reconciliation of one broker/contract. No ledger writer or database access.
class TradingPostingPlan {
  TradingPostingPlan(this.snapshot, List<Tx> created, List<Tx> edited, List<String> removed)
    : created = List.unmodifiable(created),
      edited = List.unmodifiable(edited),
      removed = List.unmodifiable(removed);
  final TradingSnapshot snapshot;
  final List<Tx> created, edited;
  final List<String> removed;
}

abstract final class TradingPosting {
  static TradingPostingPlan plan({
    required TradingSnapshot before,
    required OrbitData ledger,
    required TradingSetup setup,
    required Fill fill,
    required String note,
    required Set<String> reservedIds,
    required String Function() newId,
    required int Function() clock,
  }) {
    final candidate = <String, TradingFillRecord>{
      ...before.fills,
      fill.id: TradingFillRecord(setupId: setup.id, fill: fill, note: note),
    };
    return reconcile(
      before: before,
      candidate: candidate,
      ledger: ledger,
      setup: setup,
      contractKey: fill.contract.key,
      reservedIds: reservedIds,
      newId: newId,
      clock: clock,
    );
  }

  static TradingPostingPlan reconcile({
    required TradingSnapshot before,
    required Map<String, TradingFillRecord> candidate,
    required OrbitData ledger,
    required TradingSetup setup,
    required String contractKey,
    required Set<String> reservedIds,
    required String Function() newId,
    required int Function() clock,
  }) {
    final affected =
        candidate.values
            .where((r) => !r.isDeleted && r.setupId == setup.id && r.fill.contract.key == contractKey)
            .toList()
          ..sort((a, b) {
            final c = PositionMatcher.order(a.fill, b.fill);
            return c != 0 ? c : a.id.compareTo(b.id);
          });
    final matched = PositionMatcher.match(affected.map((r) => r.fill));
    if (matched is MatchInvalid) throw RuleViolation(matched.reason);
    final gross = <String, int>{};
    for (final close in (matched as MatchOk).closes) {
      gross[close.closeFillId] = addExact(gross[close.closeFillId] ?? 0, close.grossPaise);
    }
    final stored = {for (final t in ledger.txs) t.id: t};
    final categories = {for (final c in ledger.categories) c.id: c};
    final reserved = {...reservedIds, ...stored.keys};
    final created = <Tx>[], edited = <Tx>[];
    final removed = <String>[];
    for (final record in affected) {
      final old = before.fills[record.id];
      String? reconcile(String? oldId, int amount, String type, String categoryId, String label) {
        if (amount == 0) {
          if (oldId != null) removed.add(oldId);
          return null;
        }
        if (oldId == null) {
          final id = newId();
          if (id.trim().isEmpty || !reserved.add(id)) {
            throw RuleViolation('Trading could not create a new entry. Try again.');
          }
          final now = clock();
          created.add(
            Tx(
              id: id,
              type: type,
              date: record.fill.at,
              accountId: setup.walletAccountId,
              amount: amount,
              categoryId: categoryId,
              note: record.note.isEmpty ? label : record.note,
              createdAt: now,
              updatedAt: now,
            ),
          );
          return id;
        }
        final tx = stored[oldId];
        if (tx == null) throw RuleViolation('A trading entry is missing. Reload Trading before saving.');
        // Preserve current labels, including intentionally empty category. An incompatible
        // category on a profit/loss sign change must use the setup's matching category.
        final category = tx.categoryId == null || categories[tx.categoryId]?.type == type ? tx.categoryId : categoryId;
        final next = tx.copyWith(type: type, date: record.fill.at, amount: amount, categoryId: category);
        if (next != tx) edited.add(next);
        return oldId;
      }

      final result = gross[record.id] ?? 0;
      final resultId = reconcile(
        old?.resultTxId,
        result < 0 ? subtractExact(0, result) : result,
        result < 0 ? TxType.expense : TxType.income,
        result < 0 ? setup.lossCategoryId : setup.profitCategoryId,
        result < 0 ? 'Trading loss' : 'Trading profit',
      );
      final chargesId = reconcile(
        old?.chargesTxId,
        record.fill.charges.total,
        TxType.expense,
        setup.chargesCategoryId,
        'Trading charges',
      );
      candidate[record.id] = TradingFillRecord(
        setupId: setup.id,
        fill: record.fill,
        note: record.note,
        resultTxId: resultId,
        chargesTxId: chargesId,
      );
    }
    final next = TradingCodec.build([
      ...before.setups.values,
      if (!before.setups.containsKey(setup.id)) setup,
      ...candidate.values,
    ]);
    final byId = {for (final t in edited) t.id: t};
    final removedIds = removed.toSet();
    TradingRecords.validate(
      next,
      ledger.copyWith(
        txs: [
          for (final t in ledger.txs)
            if (!removedIds.contains(t.id)) byId[t.id] ?? t,
          ...created,
        ],
      ),
    );
    return TradingPostingPlan(next, created, edited, removed);
  }
}
