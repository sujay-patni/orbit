import 'dart:convert';

import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/india_market.dart';
import 'package:orbit/features/backup/backup.dart' show Backup;
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Live ownership is the existing F5 consumer contract; bin ownership remains explicit.
abstract final class TradingRecords {
  static Set<String> ownedTxIds(TradingSnapshot s) =>
      Set.unmodifiable({for (final r in s.activeFills) ...r.ownedTxIds});
  static Set<String> retainedTxIds(TradingSnapshot s) =>
      Set.unmodifiable({for (final r in s.fills.values) ...r.ownedTxIds});
  static Set<String> trashedTxIds(TradingSnapshot s) =>
      Set.unmodifiable({for (final r in s.deletedFills) ...r.ownedTxIds});

  static Tx binEntry(TrashedTx row) {
    try {
      final raw = (jsonDecode(row.json) as Map).cast<String, dynamic>();
      for (final key in ['amount', 'date', 'createdAt', 'updatedAt']) {
        if (raw[key] is! int) throw const FormatException('Invalid trading bin number');
      }
      final tx = Backup.txFrom(raw);
      if (tx.id != row.id) throw const FormatException('Trading bin identity differs');
      return tx;
    } catch (_) {
      throw const FormatException('Trading bin entry is damaged');
    }
  }

  /// With a live-only ledger, deleted ownership must be absent from live rows, but
  /// bin rows are not required (portable backups do not carry the recycle bin).
  /// Optional bin checks quarantine partial sets; an all-absent set is an orphan.
  static void validate(TradingSnapshot s, OrbitData ledger, {List<TrashedTx>? trash}) {
    final accounts = {for (final a in ledger.accounts) a.id: a};
    final categories = {for (final c in ledger.categories) c.id: c};
    final txs = {for (final t in ledger.txs) t.id: t};
    final bin = trash == null ? null : {for (final t in trash) t.id: t};
    for (final setup in s.setups.values) {
      if (accounts[setup.walletAccountId]?.currency != IndiaMarket.currency) {
        throw const FormatException('Trading needs its INR wallet');
      }
      for (final id in setup.categoryIds) {
        if (categories[id]?.type != (id == setup.profitCategoryId ? TxType.income : TxType.expense)) {
          throw const FormatException('Trading categories are missing or have changed type');
        }
      }
    }
    final gross = s.grossByFill;
    for (final r in s.fills.values) {
      final wallet = s.setups[r.setupId]!.walletAccountId;
      if (r.isDeleted && r.ownedTxIds.any(txs.containsKey)) throw const FormatException('Deleted trading ids are live');
      if (!r.isDeleted && bin != null && r.ownedTxIds.any(bin.containsKey)) {
        throw const FormatException('Trading id is also in bin');
      }
      final found = bin == null ? 0 : r.ownedTxIds.where(bin.containsKey).length;
      if (r.isDeleted && bin != null && found != 0 && found != r.ownedTxIds.length) {
        throw const FormatException('Trading bin set is incomplete');
      }
      void check(String? id, int amount, String type) {
        if (id == null || r.isDeleted && (bin == null || found == 0)) return;
        final t = r.isDeleted ? binEntry(bin![id]!) : txs[id];
        if (t == null ||
            t.type != type ||
            t.amount != amount ||
            t.accountId != wallet ||
            t.date != r.fill.at ||
            (!r.isDeleted && t.categoryId != null && categories[t.categoryId]?.type != type) ||
            t.toAccountId != null ||
            t.toAmount != null ||
            t.currency != null ||
            t.originalAmount != null ||
            t.recurringId != null ||
            t.splitId != null ||
            t.splitPart != null ||
            t.splitTotal != null ||
            t.feeId != null) {
          throw const FormatException('A trading entry is missing or does not match its fill');
        }
      }

      final result = r.isDeleted ? r.deletedGrossPaise! : gross[r.id] ?? 0;
      check(r.resultTxId, result < 0 ? subtractExact(0, result) : result, result < 0 ? TxType.expense : TxType.income);
      check(r.chargesTxId, r.fill.charges.total, TxType.expense);
    }
  }
}
