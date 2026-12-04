import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Baseline pre-write checks, to be invoked inside the same mutation boundary and DB transaction.
abstract final class SharedEntryGuard {
  static const message =
      'This entry is linked to a shared expense or repayment. Change its amount, account or date from People & reimbursements.';
  static const deleteMessage =
      'Some entries are linked to a shared expense or repayment. Unlink them in People & reimbursements before deleting.';
  static const accountMessage =
      'Not saved: this account has entries linked to shared expenses, so its currency cannot change.';
  static const tagMessage = 'This tag is used by a shared expense. Change it there before deleting the tag.';

  static Future<String?> issue(
    SharedSnapshot shared,
    EntryWriteRequest request,
    Future<OrbitData> Function() ledger,
  ) async {
    final owned = SharedEngine.ownedTxIds(shared);
    if (owned.isEmpty) return null;
    final edited = requestTransaction(request);
    if (edited == null || !owned.contains(edited.id)) return null;
    if (!isPlainEntryEdit(request)) return message;
    final current = await ledger();
    return _valid(
      shared,
      current.copyWith(
        txs: [for (final t in current.txs) t.id == edited.id ? edited : t],
      ),
      message,
    );
  }

  static String? trashIssue(SharedSnapshot shared, Iterable<String> ids) =>
      ids.any(SharedEngine.ownedTxIds(shared).contains) ? deleteMessage : null;

  static Future<String?> bulkIssue(
    SharedSnapshot shared,
    List<Tx> edited,
    Future<OrbitData> Function() ledger,
  ) async {
    final owned = SharedEngine.ownedTxIds(shared), byId = {for (final t in edited) t.id: t};
    if (!byId.keys.any(owned.contains)) return null;
    final current = await ledger();
    return _valid(
      shared,
      current.copyWith(txs: [for (final t in current.txs) byId[t.id] ?? t]),
      message,
    );
  }

  static Future<String?> accountIssue(
    SharedSnapshot shared,
    List<Account> edited,
    Future<OrbitData> Function() ledger,
  ) async {
    if (SharedEngine.ownedTxIds(shared).isEmpty) return null;
    final current = await ledger(), byId = {for (final a in edited) a.id: a};
    return _valid(
      shared,
      current.copyWith(
        accounts: [
          for (final a in current.accounts) byId[a.id] ?? a,
          ...edited.where((e) => !current.accounts.any((a) => a.id == e.id)),
        ],
      ),
      accountMessage,
    );
  }

  static bool usesCategory(SharedSnapshot shared, String id) => shared.items.any((i) => i.categoryId == id);
  static String? tagIssue(SharedSnapshot shared, String id) =>
      shared.items.any((i) => i.tagId == id) ? tagMessage : null;
  static String? _valid(
    SharedSnapshot shared,
    OrbitData candidate,
    String message,
  ) {
    try {
      validateSharedSnapshot(shared, candidate);
      return null;
    } catch (_) {
      return message;
    }
  }
}
