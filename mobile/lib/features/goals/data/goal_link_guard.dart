import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Reads fresh goal links inside LedgerStore's write boundary. No ledger writes.
class GoalLinkGuard extends LedgerGuards {
  const GoalLinkGuard(this.db);
  final OrbitDatabase db;
  static const message = 'Unlink from goal first.';

  @override
  Future<String?> trashIssue(List<String> ids) async {
    final links = await (db.select(
      db.goalLinks,
    )..where((l) => l.txId.isIn(ids))).get();
    return links.isEmpty ? null : message;
  }

  @override
  Future<String?> purgeIssue(List<String> ids) => trashIssue(ids);

  @override
  Future<String?> entryIssue(EntryWriteRequest request) async {
    final tx = requestTransaction(request);
    if (tx == null) return null;
    if (!isPlainEntryEdit(request) && await trashIssue([tx.id]) != null) {
      return message;
    }
    return bulkIssue([tx]);
  }

  @override
  Future<String?> bulkIssue(List<Tx> updated) async {
    for (final tx in updated) {
      final links = await (db.select(
        db.goalLinks,
      )..where((l) => l.txId.equals(tx.id))).get();
      if (links.isEmpty) continue;
      final old = await (db.select(
        db.txs,
      )..where((t) => t.id.equals(tx.id))).getSingleOrNull();
      if (old == null) return message;
      final before = OrbitDao.txFrom(old);
      final linked = links.fold(
        BigInt.zero,
        (total, l) => total + BigInt.from(l.amountMinor),
      );
      if (tx.type != before.type ||
          tx.accountId != before.accountId ||
          tx.currency != before.currency ||
          tx.amount.sign != before.amount.sign ||
          BigInt.from(tx.amount).abs() < linked) {
        return message;
      }
    }
    return null;
  }

  @override
  Future<String?> accountIssue(List<Account> accounts) async {
    final links = await db.select(db.goalLinks).get();
    if (links.isEmpty) return null;
    final entries = {for (final t in await db.select(db.txs).get()) t.id: t};
    final referenced = <String>{
      for (final l in links) ...[
        ...GoalsModule.linkFromRow(l).sources.keys,
        if (entries[l.txId] != null) entries[l.txId]!.accountId,
        if (l.holdAccountId != null) l.holdAccountId!,
      ],
    };
    // Source accounts already have reservation history and are also checked on restore.
    for (final a in accounts.where((a) => referenced.contains(a.id))) {
      final old = await (db.select(
        db.accounts,
      )..where((r) => r.id.equals(a.id))).getSingleOrNull();
      if (old != null && old.currency != a.currency) return message;
    }
    return null;
  }
}
