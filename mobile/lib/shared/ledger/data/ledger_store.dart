import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show BooleanExpressionOperators, StringExpressionOperators;
import 'package:flutter/foundation.dart' hide Category;
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, EntrySourceRow;
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';
import 'package:uuid/uuid.dart';

part 'ledger_atomic.dart';

/// Reserved system tags: hidden from tag managers and pickers, kept in the database and backups.
const reservedSystemTagIds = {'system_prepayment', 'system_card_usage_exception'};
const trashDays = 30;

/// Feature checks that guard ledger writes.
/// Every method runs with the write boundary held. Return a user-safe message to refuse, or null.
/// M3 (investments) and M4 (shared expenses, goals) implement these; the default refuses nothing.
abstract class LedgerGuards {
  const LedgerGuards();
  Future<String?> trashIssue(List<String> ids) async => null;
  Future<String?> bulkIssue(List<Tx> updated) async => null;
  Future<String?> entryIssue(EntryWriteRequest request) async => null;
  Future<String?> accountIssue(List<Account> accounts) async => null;
  Future<String?> tagIssue(String tagId) async => null;
  Future<bool> usesCategory(String categoryId) async => false;

  /// Trash ids that may only come back as a whole investment trade.
  Future<Set<String>> restoreOnlyAsWhole() async => const {};
  static const restoreMessage = 'Some entries belong to a deleted record. Restore it from its own screen.';

  /// Saving contract item 8: shown when entries of this guard's [restoreOnlyAsWhole] set are skipped.
  /// Each feature may override the neutral default with its own destination.
  String get wholeOnlyMessage => restoreMessage;

  /// The message for skipped [ids] (all from this guard's whole-only set), or null when none were skipped.
  Future<String?> restoreSkipMessage(Set<String> ids) async => ids.isEmpty ? null : wholeOnlyMessage;

  /// Saving contract item 7: this guard's owner key (`trading`, `shared-sources`, `goal-links`), or null.
  String? get ownerKey => null;
  bool hasOwner(String key) => ownerKey == key;

  /// The guards an owner block runs with: all but the one whose [ownerKey] is [key].
  LedgerGuards excluding(String key) => ownerKey == key ? const _NoGuards() : this;

  /// Null allows deleting forever; otherwise the refusal message.
  Future<String?> purgeIssue(List<String> ids) async => null;
  Future<void> afterPurge(List<String> ids) async {}
  Future<void> afterEmptyTrash() async {}

  /// Saves accounts (Goals keeps the currency of an account holding reservations). Returns true when a
  /// currency change was kept back.
  Future<bool> saveAccounts(OrbitDao dao, List<Account> accounts) async {
    await dao.upsertAccounts(accounts);
    return false;
  }

  /// Startup catch-up after recurring entries (SIP generation, orphaned trade cleanup).
  Future<void> onStartupLocked() async {}
}

/// The snackbar's Undo. [run] executes inside the store's checked write (boundary, one transaction,
/// startup ready, [generation]) and returns a refusal message or null.
class Undo {
  Undo(this.message, this.generation, this.run);
  final String message;
  final int generation;
  final Future<String?> Function() run;
}

/// Thrown at the end of a dry run to roll back while keeping the block's result.
class _DryRun implements Exception {
  const _DryRun(this.value);
  final Object? value;
}

/// Thrown inside a store transaction to roll everything back with a user-safe [message].
class _Refusal implements Exception {
  const _Refusal(this.message);
  final String message;
}

sealed class EntrySubmitResult {
  const EntrySubmitResult();
}

class EntrySaved extends EntrySubmitResult {
  const EntrySaved();
}

/// User-safe text; never SQL, stack traces or financial records.
class EntryFailed extends EntrySubmitResult {
  const EntryFailed(this.message);
  final String message;
}

sealed class AccountSubmitResult {
  const AccountSubmitResult();
}

class AccountSaved extends AccountSubmitResult {
  const AccountSaved({this.currencyKept = false});
  final bool currencyKept;
}

class AccountFailed extends AccountSubmitResult {
  const AccountFailed(this.message);
  final String message;
}

/// Transactions tab filter. Empty sets = no filter.
class TxFilter {
  const TxFilter({this.categories = const {}, this.accounts = const {}});
  final Set<String> categories, accounts;
  bool get active => categories.isNotEmpty || accounts.isNotEmpty;
  // One shared evaluator; the persisted mode keeps this filter's accounts-OR-categories meaning.
  TransactionQuery get _query =>
      TransactionQuery(accounts: accounts, categories: categories, selectionMode: SelectionMode.anyAccountOrCategory);
  bool matches(Tx t, LedgerView s) =>
      !active || TransactionQueryEvaluator.matchesSelection(_query, t, s.topCategory(t.categoryId)?.id);
}

/// Stats tab period (shared with the category detail screen).
class StatsPeriod {
  StatsPeriod({this.kind = monthly, LocalDate? anchor, this.customStart, this.customEnd})
    : anchor = anchor ?? LocalDate.today();
  static const weekly = 'Weekly', monthly = 'Monthly', annually = 'Annually', period = 'Period';
  final String kind;
  final LocalDate anchor;
  final LocalDate? customStart, customEnd;
}

