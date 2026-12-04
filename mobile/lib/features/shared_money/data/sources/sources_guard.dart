import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_codec.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// F5 slice 3 (PLAN §7.2 (3), saving contract item 7): other features and screens cannot change the entries a
/// shared bill (Splitwise, Splitkaro, Borrow) is made of. Owner key `shared-sources`: only F5's own
/// `store.atomic` blocks ([SourcesRepository]) skip this guard.
///
/// Reads fresh rows inside the store's write boundary and transaction; never writes, never calls the store.
/// - Entries with a role in `shared_source_records` are protected: a candidate edit is allowed only when the
///   whole sources snapshot still validates against the edited ledger (so note, tags and time of day may change;
///   amount, day, account, type and category may not). Instalments, repeats and fees on them are refused.
/// - Entries a bill moved to the bin keep their `entry_sources` link; they come back only from People.
/// - Accounts a bill uses cannot change in a way that breaks the bills (currency, deleted, transfer-as-expense).
/// - 0.6 F4 (PLAN §18.3 K): a Shared account whose shared records exist (groups, bills, assignments) cannot move to
///   a group of another type.
class SourcesGuards extends LedgerGuards {
  const SourcesGuards(this.db);
  final OrbitDatabase db;

  static const key = 'shared-sources';

  /// Source kinds F5 registers with `entry_sources` (R1's list): Splitwise bills and the manual forms.
  static const splitwiseKind = 'splitwise', manualKind = 'shared-manual';
  static const kinds = {splitwiseKind, manualKind};
  static String kindOf(SourceKind k) => k == SourceKind.splitwise ? splitwiseKind : manualKind;

  static const message =
      'This entry is part of a shared bill. Change its amount, date, account or category from People.';
  static const deleteMessage = 'Some entries are part of a shared bill. Delete or change the bill from People.';
  static const accountMessage =
      'Not saved: shared bills (Splitwise, Splitkaro, Borrow) use this account. Change them in People first.';
  static const restoreFromPeople = 'Some entries belong to a shared bill. Restore it from People.';
  static const leaveSharedMessage =
      "Not saved: this shared account has people's records. Move or delete this account's shared records first.";

  @override
  String get ownerKey => key;

  @override
  String get wholeOnlyMessage => restoreFromPeople;

  Future<SharedSnapshotRows> _rows() async => {
    for (final r in await db.select(db.sharedSourceRecords).get()) r.recordKey: r.json,
  };
  Future<SharedSnapshotRows> _sharedRows() async => {
    for (final r in await db.select(db.sharedRecords).get()) r.recordKey: r.json,
  };

  /// Null when F5 has no records (the common case: nothing to check, nothing decoded).
  Future<
    ({
      SourcesSnapshot snapshot,
      Set<String> owned,
      Future<String?> Function(OrbitData Function(OrbitData) change, String refusal) check,
    })?
  >
  _load() async {
    final rows = await _rows();
    if (rows.isEmpty) return null;
    final SourcesSnapshot snapshot;
    try {
      snapshot = SourcesCodec.decodeStored(rows);
    } on FormatException {
      // A damaged section proves no ownership; it must not lock the whole ledger. Backup and restore refuse it.
      return null;
    }
    final owned = snapshot.linkedTxIds;
    Future<String?> check(OrbitData Function(OrbitData) change, String refusal) async {
      try {
        validateSources(snapshot, change(await OrbitDao(db).snapshot()), shared: await _sharedRows());
        return null;
      } on RuleViolation {
        return refusal;
      }
    }

    return (snapshot: snapshot, owned: owned, check: check);
  }

  @override
  Future<String?> entryIssue(EntryWriteRequest request) async {
    final tx = requestTransaction(request);
    if (tx == null) return null;
    final s = await _load();
    if (s == null || !s.owned.contains(tx.id)) return null;
    if (!isPlainEntryEdit(request)) return message;
    return bulkIssue([tx]);
  }

  @override
  Future<String?> bulkIssue(List<Tx> updated) async {
    final s = await _load();
    if (s == null || !updated.any((t) => s.owned.contains(t.id))) return null;
    final byId = {for (final t in updated) t.id: t};
    return s.check((l) => l.copyWith(txs: [for (final t in l.txs) byId[t.id] ?? t]), message);
  }

  @override
  Future<String?> trashIssue(List<String> ids) async {
    final s = await _load();
    return s != null && ids.any(s.owned.contains) ? deleteMessage : null;
  }

  @override
  Future<String?> purgeIssue(List<String> ids) => trashIssue(ids);

  @override
  Future<String?> accountIssue(List<Account> accounts) async {
    final s = await _load();
    if (s == null) return null;
    final ledger = await OrbitDao(db).snapshot();
    final sharedGroups = {
      for (final g in ledger.groups)
        if (g.kind == GroupKind.shared) g.id,
    };
    for (final next in accounts) {
      final before = ledger.accounts.where((a) => a.id == next.id).firstOrNull;
      if (before == null || !sharedGroups.contains(before.groupId) || sharedGroups.contains(next.groupId)) continue;
      final kind = s.snapshot.kindOfAccount(next.id);
      if (kind != null && s.snapshot.hasRecords(kind)) return leaveSharedMessage;
    }
    final byId = {for (final a in accounts) a.id: a};
    return s.check(
      (l) => l.copyWith(accounts: [for (final a in l.accounts) byId.remove(a.id) ?? a, ...byId.values]),
      accountMessage,
    );
  }

  /// Bin entries still linked to an F5 source: a bill's parts come back only through People.
  @override
  Future<Set<String>> restoreOnlyAsWhole() async {
    final ids = <String>{
      for (final r in await (db.select(db.entrySources)..where((s) => s.kind.isIn(kinds))).get())
        ...SourceRecord.decodeIds(r.txIds),
    };
    if (ids.isEmpty) return const {};
    return OrbitDao(db).trashIdsAmong(ids);
  }
}
