import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Checks for the generic ledger paths (entry editor, bulk edit, recycle bin, accounts, categories)
///. An entry that belongs to an investment trade only changes as
/// part of its whole trade: its note, description, category and tags may be edited here, but not what it
/// moves, between which accounts or when. Call these checks within the write transaction in P3.
abstract final class InvestmentGuard {
  // Kept short: toasts show at most two lines.
  static const message = 'Investment trade entry: only note, category and tags can change.';
  static const deleteMessage = 'Part of an investment trade. Delete the whole trade in Investments.';
  static const restoreMessage = 'Entries of a deleted trade were skipped. Restore it in Investments.';
  static const purgeMessage = 'Part of a deleted trade. Restore it in Investments or empty bin.';
  static const accountMessage = 'Not saved: Investments uses this account and records INR only.';

  static Future<String?> issue(
    InvestmentSnapshot s,
    EntryWriteRequest request,
    Future<Tx?> Function(String) current,
  ) async {
    final owned = InvestmentLedger.ownedTxIds(s);
    if (owned.isEmpty) return null;
    final edited = requestTransaction(request);
    if (edited == null || !owned.contains(edited.id)) return null;
    if (!isPlainEntryEdit(request)) return message;
    final before = await current(edited.id);
    return before != null && sameMoney(before, edited) ? null : message;
  }

  static String? trashIssue(InvestmentSnapshot s, Iterable<String> ids) {
    final owned = InvestmentLedger.ownedTxIds(s);
    return ids.any(owned.contains) ? deleteMessage : null;
  }

  static Future<String?> bulkIssue(
    InvestmentSnapshot s,
    List<Tx> edited,
    Future<Tx?> Function(String) current,
  ) async {
    final owned = InvestmentLedger.ownedTxIds(s);
    for (final e in edited) {
      if (!owned.contains(e.id)) continue;
      final before = await current(e.id);
      if (before == null || !sameMoney(before, e)) return message;
    }
    return null;
  }

  /// Restoring single entries of a deleted trade would leave it half-restored.
  static String? restoreIssue(InvestmentSnapshot s, Iterable<String> ids) {
    final trashed = InvestmentLedger.trashedLegIds(s);
    return ids.any(trashed.contains) ? restoreMessage : null;
  }

  /// Permanently deleting from the bin: allowed only for whole deleted trades. Returns the trades fully purged.
  static Purge purge(InvestmentSnapshot s, Iterable<String> ids) {
    final set = ids.toSet();
    final touched = s.trades.where((t) => t.trashed && t.legs.any((l) => set.contains(l.txId))).toList();
    if (touched.any((t) => t.legs.any((l) => !set.contains(l.txId)))) {
      return const PurgeRefused(purgeMessage);
    }
    return PurgeOk(touched.map((t) => t.id).toList());
  }

  /// Mapped accounts must stay INR.
  static String? accountIssue(InvestmentSnapshot s, List<Account> edited) {
    final used = {
      for (final p in s.platforms) ...p.accountIds,
      for (final t in s.trades.where((t) => !t.trashed)) t.cashAccountId,
    };
    return edited.any(
          (a) => used.contains(a.id) && a.currency != InvestmentLedger.currency,
        )
        ? accountMessage
        : null;
  }

  /// A category mapped for charges or P/L counts as used: it is archived, never deleted.
  static bool usesCategory(InvestmentSnapshot s, String categoryId) =>
      s.platforms.any((p) => p.categoryIds.contains(categoryId));

  static bool sameMoney(Tx a, Tx b) =>
      a.type == b.type &&
      a.date == b.date &&
      a.accountId == b.accountId &&
      a.toAccountId == b.toAccountId &&
      a.amount == b.amount &&
      a.toAmount == b.toAmount &&
      a.currency == b.currency &&
      a.originalAmount == b.originalAmount &&
      a.splitId == b.splitId &&
      a.recurringId == b.recurringId;
}

sealed class Purge {
  const Purge();
}

class PurgeOk extends Purge {
  const PurgeOk(this.tradeIds);
  final List<String> tradeIds;
}

class PurgeRefused extends Purge {
  const PurgeRefused(this.message);
  final String message;
}
