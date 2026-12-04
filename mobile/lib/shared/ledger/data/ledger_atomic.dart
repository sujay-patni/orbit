part of 'ledger_store.dart';

// F10 slice A2–A4: saving contract items 1, 3, 4, 6 and 7 (`contracts/saving.md`).

/// The outcome of [LedgerStore.atomic] / [LedgerStore.check]. Messages are user-safe.
sealed class AtomicResult {
  const AtomicResult();
}

/// Committed (or, for a dry run, would commit). [ids]: entries the block saved, in order.
class Saved extends AtomicResult {
  const Saved(this.ids);
  final List<String> ids;
}

/// The source was already saved at this revision or a later one; the block did not run, nothing was written.
class AlreadySaved extends AtomicResult {
  const AlreadySaved(this.record);
  final SourceRecord record;
}

/// A check or a guard refused; everything was rolled back.
class Refused extends AtomicResult {
  const Refused(this.message);
  final String message;
}

/// An unexpected error; everything was rolled back. Never raw exception text.
class Failed extends AtomicResult {
  const Failed(this.message);
  final String message;
}

/// What a block may do inside [LedgerStore.atomic]. Every call runs the same checks as the screen calls,
/// inside the one transaction. A refusal throws; do not catch it: the block is refused even if you do.
class LedgerWriter {
  LedgerWriter._(this._store, this._guards, this.source, this.existing, this.owner);

  final LedgerStore _store;
  final LedgerGuards _guards;

  /// The block's source, if any.
  final EntrySource? source;

  /// The source's record as it was when the block started (null if never seen or no source).
  final SourceRecord? existing;

  /// The block's owner key, if any.
  final String? owner;

  final _saved = <String>[];
  final _linked = <String>[];
  final _unlinked = <String>{};
  bool _forget = false;
  String? _refusal;
  bool _active = true;
  bool _failed = false;

  /// The database, for the feature's own tables. Never write `txs`, `trash` or `recurring` through it.
  OrbitDatabase get db => _store.runtime.db;

  Never _refuse(String message) {
    _refusal ??= message;
    throw _Refusal(message);
  }

  Future<T> _run<T>(Future<T> Function() body) async {
    if (!_active) throw StateError('The atomic block has finished');
    if (_refusal != null) throw _Refusal(_refusal!);
    try {
      return await body();
    } on _Refusal catch (r) {
      _refuse(r.message);
    } catch (_) {
      _failed = true;
      rethrow;
    }
  }

  /// Refuse the whole block with a user-safe [message].
  Never refuse(String message) => _refuse(message);

  /// Same checks and linked rows as `submitEntry`. Returns the ids written (main entry first).
  Future<List<String>> save(EntryWriteRequest request) => _run(() async {
    final ids = await _store._saveLocked(_guards, request);
    _saved.addAll(ids);
    return ids;
  });

  /// Edits existing entries (`updateTxs` checks). [expectedUpdatedAt]: id → the `updatedAt` read before the
  /// block; a newer stored entry refuses ("This entry changed. Reload it first.").
  Future<void> edit(List<Tx> txs, {Map<String, int>? expectedUpdatedAt}) =>
      _run(() => _store._editLocked(_guards, txs, expectedUpdatedAt: expectedUpdatedAt));

  /// Moves entries to the recycle bin. Their source links stay.
  Future<void> trash(List<String> ids) => _run(() => _store._trashLocked(_guards, ids));

  /// Restores entries from the bin. An entry a guard keeps "whole only" refuses the block.
  Future<void> restore(List<String> ids) => _run(() async {
    final (_, skipped) = await _store._restoreLocked(_guards, ids);
    if (skipped != null) _refuse(skipped);
  });

  /// Deletes entries outright (no bin, no Undo). Only in an owner block, only for entries that feature's
  /// records created and no longer need. Other features' guards are still asked.
  Future<void> remove(List<String> ids) => _run(() async {
    if (owner == null) throw StateError('w.remove needs an owner block');
    final issue = await _guards.trashIssue(ids);
    if (issue != null) _refuse(issue);
    final found = await _store.dao.txsByIds(ids);
    await _store.dao.deleteTxs([for (final t in found) t.id]);
    await _store._pruneSourcesLocked(found.map((t) => t.id).toSet());
  });

  /// Attaches existing entries (active or in the bin) to the block's source.
  Future<void> link(List<String> txIds) => _run(() async {
    if (source == null) throw StateError('w.link needs a source');
    final known = {...(await _store.dao.txsByIds(txIds)).map((t) => t.id), ...await _store.dao.trashIdsAmong(txIds)};
    if (txIds.any((id) => !known.contains(id))) _refuse(LedgerStore._goneMessage);
    _linked.addAll(txIds);
    _unlinked.removeAll(txIds);
  });