/// Null category is a valid uncategorised entry; hidden accounts stay valid deliberate selections
///.
bool entryReferenceIssues(
  String type,
  String? accountId,
  String? toAccountId,
  String? categoryId,
  List<Account> accounts,
  List<Category> categories, {
  String? historicalCategoryId,
}) {
  bool available(String? id) => id != null && accounts.any((a) => a.id == id && !a.deleted);
  final category = categoryId == null ? null : categories.where((c) => c.id == categoryId).firstOrNull;
  final account = accountId != null && !available(accountId);
  final destination = type == TxType.transfer && toAccountId != null && !available(toAccountId);
  final cat =
      type != TxType.transfer &&
      categoryId != null &&
      (category == null || category.type != type || (category.archived && category.id != historicalCategoryId));
  return account || destination || cat;
}

/// The ledger the screens read and write. Every write holds the one
/// restore boundary, so a restore can never interleave with it. Screens listen to this notifier.
class LedgerStore extends ChangeNotifier {
  LedgerStore(this.runtime, {this.guards = const _NoGuards(), int Function()? clock})
    : dao = OrbitDao(runtime.db),
      _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
      _state = LedgerView(settings: runtime.settings.value);

  final OrbitRuntime runtime;
  final OrbitDao dao;
  LedgerGuards guards;

  /// Saving contract item 9: prefill providers and editor actions other features register (R1 wires them).
  EditorExtensions editorExtensions = const EditorExtensions();
  final int Function() _clock;

  LedgerView _state;
  List<TrashedTx> _trash = const [];
  LedgerView get state => _state;
  List<TrashedTx> get trash => _trash;

  /// The latest change that can be undone from the snackbar; a newer one replaces it.
  final undo = ValueNotifier<Undo?>(null);

  /// Refusals and notices; the shell shows them.
  final _messages = StreamController<String>.broadcast();
  Stream<String> get messages => _messages.stream;

  final filter = ValueNotifier<TxFilter>(const TxFilter());
  final statsPeriod = ValueNotifier<StatsPeriod>(StatsPeriod());
  final transactionSelection = ValueNotifier<bool>(false);
  final entryRepeatChooser = ValueNotifier<bool>(false);
  final chosenBookmark = ValueNotifier<Bookmark?>(null);

  StreamSubscription<void>? _changes;
  int _seenGeneration = 0, _stateGeneration = 0;
  bool _reloading = false, _reloadAgain = false;

  /// Set while a checked write holds the boundary: its own change events are ignored and the store reloads
  /// once after a commit, so a rolled-back write (a refusal, a dry run) causes no reload (R1, 12 Nov).
  bool _muted = false;

  static const replacedMessage = 'Your data was replaced. Nothing was changed.';
  static const notReadyMessage = 'Wait for ledger recovery and scheduled entries to finish.';
  static const failedMessage = 'Could not save. Please try again.';

  int get _now => _clock();
  String _newId() => const Uuid().v4();

