import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase;
import 'package:orbit/core/utils/india_market.dart';
import 'package:orbit/features/trading/data/trading_module.dart';
import 'package:orbit/features/trading/data/trading_records.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Whole-fill ownership protects active entries and retained deleted bin identities.
class TradingGuards extends LedgerGuards {
  const TradingGuards(this.db, {this.clock});
  final OrbitDatabase db;
  final int Function()? clock;
  static const purgeMessage = 'Delete all entries of this trading fill together.';
  static const key = 'trading';
  static const message = 'Trading entry: only note, category and tags can change.';
  static const deleteMessage = 'Delete the whole fill in Trading.';
  static const damagedMessage = 'Trading records need review before changing entries.';
  static const accountMessage = 'Not saved: Trading uses this account and records INR only.';
  @override
  String get ownerKey => key;
  @override
  String get wholeOnlyMessage => 'Entries of a deleted trading fill were skipped. Restore it in Trading.';

  @override
  Future<String?> entryIssue(EntryWriteRequest request) async {
    final tx = requestTransaction(request);
    if (tx == null) return null;
    try {
      final owned = TradingRecords.retainedTxIds(await TradingModule.read(db));
      if (!owned.contains(tx.id)) return null;
      if (!isPlainEntryEdit(request)) return message;
      return await bulkIssue([tx]);
    } on FormatException {
      return damagedMessage;
    }
  }

  @override
  Future<String?> bulkIssue(List<Tx> updated) async {
    try {
      final owned = TradingRecords.retainedTxIds(await TradingModule.read(db));
      final current = {for (final t in await OrbitDao(db).txsByIds(updated.map((t) => t.id))) t.id: t};
      for (final t in updated.where((t) => owned.contains(t.id))) {
        final before = current[t.id];
        if (before == null ||
            t.copyWith(
                  note: before.note,
                  categoryId: before.categoryId,
                  tags: before.tags,
                  updatedAt: before.updatedAt,
                ) !=
                before) {
          return message;
        }
      }
      return null;
    } on FormatException {
      return damagedMessage;
    }
  }

  @override
  Future<String?> trashIssue(List<String> ids) async {
    try {
      final owned = TradingRecords.retainedTxIds(await TradingModule.read(db));
      return ids.any(owned.contains) ? deleteMessage : null;
    } on FormatException {
      return damagedMessage;
    }
  }

  @override
  Future<String?> purgeIssue(List<String> ids) async {
    try {
      final s = await TradingModule.read(db), requested = ids.toSet();
      if (TradingRecords.ownedTxIds(s).any(requested.contains)) return deleteMessage;
      for (final r in s.deletedFills) {
        if (r.ownedTxIds.any(requested.contains) && !requested.containsAll(r.ownedTxIds)) return purgeMessage;
      }
      return null;
    } on FormatException {
      return damagedMessage;
    }
  }

  Future<void> _cleanup() =>
      db.transaction(() => cleanupDeletedTrading(db, clock?.call() ?? DateTime.now().millisecondsSinceEpoch));
  @override
  Future<void> afterPurge(List<String> ids) => _cleanup();
  @override
  Future<void> afterEmptyTrash() => _cleanup();
  @override
  Future<void> onStartupLocked() => _cleanup();
  @override
  Future<Set<String>> restoreOnlyAsWhole() async => TradingRecords.retainedTxIds(await TradingModule.read(db));
  @override
  Future<bool> usesCategory(String categoryId) async {
    try {
      return (await TradingModule.read(db)).setups.values.any((s) => s.categoryIds.contains(categoryId));
    } on FormatException {
      return true;
    }
  }

  @override
  Future<String?> accountIssue(List<Account> accounts) async {
    try {
      final used = (await TradingModule.read(db)).setups.values.map((s) => s.walletAccountId).toSet();
      return accounts.any((a) => used.contains(a.id) && (a.currency != IndiaMarket.currency || a.deleted))
          ? accountMessage
          : null;
    } on FormatException {
      return damagedMessage;
    }
  }
}