  /// Records another source for the entries just saved by this block, in the same transaction.
  Future<void> linkNewSource(EntrySource alias, List<String> ids) => _run(() async {
    if (source == null || (source!.kind == alias.kind && source!.externalId == alias.externalId)) {
      throw StateError('An additional source requires a distinct primary source');
    }
    if (ids.isEmpty || !ids.every(_saved.contains)) throw StateError('Additional sources link newly saved entries');
    if (await _store._sourceRecordLocked(alias.kind, alias.externalId) != null) {
      _refuse('This source already has an entry. Refresh and try again.');
    }
    await _store._putSourceLocked(EntrySources.afterBlock(null, alias, linked: ids, now: _store._now));
  });

  /// Detaches entries from the block's source; the entries themselves are not changed.
  Future<void> unlink(List<String> txIds) => _run(() async {
    if (source == null) throw StateError('w.unlink needs a source');
    _unlinked.addAll(txIds);
    _linked.removeWhere(txIds.contains);
  });

  /// Erases the source record, so the source counts as never seen. Entries are not changed.
  Future<void> forget() => _run(() async {
    if (source == null) throw StateError('w.forget needs a source');
    _forget = true;
  });

  /// Creates a zero-balance account alongside feature records in this transaction.
  Future<void> createAccount(Account account, {AccountGroup? newGroup}) => _run(() async {
    final rows = await _store.dao.snapshot();
    if (rows.accounts.any((a) => a.id == account.id)) _refuse('This account already exists.');
    if (newGroup != null) {
      if (newGroup.id != account.groupId || rows.groups.any((g) => g.id == newGroup.id)) {
        _refuse('The account group changed. Review it again.');
      }
      await _store.dao.upsertGroup(newGroup);
    }
    if (account.deleted ||
        account.name.trim().isEmpty ||
        !rows.currencies.any((c) => c.code == account.currency) ||
        (newGroup == null && !rows.groups.any((g) => g.id == account.groupId))) {
      _refuse('The proposed account details are no longer available.');
    }
    if (account.payFromAccountId != null && !rows.accounts.any((a) => a.id == account.payFromAccountId && !a.deleted)) {
      _refuse('The payment account is no longer available.');
    }
    if (await _guards.accountIssue([account]) case final issue?) _refuse(issue);
    await _guards.saveAccounts(_store.dao, [account]);
  });

  /// Removes an exact, unused account after its feature binding has been removed.
  Future<void> removeUnusedAccount(Account expected) => _run(() async {
    final dao = _store.dao;
    final rows = await dao.snapshot();
    final current = rows.accounts.where((a) => a.id == expected.id).firstOrNull;
    final id = expected.id;
    if (current != expected ||
        rows.txs.any((t) => t.accountId == id || t.toAccountId == id) ||
        rows.accounts.any((a) => a.payFromAccountId == id) ||
        rows.recurring.any((t) => t.accountId == id || t.toAccountId == id) ||
        rows.bookmarks.any((t) => t.accountId == id || t.toAccountId == id) ||
        await dao.accountHasTrash(id)) {
      _refuse('The account changed or is in use. Keep it in Accounts.');
    }
    if (await _guards.accountIssue([expected.copyWith(deleted: true)]) case final issue?) _refuse(issue);
    await dao.deleteSetupAccount(id);
  });

  Future<void> saveBudget(Budget b) => _run(() => _store.dao.upsertBudget(b));
  Future<void> deleteBudget(String id) => _run(() => _store.dao.deleteBudget(id));
}

extension LedgerAtomic on LedgerStore {
  /// Saving contract item 1: entries plus the feature's own rows in one boundary and one transaction, with
  /// the generation check. Any refusal or exception rolls back everything, including the feature's rows.
  /// Works without a screen; the refusal is returned, not shown.
  Future<AtomicResult> atomic(
    int expectedDatasetGeneration,
    Future<void> Function(LedgerWriter w) block, {
    EntrySource? source,
    String? owner,
  }) => _atomic(expectedDatasetGeneration, block, source: source, owner: owner, dryRun: false);

  /// Saving contract item 6: the same block and checks, always rolled back. A forecast; `atomic` checks again.
  Future<AtomicResult> check(
    int expectedDatasetGeneration,
    Future<void> Function(LedgerWriter w) block, {
    EntrySource? source,
    String? owner,
  }) => _atomic(expectedDatasetGeneration, block, source: source, owner: owner, dryRun: true);