  /// Starts reading once recovery is ready, then runs the startup catch-up.
  Future<void> start() async {
    _changes = dao.changes().listen((_) {
      if (!_muted) unawaited(_reload());
    });
    runtime.settings.addListener(_onSettings);
    _seenGeneration = runtime.datasetGeneration.value;
    runtime.datasetGeneration.addListener(_onGeneration);
    await _reload();
    await runtime.boundary.mutate(() async {
      await _applyDueRecurringLocked();
      await runtime.db.transaction(() async {
        final before = _now - trashDays * 24 * 60 * 60 * 1000;
        final purged = {
          for (final t in await dao.allTrash())
            if (t.deletedAt < before) t.id,
        };
        await dao.purgeTrash(before);
        await _pruneSourcesLocked(purged);
      });
      try {
        await guards.onStartupLocked();
      } catch (e) {
        debugPrint('Orbit: startup feature catch-up failed: $e');
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_changes?.cancel());
    runtime.settings.removeListener(_onSettings);
    runtime.datasetGeneration.removeListener(_onGeneration);
    super.dispose();
  }

  void _onSettings() => unawaited(_reload());

  /// The active filter is transient; a restore/undo replaces the data it pointed at, so drop it.
  void _onGeneration() {
    if (runtime.datasetGeneration.value != _seenGeneration) {
      _seenGeneration = runtime.datasetGeneration.value;
      filter.value = const TxFilter();
    }
  }

  bool _disposed = false;

  Future<void> _reload() async {
    if (_disposed) return;
    if (_reloading) {
      _reloadAgain = true;
      return;
    }
    _reloading = true;
    try {
      do {
        _reloadAgain = false;
        _stateGeneration = runtime.datasetGeneration.value;
        final r = await dao.ledgerRows();
        if (_disposed) return;
        // Unreadable ownership records: treat every uncategorised entry as owned, so nothing is offered for repair.
        if (r.ownedTransactionIds == null) debugPrint('Orbit: ledger category repair is unavailable.');
        final ownedIds =
            r.ownedTransactionIds ??
            {
              for (final row in r.txs)
                if (row.type != TxType.transfer && row.categoryId == null) row.id,
            };
        _trash = r.trash;
        _state = LedgerView(
          groups: r.groups,
          accounts: r.accounts,
          categories: r.categories,
          txs: r.txs,
          currencies: r.currencies,
          recurring: r.recurring,
          bookmarks: r.bookmarks,
          budgets: r.budgets,
          tags: r.tags.where((t) => !reservedSystemTagIds.contains(t.id)).toList(),
          memos: r.memos,
          settings: runtime.settings.value,
          balances: balances(r.txs),
          loaded: true,
          ownedTransactionIds: ownedIds,
        );
        notifyListeners();
      } while (_reloadAgain);
    } catch (_) {
      // A reload still reading when the store is disposed (its database closing) has nobody to report to.
      if (!_disposed) rethrow;
    } finally {
      _reloading = false;
    }
  }

  Future<void> _write(Future<void> Function() block) => runtime.boundary.mutate(block);

  Future<void> _guarded(Future<String?> Function() block) async {
    final message = await runtime.boundary.mutate(block);
    if (message != null) _messages.add(message);
  }

  /// The dataset generation the current [state] was read under. Calls that act on what a screen shows
  /// and pass no generation are checked against this one.
  int get stateGeneration => _stateGeneration;

  /// Saving contract item 2: boundary → one transaction → startup ready → generation → [body]. A [_Refusal]
  /// thrown by [body] rolls everything back and becomes the returned message; any other error rolls back and
  /// returns [failedMessage] (never raw text). Returns `(value, null)` after a commit. A rolled-back write
  /// causes no store reload.
  Future<(T?, String?)> _checked<T>(
    int? generation,
    Future<T> Function() body, {
    bool dryRun = false,
    bool rethrowErrors = false,
  }) => (dryRun ? runtime.boundary.read : runtime.boundary.mutate)(() async {
    _muted = true;
    var committed = false;
    try {
      final value = await runtime.db.transaction(() async {
        if (runtime.startup.value is! StartupReady) throw const _Refusal(notReadyMessage);
        if (generation != null && generation != runtime.datasetGeneration.value) {
          throw const _Refusal(replacedMessage);
        }
        final value = await body();
        if (dryRun) throw _DryRun(value);
        return value;
      });
      committed = true;
      return (value, null);
    } on _DryRun catch (d) {
      return (d.value as T?, null);
    } on _Refusal catch (r) {
      return (null, r.message);
    } on LedgerInvariantViolation catch (e) {
      return (null, e.message);
    } catch (e) {
      debugPrint('Orbit: ledger write failed: ${e.runtimeType}');
      if (rethrowErrors) rethrow;
      return (null, failedMessage);
    } finally {
      // Drift reports a rolled-back transaction's tables too, one event-loop turn later: let that pass
      // while the boundary is still held (no other writer can commit meanwhile), then reload on commit.
      await Future<void>.delayed(Duration.zero);
      _muted = false;
      if (committed) await _reload();
    }
  });

  /// Legacy screen calls: refusals go to [messages]; an unexpected error is thrown after the rollback, as in 0.4.2.
  Future<T?> _checkedOrMessage<T>(int? generation, Future<T> Function() body) async {
    final (value, message) = await _checked(generation, body, rethrowErrors: true);
    if (message != null) _messages.add(message);
    return value;
  }

  void runUndo(Undo u) {
    if (undo.value == u) undo.value = null;
    unawaited(
      _checkedOrMessage(u.generation, () async {
        final message = await u.run();
        if (message != null) throw _Refusal(message);
      }),
    );
  }

  // ---- Transactions ----

  Future<void> saveMemo(Memo m) => _write(() => dao.upsertMemo(m));
  Future<void> deleteMemo(String id) => _write(() => dao.deleteMemo(id));

  /// Deleting moves entries to the recycle bin; the snackbar offers to put them straight back.
  Future<void> deleteTx(String id, {int? expectedDatasetGeneration}) =>
      deleteTxs([id], expectedDatasetGeneration: expectedDatasetGeneration);
  Future<void> deleteTxs(Iterable<String> ids, {int? expectedDatasetGeneration}) async {
    final generation = expectedDatasetGeneration ?? _stateGeneration;
    final list = ids.toList();
    final moved = await _checkedOrMessage(generation, () => _trashLocked(guards, list));
    if (moved != null && moved > 0) {
      undo.value = Undo(moved == 1 ? 'Entry deleted' : '$moved entries deleted', generation, () async {
        final (_, skipped) = await _restoreLocked(guards, list);
        if (skipped != null) _messages.add(skipped);
        return null;
      });
    }
  }

  /// Attach an explicit classification to a legacy adjustment after checking its current ownership.
  Future<void> markBalanceAdjustment(
    Tx observed, {
    required bool opening,
    required int expectedDatasetGeneration,
  }) => _updateTxs(
    [observed.copyWith(categoryId: SystemCategories.forAdjustment(observed.type, opening: opening))],
    origin: CategoryWriteOrigin.markAdjustment,
    expectedDatasetGeneration: expectedDatasetGeneration,
    observedAdjustment: observed,
  );

  /// Bulk edits; the snackbar's undo writes the previous versions back.
  Future<void> updateTxs(List<Tx> list, {int? expectedDatasetGeneration}) =>
      _updateTxs(list, expectedDatasetGeneration: expectedDatasetGeneration);

  Future<void> _updateTxs(
    List<Tx> list, {
    int? expectedDatasetGeneration,
    CategoryWriteOrigin origin = CategoryWriteOrigin.ordinary,
    Tx? observedAdjustment,
  }) async {
    if (list.isEmpty) return;
    final generation = expectedDatasetGeneration ?? _stateGeneration;
    final result = await _checkedOrMessage(generation, () async {
      if (observedAdjustment != null) {
        final current = (await dao.txsByIds([observedAdjustment.id])).firstOrNull;
        if (current == null ||
            !current.canMarkBalanceAdjustment ||
            current != observedAdjustment ||
            (await dao.ownedTransactionIds()).contains(current.id)) {
          throw const _Refusal(changedMessage);
        }
        await dao.ensureSystemCategories();
      }
      final before = await _editLocked(guards, list, origin: origin);
      return (before, await _storedStamps(list.map((t) => t.id)));
    });
    if (result == null) return;
    final (before, written) = result;
    undo.value = Undo(list.length == 1 ? 'Entry updated' : '${list.length} entries updated', generation, () async {
      final now = await dao.txsByIds(written.keys);
      if (now.length != written.length || now.any((t) => written[t.id] != t.updatedAt)) {
        return 'These entries changed since. Nothing was undone.';
      }
      await _editLocked(guards, before, origin: CategoryWriteOrigin.undo);
      return null;
    });
  }

  Future<Map<String, int>> _storedStamps(Iterable<String> ids) async => {
    for (final t in await dao.txsByIds(ids)) t.id: t.updatedAt,
  };

  /// Entries of a deleted investment trade are skipped (restored only as a whole trade), with a message.
  Future<void> restoreFromTrash(Iterable<String> ids, {int? expectedDatasetGeneration}) async {
    final list = ids.toList();
    final r = await _checkedOrMessage(
      expectedDatasetGeneration ?? _stateGeneration,
      () => _restoreLocked(guards, list),
    );
    if (r?.$2 case final skipped?) _messages.add(skipped);
  }

  Future<void> deleteForever(Iterable<String> ids, {int? expectedDatasetGeneration}) =>
      _checkedOrMessage(expectedDatasetGeneration ?? _stateGeneration, () async {
        final list = ids.toList();
        final issue = await guards.purgeIssue(list);
        if (issue != null) throw _Refusal(issue);
        for (var i = 0; i < list.length; i += 500) {
          await dao.deleteFromTrash(list.sublist(i, min(i + 500, list.length)));
        }
        await _pruneSourcesLocked(list.toSet());
        await guards.afterPurge(list);
      });

  Future<void> emptyTrash({int? expectedDatasetGeneration}) =>
      _checkedOrMessage(expectedDatasetGeneration ?? _stateGeneration, () async {
        final purged = {for (final t in await dao.allTrash()) t.id};
        await dao.emptyTrash();
        await _pruneSourcesLocked(purged);
        await guards.afterEmptyTrash();
      });

  // ---- Locked helpers: caller holds the boundary inside one transaction; refusals throw [_Refusal] ----

  static const _goneMessage = 'Some entries were deleted meanwhile. Nothing was changed.';
  static const _referenceMessage =
      'A selected account or category is no longer available. Choose it again before saving.';

  Future<int> _trashLocked(LedgerGuards g, List<String> ids) async {
    final issue = await g.trashIssue(ids);
    if (issue != null) throw _Refusal(issue);
    return dao.moveToTrash(ids, _now);
  }

  /// Bulk edit of existing entries (contract `w.edit`). Returns the stored rows as they were before.
  /// [expectedUpdatedAt]: id → the `updatedAt` the caller read; a different stored value refuses.
  Future<List<Tx>> _editLocked(
    LedgerGuards g,
    List<Tx> list, {
    Map<String, int>? expectedUpdatedAt,
    CategoryWriteOrigin origin = CategoryWriteOrigin.ordinary,
  }) async {
    final stored = {for (final t in await dao.txsByIds(list.map((t) => t.id))) t.id: t};
    if (list.any((t) => !stored.containsKey(t.id))) throw const _Refusal(_goneMessage);
    if (expectedUpdatedAt != null &&
        expectedUpdatedAt.entries.any((e) => stored[e.key] != null && stored[e.key]!.updatedAt != e.value)) {
      throw const _Refusal(changedMessage);
    }
    // Guards first, as 0.4.2's bulk edit did (a linked entry gets its owner's message).
    final issue = await g.bulkIssue(list);
    if (issue != null) throw _Refusal(issue);
    final accounts = await dao.allAccounts(), categories = await dao.allCategories();
    for (final t in list) {
      final issue = categoryIssue(
        t.type,
        t.categoryId,
        categories,
        existing: true,
        previousCategoryId: stored[t.id]!.categoryId,
        origin: origin,
      );
      if (issue != null) throw _Refusal(issue);
      if (entryReferenceIssues(
        t.type,
        t.accountId,
        t.toAccountId,
        t.categoryId,
        accounts,
        categories,
        historicalCategoryId: stored[t.id]!.categoryId,
      )) {
        throw const _Refusal(_referenceMessage);
      }
    }
    final knownTags = {for (final tag in (await dao.snapshot()).tags) tag.id};
    for (final t in list) {
      final historical = stored[t.id]!.tags.split(',').toSet();
      if (t.tags.split(',').any((id) => id.isNotEmpty && !knownTags.contains(id) && !historical.contains(id))) {
        throw const _Refusal('A selected tag is no longer available. Choose your tags again before saving.');
      }
    }
    final now = _now;
    await dao.upsertTxs([
      for (final t in list)
        t.copyWith(createdAt: stored[t.id]!.createdAt, updatedAt: nextStamp(now, stored[t.id]!.updatedAt)),
    ], origin: origin);
    return [for (final t in list) stored[t.id]!];
  }

  static const changedMessage = 'This entry changed. Reload it first.';

  /// Restore from the bin. Ids a guard keeps "whole only" are skipped; returns (restored, skip message).
  Future<(int, String?)> _restoreLocked(LedgerGuards g, List<String> ids) async {
    final whole = await g.restoreOnlyAsWhole();
    final plain = ids.where((i) => !whole.contains(i)).toList();
    final restored = plain.isEmpty ? 0 : await dao.restoreFromTrash(plain);
    return (restored, await g.restoreSkipMessage(ids.where(whole.contains).toSet()));
  }

  /// Entry screen save: awaits the atomic write and reports the outcome. A navigation away does not abort
  /// it (Dart futures are not cancelled), so the caller never sees a false "not saved".
  Future<EntrySubmitResult> submitEntry(EntryWriteRequest request, {int? expectedDatasetGeneration}) async {
    final (_, message) = await _checked(expectedDatasetGeneration, () => _saveLocked(guards, request));
    return switch (message) {
      null => const EntrySaved(),
      replacedMessage => const EntryFailed('Your data was replaced. Review this entry before saving.'),
      failedMessage => const EntryFailed('Could not save. Your entry is still here; please try again.'),
      _ => EntryFailed(message),
    };
  }

  /// One entry request (contract `w.save`). Returns the ids of the entries it wrote (main entry first).
  Future<List<String>> _saveLocked(
    LedgerGuards guards,
    EntryWriteRequest request, {
    CategoryWriteOrigin origin = CategoryWriteOrigin.ordinary,
  }) async {
    final tx = requestTransaction(request);
    final recurring = switch (request) {
      RecurringTemplate(:final recurring) => recurring,
      _ => null,
    };
    final type = tx?.type ?? recurring!.type;
    final account = tx?.accountId ?? recurring!.accountId;
    final destination = tx?.toAccountId ?? recurring?.toAccountId;
    final category = tx?.categoryId ?? recurring?.categoryId;
    final snap = await dao.snapshot();
    final categories = snap.categories;
    final previous = tx == null ? null : snap.txs.where((row) => row.id == tx.id).firstOrNull;
    final oldCategory = previous?.categoryId;
    final categoryProblem = categoryIssue(
      type,
      category,
      categories,
      existing: previous != null,
      previousCategoryId: oldCategory,
      origin: origin,
    );
    if (categoryProblem != null) throw _Refusal(categoryProblem);
    if (entryReferenceIssues(
      type,
      account,
      destination,
      category,
      snap.accounts,
      categories,
      historicalCategoryId: oldCategory,
    )) {
      throw const _Refusal(_referenceMessage);
    }
    final issue = await guards.entryIssue(request);
    if (issue != null) throw _Refusal(issue);
    // A tag deleted since it was chosen must be chosen again; tags already on the saved row stay.
    final tagIds = (tx?.tags ?? recurring?.tags ?? '').split(',').where((t) => t.isNotEmpty).toList();
    if (tagIds.isNotEmpty) {
      final known = {for (final t in snap.tags) t.id};
      final missing = tagIds.where((t) => !known.contains(t)).toList();
      if (missing.isNotEmpty) {
        final kept =
            (tx != null
                ? snap.txs.where((t) => t.id == tx.id).firstOrNull?.tags
                : snap.recurring.where((r) => r.id == recurring!.id).firstOrNull?.tags) ??
            '';
        final keptSet = kept.split(',').toSet();
        if (missing.any((m) => !keptSet.contains(m))) {
          throw const _Refusal('A selected tag is no longer available. Choose your tags again before saving.');
        }
      }
    }
    if (tx != null && (await dao.trashIdsAmong([tx.id])).isNotEmpty) {
      throw const _Refusal('This entry is in the recycle bin. Restore it before saving changes.');
    }
    final stamped = tx == null ? null : _stamp(tx, previous);
    switch (request) {
      case SingleEntry():
        await dao.upsertTx(stamped!, origin: origin);
        return [stamped.id];
      case TransferEntry(:final fee):
        await dao.saveWithFee(stamped!, fee, _now);
        final saved = (await dao.txsByIds([stamped.id])).single;
        return [saved.id, if (saved.feeId != null) ...(await dao.feeEntryIds(saved.feeId!, saved.id))];
      case InstallmentEntry(:final months):
        final parts = installmentParts(stamped!, months);
        await dao.upsertTxs(parts);
        return [for (final p in parts) p.id];
      case RepeatingEntry(:final recurring):
        final now = _now;
        final before = {for (final t in await dao.txsByRecurring(recurring.id)) t.id};
        await dao.startRecurring(recurring, stamped!, recurringCutoff(now, runtime.settings.value), now);
        return [
          stamped.id,
          for (final t in await dao.txsByRecurring(recurring.id))
            if (t.id != stamped.id && !before.contains(t.id)) t.id,
        ];
      case RecurringTemplate(:final recurring):
        final before = {for (final t in await dao.txsByRecurring(recurring.id)) t.id};
        await dao.upsertRecurring(recurring);
        await _applyDueRecurringLocked();
        return [
          for (final t in await dao.txsByRecurring(recurring.id))
            if (!before.contains(t.id)) t.id,
        ];
    }
  }

  /// Saving contract item 3: a stored entry's `updatedAt` strictly increases; `createdAt` is kept on edit.
  Tx _stamp(Tx tx, Tx? stored) =>
      stored == null ? tx : tx.copyWith(createdAt: stored.createdAt, updatedAt: nextStamp(_now, stored.updatedAt));

  // ---- Accounts, groups, categories ----

  /// AccountEdit's fields and target balance commit together. The caller retains its stable new id
  /// and captured dataset generation; only AccountSaved permits closing the editor.
  Future<AccountSubmitResult> submitAccount(
    Account account, {
    required bool isNew,
    required int targetBalance,
    required int expectedDatasetGeneration,
  }) async {
    try {
      final result = await runtime.boundary.mutate<AccountSubmitResult>(
        () => runtime.db.transaction(() async {
          if (runtime.startup.value is! StartupReady) {
            return const AccountFailed('Wait for ledger recovery and scheduled entries to finish.');
          }
          if (expectedDatasetGeneration != runtime.datasetGeneration.value) {
            return const AccountFailed('Your data was replaced. Review this account before saving.');
          }
          final rows = await dao.snapshot();
          final current = rows.accounts.where((a) => a.id == account.id).firstOrNull;
          if (isNew && current != null) {
            return const AccountFailed('This account already exists. Reopen it before saving.');
          }
          if ((!isNew && (current == null || current.deleted)) || account.deleted) {
            return const AccountFailed('This account is no longer available. Reopen it before saving.');
          }
          if (account.name.trim().isEmpty) return const AccountFailed('Enter a name.');
          if (!rows.groups.any((g) => g.id == account.groupId) ||
              !rows.currencies.any((c) => c.code == account.currency)) {
            return const AccountFailed(
              'A selected group or currency is no longer available. Choose it again before saving.',
            );
          }
          if (account.payFromAccountId != null &&
              !rows.accounts.any((a) => a.id == account.payFromAccountId && !a.deleted)) {
            return const AccountFailed('The payment account is no longer available. Choose it again before saving.');
          }
          final issue = await guards.accountIssue([account]);
          if (issue != null) return AccountFailed(issue);
          // AccountEdit uses the complete ledger balance, including future rows,.
          // BigInt avoids wrapping before checking whether one valid Difference entry can reach target.
          final balance = _exactAccountBalance(rows.txs, account.id);
          final max = BigInt.from(9223372036854775807);
          final difference = BigInt.from(targetBalance) - balance;
          if (balance > max || balance < -max - BigInt.one || difference.abs() > max) {
            return const AccountFailed('Balance exceeds supported range. Review the amount before saving.');
          }
          final kept = await guards.saveAccounts(dao, [account]);
          if (difference != BigInt.zero) {
            final opening = isNew || await _accountHasNoHistory(account.id, rows.txs);
            await _recordBalanceAdjustment(account.id, difference.toInt(), opening: opening);
          }
          return AccountSaved(currencyKept: kept);
        }),
      );
      if (result case AccountSaved(currencyKept: true)) {
        _messages.add('Currency not changed: money in this account is reserved for goals.');
      }
      return result;
    } on _Refusal catch (e) {
      return AccountFailed(e.message);
    } catch (_) {
      return const AccountFailed('Could not save. Review the account and try again.');
    }
  }

  BigInt _exactAccountBalance(Iterable<Tx> rows, String accountId) {
    var total = BigInt.zero;
    for (final row in rows) {
      final amount = BigInt.from(row.amount);
      switch (row.type) {
        case TxType.income:
          if (row.accountId == accountId) total += amount;
        case TxType.expense:
          if (row.accountId == accountId) total -= amount;
        case TxType.transfer:
          if (row.accountId == accountId) total -= amount;
          if (row.toAccountId == accountId) total += BigInt.from(row.toAmount ?? row.amount);
        default:
          throw StateError('Unknown transaction type');
      }
    }
    return total;
  }

  Future<void> saveAccount(Account a) => saveAccounts([a]);

  /// One boundary: the feature checks and the Goals save cannot be split by another write.
  Future<void> saveAccounts(List<Account> a) async {
    final (issue, kept) = await runtime.boundary.mutate(() async {
      final issue = await guards.accountIssue(a);
      if (issue != null) return (issue, false);
      return (null, await guards.saveAccounts(dao, a));
    });
    if (issue != null) {
      _messages.add(issue);
    } else if (kept) {
      _messages.add('Currency not changed: money in this account is reserved for goals.');
    }
  }

  Future<void> saveGroup(AccountGroup g) => _write(() => dao.upsertGroup(g));

  /// New account and an optional opening balance, committed together.
  Future<void> addAccount(Account a, int opening, {int? expectedDatasetGeneration}) =>
      _checkedOrMessage(expectedDatasetGeneration ?? _stateGeneration, () async {
        await dao.upsertAccount(a);
        if (opening != 0) await _recordBalanceAdjustment(a.id, opening, opening: true);
      });

  /// Replaces this setup session's own opening balance, or removes its unused account. Skip accounts
  /// that acquired other references while setup was open, including entries in the recycle bin.
  Future<String?> reconcileSetupAccount({
    required String id,
    required Account? account,
    required String openingId,
    required int openingMinor,
    required int expectedDatasetGeneration,
  }) async {
    final (_, message) = await _checked(expectedDatasetGeneration, () async {
      final rows = await dao.snapshot();
      final previous = rows.accounts.where((row) => row.id == id).firstOrNull;
      final entries = rows.txs.where((row) => row.accountId == id || row.toAccountId == id);
      if (previous != null &&
          (previous.deleted ||
              entries.any((row) => row.id != openingId || !row.isOpeningBalance) ||
              await dao.accountHasTrash(id) ||
              rows.accounts.any((row) => row.payFromAccountId == id) ||
              rows.recurring.any((row) => row.accountId == id || row.toAccountId == id) ||
              rows.bookmarks.any((row) => row.accountId == id || row.toAccountId == id))) {
        return;
      }
      if (account == null) {
        if (previous == null || await guards.accountIssue([previous.copyWith(deleted: true)]) != null) return;
        await dao.deleteTxs([openingId]);
        await dao.deleteSetupAccount(id);
        return;
      }
      if (await guards.accountIssue([account]) case final issue?) throw _Refusal(issue);
      await guards.saveAccounts(dao, [account]);
      if (_exactAccountBalance(entries, id) == BigInt.from(openingMinor)) return;
      await dao.deleteTxs([openingId]);
      if (openingMinor != 0) await _recordBalanceAdjustment(id, openingMinor, opening: true, id: openingId);
    });
    return message;
  }

  /// Sets an account's balance to [target] by adding the difference to the stored balance (the complete
  /// ledger, as AccountEdit uses). [current] is what the screen showed; it is no longer trusted (gap 5).
  Future<void> setBalance(String accountId, int current, int target, {int? expectedDatasetGeneration}) =>
      _checkedOrMessage(expectedDatasetGeneration ?? _stateGeneration, () async {
        final rows = await dao.txsOnAccount(accountId);
        final difference = BigInt.from(target) - _exactAccountBalance(rows, accountId);
        if (difference.abs() > BigInt.from(9223372036854775807)) {
          throw const _Refusal('Balance exceeds supported range. Review the amount before saving.');
        }
        if (difference != BigInt.zero) {
          final opening = await _accountHasNoHistory(accountId, rows);
          await _recordBalanceAdjustment(accountId, difference.toInt(), opening: opening);
        }
      });

  Future<bool> _accountHasNoHistory(String accountId, Iterable<Tx> live) async =>
      !live.any((row) => row.accountId == accountId || row.toAccountId == accountId) &&
      !await dao.accountHasTrash(accountId);

  Future<void> _recordBalanceAdjustment(String accountId, int difference, {required bool opening, String? id}) async {
    if (BigInt.from(difference).abs() > BigInt.from(9223372036854775807)) {
      throw const _Refusal('Balance exceeds supported range. Review the amount before saving.');
    }
    await dao.ensureSystemCategories();
    final type = difference > 0 ? TxType.income : TxType.expense;
    final now = _now;
    await _saveLocked(
      guards,
      SingleEntry(
        Tx(
          id: id ?? _newId(),
          type: type,
          date: now,
          accountId: accountId,
          amount: difference.abs(),
          categoryId: SystemCategories.forAdjustment(type, opening: opening),
          note: 'Difference',
          createdAt: now,
          updatedAt: now,
        ),
      ),
      origin: CategoryWriteOrigin.balanceAdjustment,
    );
  }

  Future<void> saveCategory(Category c) => saveCategories([c]);
  Future<void> saveCategories(List<Category> categories) async {
    try {
      await _write(() => dao.upsertCategories(categories));
    } on LedgerInvariantViolation catch (e) {
      _messages.add(e.message);
    }
  }

  /// First-run category presets own only the supplied IDs. Check leaf rows before their parents so
  /// child references keep a parent alive even when a different preset is selected.
  Future<String?> reconcileSetupCategories({
    required Set<String> owned,
    required List<Category> desired,
    required int expectedDatasetGeneration,
  }) async {
    final (_, message) = await _checked(expectedDatasetGeneration, () async {
      final rows = await dao.snapshot();
      final desiredIds = {for (final row in desired) row.id};
      final obsolete = rows.categories.where((row) => owned.contains(row.id) && !desiredIds.contains(row.id));
      for (final category in [
        ...obsolete.where((row) => row.parentId != null),
        ...obsolete.where((row) => row.parentId == null),
      ]) {
        final id = category.id;
        if (await dao.categoryInUse(id) ||
            await guards.usesCategory(id) ||
            rows.recurring.any((row) => row.categoryId == id) ||
            rows.bookmarks.any((row) => row.categoryId == id) ||
            rows.budgets.any((row) => row.categoryId == id)) {
          continue;
        }
        await dao.deleteCategory(id);
      }
      final stored = {for (final row in rows.categories) row.id};
      await dao.upsertCategories([
        for (final row in desired)
          if (!stored.contains(row.id)) row,
      ]);
    });
    return message;
  }

  /// Categories still used are archived rather than removed, so history keeps its labels. "Used" is read
  /// from the database inside the write, not from screen state (gap 4).
  Future<void> deleteCategory(Category c, {int? expectedDatasetGeneration}) =>
      _checkedOrMessage(expectedDatasetGeneration ?? _stateGeneration, () async {
        if (await dao.categoryInUse(c.id) || await guards.usesCategory(c.id)) {
          await dao.upsertCategory(c.copyWith(archived: true));
        } else {
          await dao.deleteCategory(c.id);
        }
      });

  // ---- Recurring, bookmarks, budgets, tags, settings ----

  Future<void> deleteRecurring(String id) => _write(() => dao.deleteRecurring(id));
  Future<void> saveBookmark(Bookmark b) => _write(() => dao.upsertBookmark(b));
  Future<void> deleteBookmark(String id) => _write(() => dao.deleteBookmark(id));
  Future<void> saveBudget(Budget b) => _write(() => dao.upsertBudget(b));
  Future<void> deleteBudget(String id) => _write(() => dao.deleteBudget(id));
  Future<void> saveTag(Tag t) => _write(() => dao.upsertTag(t));
  Future<void> deleteTag(String id) => _guarded(() async {
    final issue = await guards.tagIssue(id);
    if (issue != null) return issue;
    await dao.deleteTag(id);
    return null;
  });
  Future<void> saveCurrencyRate(Currency c) => _write(() => dao.upsertCurrency(c));

  /// Adds an explicitly configured secondary currency without changing the main currency or a rate
  /// another action has already set. The rate is quoted against the main currency the prompt showed.
  Future<String?> addSecondaryCurrencyIfMissing(
    Currency currency, {
    required String expectedMainCurrency,
    required int expectedDatasetGeneration,
  }) async {
    final (_, message) = await _checked(expectedDatasetGeneration, () async {
      final rows = await dao.snapshot();
      if (!rows.currencies.any((c) => c.main && c.code == expectedMainCurrency)) {
        throw const _Refusal('The main currency changed. Review the rate and try again.');
      }
      if (currency.main || !currency.rate.isFinite || currency.rate <= 0) {
        throw const _Refusal('Enter an exchange rate above zero.');
      }
      if (!rows.currencies.any((c) => c.code == currency.code)) await dao.upsertCurrency(currency);
    });
    return message;
  }

  /// First-run setup (F8): makes [code] the only, main currency, replacing the fresh-install seed row.
  /// Refused (message, nothing changed) once the ledger has an account or entry: converting existing
  /// money is not something setup does.
  Future<String?> setFirstMainCurrency(String code, String name, String sign) async {
    final (_, message) = await _checked(_stateGeneration, () async {
      final rows = await dao.snapshot();
      if (rows.accounts.isNotEmpty || rows.txs.isNotEmpty) {
        throw const _Refusal('The main currency can be chosen only before you add accounts or entries.');
      }
      await runtime.db.delete(runtime.db.currencies).go();
      await dao.upsertCurrency(Currency(code: code, name: name, symbol: sign, rate: 1, main: true));
    });
    return message;
  }

  /// Screens follow at once; the store write and catch-up hold the boundary.
  Future<void> updateSettings(Settings s) {
    runtime.settings.value = s;
    return _write(() async {
      await runtime.settingsStore.save(s);
      runtime.settings.value = s;
      await _applyDueRecurringLocked();
    });
  }

  /// Adds the entries recurring schedules owe, then moves their next date on. Caller holds the boundary.
  Future<void> _applyDueRecurringLocked() async {
    final now = _now;
    await dao.generateDueRecurring(recurringCutoff(now, runtime.settings.value), now);
  }
}

class _NoGuards extends LedgerGuards {
  const _NoGuards();
}

/// Runs several feature guards: the first refusal wins; whole-trade ids are combined; the account save
/// goes to the one guard that owns it ([accountSaver], Goals), else the plain save. Startup hooks run in
/// [startupOrder] when supplied, or in [guards] order otherwise. Investment
/// catch-up runs before Goals is marked ready.
class CompositeGuards extends LedgerGuards {
  const CompositeGuards(this.guards, {this.accountSaver, this.startupOrder});
  final List<LedgerGuards> guards;
  final LedgerGuards? accountSaver;
  final List<LedgerGuards>? startupOrder;

  Future<String?> _first(Future<String?> Function(LedgerGuards g) f) async {
    for (final g in guards) {
      final m = await f(g);
      if (m != null) return m;
    }
    return null;
  }

  @override
  Future<String?> trashIssue(List<String> ids) => _first((g) => g.trashIssue(ids));
  @override
  Future<String?> bulkIssue(List<Tx> updated) => _first((g) => g.bulkIssue(updated));
  @override
  Future<String?> entryIssue(EntryWriteRequest request) => _first((g) => g.entryIssue(request));
  @override
  Future<String?> accountIssue(List<Account> accounts) => _first((g) => g.accountIssue(accounts));
  @override
  Future<String?> tagIssue(String tagId) => _first((g) => g.tagIssue(tagId));
  @override
  Future<String?> purgeIssue(List<String> ids) => _first((g) => g.purgeIssue(ids));
  @override
  Future<bool> usesCategory(String categoryId) async {
    for (final g in guards) {
      if (await g.usesCategory(categoryId)) return true;
    }
    return false;
  }

  @override
  Future<Set<String>> restoreOnlyAsWhole() async => {for (final g in guards) ...await g.restoreOnlyAsWhole()};
  @override
  Future<String?> restoreSkipMessage(Set<String> ids) async {
    for (final g in guards) {
      final mine = (await g.restoreOnlyAsWhole()).intersection(ids);
      if (mine.isNotEmpty) return g.restoreSkipMessage(mine);
    }
    return null;
  }

  @override
  bool hasOwner(String key) => guards.any((g) => g.hasOwner(key));
  @override
  LedgerGuards excluding(String key) => CompositeGuards(
    [for (final g in guards) g.excluding(key)],
    accountSaver: accountSaver?.excluding(key),
    startupOrder: startupOrder,
  );
  @override
  Future<void> afterPurge(List<String> ids) async {
    for (final g in guards) {
      await g.afterPurge(ids);
    }
  }

  @override
  Future<void> afterEmptyTrash() async {
    for (final g in guards) {
      await g.afterEmptyTrash();
    }
  }

  @override
  Future<bool> saveAccounts(OrbitDao dao, List<Account> accounts) =>
      (accountSaver ?? const _NoGuards()).saveAccounts(dao, accounts);
  @override
  Future<void> onStartupLocked() async {
    for (final g in startupOrder ?? guards) {
      await g.onStartupLocked();
    }
  }
}
