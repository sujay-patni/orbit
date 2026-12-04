import 'dart:async';

import 'package:orbit/core/database/orbit_dao.dart' show RestoreReceipt;
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

/// One application-scoped instance, shared by ALL portable mutations and restore/backup capture
///. Not reentrant: code inside [mutate] calls DAO methods directly.
/// Startup recovery must finish before publishing the ledger or starting background producers.
class RestoreMutationBoundary {
  Future<void> _tail = Future.value();
  int _revision = 0;
  final _changes = StreamController<int>.broadcast(sync: true);

  /// Bumped after every [mutate]; an early "data changed" hint for open previews, not the commit check.
  int get revision => _revision;
  Stream<int> get revisions => _changes.stream;

  Future<T> _locked<T>(Future<T> Function() block) {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    return previous.then((_) => block()).whenComplete(done.complete);
  }

  Future<T> mutate<T>(Future<T> Function() block) => _locked(() async {
    try {
      return await block();
    } finally {
      _changes.add(++_revision);
    }
  });

  /// Consistent reads (capture, preview, integrity) that must not interleave with writes.
  Future<T> read<T>(Future<T> Function() block) => _locked(block);
}

class RestoreCandidate {
  const RestoreCandidate(this.sourceLabel, this.snapshot, this.identitiesComparable, {this.warnings = const []});
  final String sourceLabel;
  final RestoreSnapshot snapshot;
  final bool identitiesComparable;
  final List<String> warnings;
}

/// Token is process-local. Never save the candidate or token to restorable UI state.
class PreparedRestore {
  const PreparedRestore(this.token, this.sourceLabel, this.preview);
  final String token;
  final String sourceLabel;
  final RestorePreview preview;
}

sealed class RestoreCommitResult {
  const RestoreCommitResult();
}

class RestoreSuccess extends RestoreCommitResult {
  const RestoreSuccess();
}

class RestoreStale extends RestoreCommitResult {
  const RestoreStale();
}

class RestoreBlocked extends RestoreCommitResult {
  const RestoreBlocked(this.reason);
  final String reason;
}

/// A terminal failure is only returned once baseline recovery has completed.
class RestoreFailed extends RestoreCommitResult {
  const RestoreFailed(this.reason);
  final String reason;
}

/// No normal mutation/ledger UI may resume until startup recovery resolves this state.
class RestoreRecoveryRequired extends RestoreCommitResult {
  const RestoreRecoveryRequired(this.reason);
  final String reason;
}

abstract interface class RestoreGateway {
  Future<PreparedRestore> prepare(RestoreCandidate candidate);
  Future<PreparedRestore> refresh(String token);
  Future<RestoreCommitResult> commit(String token);
  Future<IntegrityReport> inspectCurrent();
  void discard(String token);
}

/// Raw input expanded with the ONE shared recurrence planner and a fixed cutoff/time/IDs.
class EffectiveRestore {
  const EffectiveRestore(this.snapshot, this.generatedRecurringCount, this.cutoffIdentity);
  final RestoreSnapshot snapshot;
  final int generatedRecurringCount;
  final String cutoffIdentity;
}

/// Only an opaque operation ID; the financial payload stays in private storage.
class RestoreJournalHandle {
  const RestoreJournalHandle(this.operationId);
  final String operationId;
}

/// Restore storage adapter. Every method is called with [boundary] held, except
/// [cutoffIdentity], which must be pure. Do not reacquire the non-reentrant boundary inside them.
abstract interface class RestoreStorage {
  RestoreMutationBoundary get boundary;
  Future<RestoreSnapshot> capture();
  Future<EffectiveRestore> expand(RestoreSnapshot candidate);
  String cutoffIdentity(Settings settings);

  /// Checked all-entry balances. Must throw on overflow or incomplete input.
  Map<String, int> ledgerBalances(OrbitData data);

  /// Module findings against the incoming ledger.
  List<Finding> moduleFindings(RestoreModuleSnapshot module, OrbitData data);
  Future<RestoreJournalHandle> stage(String operationId, RestoreSnapshot baseline, RestoreSnapshot incoming);
  Future<bool> replaceIfUnchanged(String expectedFingerprint, RestoreSnapshot incoming, RestoreReceipt receipt);
  Future<void> savePortableSettings(Settings settings);
  Future<void> rollback(RestoreJournalHandle journal);
  Future<void> discardUnapplied(RestoreJournalHandle journal);
  Future<void> afterReplacement(String operationId);
  Future<void> complete(RestoreJournalHandle journal);
  Future<void> recoverBeforeStartup();
}

class _Pending {
  _Pending(this.original, this.effective, this.prepared);
  final RestoreCandidate original;
  final EffectiveRestore effective;
  final PreparedRestore prepared;
}

/// Feature orchestration. Dart futures cannot be cancelled from outside,
/// so once staging starts the replacement always runs to a recorded outcome.
class RestoreCoordinator implements RestoreGateway {
  RestoreCoordinator(this.storage, {String Function()? newId}) : _newId = newId ?? const Uuid().v4;
  final RestoreStorage storage;
  final String Function() _newId;
  final _pending = <String, _Pending>{};

  static const _expired = 'This preview has expired. Read the backup again.';

  @override
  Future<PreparedRestore> prepare(RestoreCandidate candidate) =>
      storage.boundary.read(() => _prepareLocked(_frozen(candidate), _newId()));