  Future<AtomicResult> _atomic(
    int generation,
    Future<void> Function(LedgerWriter w) block, {
    required EntrySource? source,
    required String? owner,
    required bool dryRun,
  }) async {
    final (result, message) = await _checked<AtomicResult>(generation, () async {
      if (owner != null && !guards.hasOwner(owner)) throw StateError('Unknown owner key');
      final record = source == null ? null : await _sourceRecordLocked(source.kind, source.externalId);
      if (source != null) {
        if (EntrySources.decide(record, source) case SourceAlreadySaved(:final record)) return AlreadySaved(record);
      }
      final w = LedgerWriter._(this, owner == null ? guards : guards.excluding(owner), source, record, owner);
      try {
        await block(w);
      } finally {
        w._active = false;
      }
      if (w._refusal != null) throw _Refusal(w._refusal!);
      if (w._failed) throw StateError('A writer operation failed');
      if (source != null) {
        if (w._forget) {
          await _deleteSourceLocked(source.kind, source.externalId);
        } else {
          final next = EntrySources.afterBlock(
            record,
            source,
            linked: [...w._saved, ...w._linked],
            unlinked: w._unlinked,
            now: _now,
          );
          final known = {for (final t in await dao.txsByIds(next.txIds)) t.id, ...await dao.trashIdsAmong(next.txIds)};
          await _putSourceLocked(EntrySources.afterRestore([next], known).single);
        }
      }
      return Saved(List.unmodifiable(w._saved));
    }, dryRun: dryRun);
    if (message == null) return result!;
    return message == LedgerStore.failedMessage ? Failed(message) : Refused(message);
  }

  /// Saving contract item 4: `null` (never seen) or the source's revision and each linked entry with its state.
  /// Entries deleted for ever are left out; the record stays.
  Future<(SourceRecord, List<(String, SourceEntryState)>)?> sourceEntries(String kind, String externalId) =>
      runtime.boundary.read(
        () => runtime.db.transaction(() async {
          final r = await _sourceRecordLocked(kind, externalId);
          if (r == null) return null;
          final active = {for (final t in await dao.txsByIds(r.txIds)) t.id};
          final inBin = await dao.trashIdsAmong(r.txIds);
          return (r, EntrySources.states(r, active, inBin));
        }),
      );

  /// The sources an entry is linked to (for a "from capture / Splitwise" mark).
  Future<List<SourceRecord>> entrySources(String txId) => runtime.boundary.read(
    () async => [
      for (final row in await (runtime.db.select(
        runtime.db.entrySources,
      )..where((s) => s.txIds.like('%${jsonEncode(txId)}%'))).get())
        if (_recordFrom(row) case final r when r.txIds.contains(txId)) r,
    ],
  );
}

SourceRecord _recordFrom(EntrySourceRow r) => SourceRecord(
  kind: r.kind,
  externalId: r.externalId,
  revision: r.revision,
  txIds: SourceRecord.decodeIds(r.txIds),
  updatedAt: r.updatedAt,
);

extension on LedgerStore {
  /// Delete for ever / empty bin / 30-day purge / `w.remove`: drop purged ids from records; records stay.
  Future<void> _pruneSourcesLocked(Set<String> purged) async {
    if (purged.isEmpty) return;
    final rows = await runtime.db.select(runtime.db.entrySources).get();
    for (final r in EntrySources.prune(rows.map(_recordFrom), purged, now: _now)) {
      await _putSourceLocked(r);
    }
  }

  Future<SourceRecord?> _sourceRecordLocked(String kind, String externalId) async {
    final row = await (runtime.db.select(
      runtime.db.entrySources,
    )..where((s) => s.kind.equals(kind) & s.externalId.equals(externalId))).getSingleOrNull();
    return row == null ? null : _recordFrom(row);
  }

  Future<void> _putSourceLocked(SourceRecord r) => runtime.db
      .into(runtime.db.entrySources)
      .insertOnConflictUpdate(
        EntrySourceRow(
          kind: r.kind,
          externalId: r.externalId,
          revision: r.revision,
          txIds: SourceRecord.encodeIds(r.txIds),
          updatedAt: r.updatedAt,
        ),
      );

  Future<void> _deleteSourceLocked(String kind, String externalId) => (runtime.db.delete(
    runtime.db.entrySources,
  )..where((s) => s.kind.equals(kind) & s.externalId.equals(externalId))).go();
}