  Future<PreparedRestore> _prepareLocked(RestoreCandidate candidate, String token) async {
    final current = await storage.capture();
    // Invalid raw candidates must never be fed into recurring generation's legacy fallbacks.
    final rawReport = RestorePreviewService.report(candidate.snapshot, storage.moduleFindings);
    final hasModuleError = candidate.snapshot.modules.any(
      (m) => m.findings.any((f) => f.severity == Severity.blocking),
    );
    final effective = rawReport.canReplace && !hasModuleError
        ? await storage.expand(candidate.snapshot)
        : EffectiveRestore(candidate.snapshot, 0, storage.cutoffIdentity(candidate.snapshot.settings));
    final preview = RestorePreviewService.compare(
      current,
      effective.snapshot,
      storage.ledgerBalances,
      identitiesComparable: candidate.identitiesComparable,
      warnings: candidate.warnings,
      generatedRecurringCount: effective.generatedRecurringCount,
      moduleFindings: storage.moduleFindings,
    );
    final prepared = PreparedRestore(token, candidate.sourceLabel, preview);
    _pending[token] = _Pending(candidate, effective, prepared);
    return prepared;
  }

  @override
  Future<PreparedRestore> refresh(String token) => storage.boundary.read(() {
    final old = _pending[token];
    if (old == null) throw StateError(_expired);
    // Always expand the original decoded candidate, never the previously generated rows.
    return _prepareLocked(old.original, token);
  });

  @override
  Future<IntegrityReport> inspectCurrent() =>
      storage.boundary.read(() async => RestorePreviewService.report(await storage.capture(), storage.moduleFindings));

  @override
  Future<RestoreCommitResult> commit(String token) => storage.boundary.mutate(() async {
    final p = _pending[token];
    if (p == null) return const RestoreBlocked(_expired);
    if (!p.prepared.preview.canReplace) return const RestoreBlocked('The backup has blocking integrity findings.');
    final RestoreSnapshot current;
    try {
      current = await storage.capture();
    } catch (_) {
      return const RestoreFailed('Current data could not be captured. Nothing was replaced.');
    }
    if (RestorePreviewService.fingerprint(current) != p.prepared.preview.baselineFingerprint ||
        storage.cutoffIdentity(p.effective.snapshot.settings) != p.effective.cutoffIdentity) {
      return const RestoreStale();
    }

    final operationId = _newId();
    final RestoreJournalHandle journal;
    try {
      journal = await storage.stage(operationId, current, p.effective.snapshot);
    } catch (_) {
      return const RestoreFailed('A verified recovery copy could not be saved. Nothing was replaced.');
    }
    var transactionAttempted = false;
    try {
      transactionAttempted = true;
      final replaced = await storage.replaceIfUnchanged(
        p.prepared.preview.baselineFingerprint,
        p.effective.snapshot,
        RestoreReceipt(operationId: operationId, candidateFingerprint: p.prepared.preview.candidateFingerprint),
      );
      if (!replaced) {
        await storage.discardUnapplied(journal);
        return const RestoreStale();
      }
      await storage.savePortableSettings(p.effective.snapshot.settings);
    } catch (_) {
      // Includes uncertainty about whether the DB committed: the adapter inspects its receipt
      // and rolls back rather than guessing from this exception.
      try {
        if (transactionAttempted) {
          await storage.rollback(journal);
        } else {
          await storage.discardUnapplied(journal);
        }
        _pending.remove(token);
        return const RestoreFailed('Replacement failed. The previous data and settings were restored.');
      } catch (_) {
        _pending.remove(token);
        return const RestoreRecoveryRequired('Replacement needs recovery before the ledger can be opened.');
      }
    }
    try {
      await storage.afterReplacement(operationId);
      await storage.complete(journal);
      _pending.remove(token);
      return const RestoreSuccess();
    } catch (_) {
      // Data/settings are coherent but effects/completion still need idempotent replay.
      _pending.remove(token);
      return const RestoreRecoveryRequired('Replacement needs recovery to finish updating linked features.');
    }
  });

  @override
  void discard(String token) => _pending.remove(token);

  /// Copies every list so later caller mutation cannot change the prepared candidate.
  static RestoreCandidate _frozen(RestoreCandidate c) {
    final d = c.snapshot.data;
    final data = OrbitData(
      groups: List.unmodifiable(d.groups),
      accounts: List.unmodifiable(d.accounts),
      categories: List.unmodifiable(d.categories),
      txs: List.unmodifiable(d.txs),
      recurring: List.unmodifiable(d.recurring),
      currencies: List.unmodifiable(d.currencies),
      bookmarks: List.unmodifiable(d.bookmarks),
      budgets: List.unmodifiable(d.budgets),
      tags: List.unmodifiable(d.tags),
      memos: List.unmodifiable(d.memos),
      settings: d.settings,
    );
    final s = c.snapshot;
    return RestoreCandidate(
      c.sourceLabel,
      RestoreSnapshot(
        data,
        s.settings,
        s.trashCount,
        trashFingerprint: s.trashFingerprint,
        findings: List.unmodifiable(s.findings),
        modules: List.unmodifiable([
          for (final m in s.modules)
            RestoreModuleSnapshot(m.name, Map.unmodifiable(m.rows), findings: List.unmodifiable(m.findings)),
        ]),
      ),
      c.identitiesComparable,
      warnings: List.unmodifiable(c.warnings),
    );
  }
}
