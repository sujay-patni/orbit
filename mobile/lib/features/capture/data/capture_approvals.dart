/// One-tap and batch approve for inbox items (PLAN rev 7, phase A row 8 and section 7.3).
///
/// Each approve is one `store.atomic(generation, block, source: capture/<payment key>/1)`. Inside the block the item is
/// re-read and re-checked (open, same revision, no warnings, complete proposal, not a transfer); then the entry is
/// saved and the item is marked saved in the same transaction. A retry gets [AlreadySaved] and writes nothing.
/// Batch first dry-runs every selected item with `store.check`, so the screen can show "N of M cannot be saved,
/// and why" before anything is written; then it runs one atomic per item.
/// Capture's own-table updates outside a save go through [CaptureRepository] (its own boundary), never nested.
library;

import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/seed_currency.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_proposer.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/rules/rules.dart' show CategorisationRule, RuleCodec, RulesModule;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart' show newId;
import 'package:orbit/shared/ledger/domain/periods.dart' show recurringCutoff;
import 'package:orbit/shared/ledger/domain/recurring_planner.dart' show planDueRecurring;

part 'capture_review.dart';

/// What happened (or, for a dry run, would happen) to one item.
sealed class ApprovalOutcome {
  const ApprovalOutcome(this.itemId);
  final String itemId;
}

/// Saved (or would save). [entryIds] is empty for a dry run.
class Approved extends ApprovalOutcome {
  const Approved(super.itemId, this.entryIds);
  final List<String> entryIds;
}

/// The payment was saved before (this source is already in the ledger). Nothing written; the item is closed.
class ApprovedEarlier extends ApprovalOutcome {
  const ApprovedEarlier(super.itemId);
}

/// Cannot be saved with one tap. [reason] is user-safe and never contains an amount.
class NotApproved extends ApprovalOutcome {
  const NotApproved(super.itemId, this.reason);
  final String reason;
}

/// A batch run: the outcome per item in the order given, plus the entries saved (for Undo).
class ApprovalRun {
  const ApprovalRun(this.outcomes);
  final List<ApprovalOutcome> outcomes;

  List<Approved> get approved => [
    for (final o in outcomes)
      if (o is Approved) o,
  ];
  List<NotApproved> get refused => [
    for (final o in outcomes)
      if (o is NotApproved) o,
  ];
  int get earlier => outcomes.whereType<ApprovedEarlier>().length;
  List<String> get entryIds => [for (final a in approved) ...a.entryIds];
}

class CaptureApprovals {
  CaptureApprovals(this.store, this.repository, {int Function()? clock, String Function()? ids})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
      _ids = ids ?? newId;

  final LedgerStore store;
  final CaptureRepository repository;
  final int Function() _clock;
  final String Function() _ids;

  static const sourceKind = 'capture';
  static const changed = 'This item changed. Refresh and try again.';
  static const needsReview = 'Needs a look first: use Review / Save.';
  static const transfer = 'Transfers open in the editor: use Review / Save.';
  static const replaced = 'Your data was replaced. Reopen capture.';
  static const alreadyLinked = 'Already linked to another payment.';
  static const notCandidate = 'That entry no longer matches this payment. Refresh and try again.';
  static const notTrusted = 'Not saved automatically: it needs your review.';

  /// Items the inbox offers for one-tap and batch approve: open, no warnings, a complete proposal, not a transfer.
  /// [rules] / [targets] as the inbox last read them; the block re-checks against the database.
  static bool offered(CaptureItem item, CaptureProposal proposal) =>
      item.state == ItemState.open &&
      item.match.warnings.isEmpty &&
      proposal.complete &&
      proposal.ruleIssues.isEmpty &&
      proposal.type != TxType.transfer &&
      proposal.categoryId != null;

  Future<List<CategorisationRule>> _rules(OrbitDao dao) async => RuleCodec.decodeRows({
    for (final row in await dao.db.select(dao.db.categorisationRules).get()) row.id: row.ruleJson,
  });

  Future<Set<String>> offeredIds(List<CaptureItem> items) => store.runtime.boundary.read(() async {
    if (items.isEmpty) return <String>{};
    final dao = store.dao;
    final ledger = await dao.snapshot();
    final rules = await _rules(dao);
    final targets = RulesModule.targets(ledger);
    final rows = {for (final row in ledger.txs) row.id: row};
    return {
      for (final item in items)
        if (offered(
          item,
          CaptureProposer.propose(
            item,
            rules: rules,
            targets: targets,
            purchase: rows[item.match.refundOf],
          ),
        ))
          item.id,
    };
  });

  static EntrySource sourceFor(CaptureItem item) => EntrySource(sourceKind, item.paymentKey, 1);

  /// Approves one item. [expected] is the item as the screen showed it.
  Future<ApprovalOutcome> approve(CaptureItem expected, {required int generation}) async =>
      (await _run([expected], generation: generation, dryRun: false)).outcomes.single;

  /// Dry run for every item; writes nothing.
  Future<ApprovalRun> check(List<CaptureItem> expected, {required int generation}) =>
      _run(expected, generation: generation, dryRun: true);

  /// One atomic per item, in order. Items refused here (the dry run is only a forecast) stay in the inbox.
  Future<ApprovalRun> approveAll(List<CaptureItem> expected, {required int generation}) =>
      _run(expected, generation: generation, dryRun: false);

  /// Undo for the last approve / batch (R1 ruling 34, PLAN 9): one atomic that moves the saved entries to the bin.
  /// No source, so the capture source is not consulted; the link survives the bin and the items stay saved, so
  /// they are not re-offered. Restoring from the bin brings the entries back still linked.
  Future<AtomicResult> undo(List<String> entryIds, {required int generation}) =>
      store.atomic(generation, (w) => w.trash(entryIds));

  /// Trusted auto-save (phase C, D3, ruling 34): every open item a trusted rule may save is saved through the
  /// same block and source as Approve, one atomic each, and listed under "Saved automatically". The block
  /// re-checks D3 against the database; anything refused simply stays in the inbox for review.
  ///
  /// This is the step after every capture pass (inbox refresh and R1's background hook, ruling 35), so it first
  /// does capture's housekeeping: message-text retention (D1), dropping trust whose rule is gone (8.6) and, while
  /// capture is on, linking late keys ([linkLateKeys]). Housekeeping failures never block saving.
  Future<ApprovalRun> autoSave({required int generation}) async {
    final canProcess = store.runtime.capturePassGuard();
    if (!canProcess() || store.runtime.datasetGeneration.value != generation) return const ApprovalRun([]);
    try {
      await repository.applyRetention(expectedGeneration: generation, canProcess: canProcess);
      await repository.dropStaleTrust(expectedGeneration: generation, canProcess: canProcess);
    } catch (_) {
      // Data replaced meanwhile, or a housekeeping write failed: the next pass retries.
    }
    final config = await repository.config();
    if (!canProcess() || !config.settings.enabled) return const ApprovalRun([]);
    await _linkRecurring(generation, canProcess);
    await linkLateKeys(generation: generation, canProcess: canProcess);
    if (!canProcess()) return const ApprovalRun([]);
    if (config.trusted.isEmpty) return const ApprovalRun([]);
    final open = await repository.openItems();
    if (open.isEmpty) return const ApprovalRun([]);
    final ledger = await OrbitDao(store.runtime.db).snapshot();
    final rules = RuleCodec.decodeRows({
      for (final r in await store.runtime.db.select(store.runtime.db.categorisationRules).get()) r.id: r.ruleJson,
    });
    final targets = RulesModule.targets(ledger);
    final candidates = [
      for (final i in open)
        if (CaptureProposer.autoSaveEligible(
          i,
          CaptureProposer.propose(i, rules: rules, targets: targets),
          config,
          baseCurrency: _baseCurrency(ledger),
        ))
          i,
    ];
    if (candidates.isEmpty) return const ApprovalRun([]);
    return _run(candidates, generation: generation, dryRun: false, canAutoSave: canProcess);
  }

  Future<void> _linkRecurring(int generation, CapturePassGuard canProcess) async {
    final open = await repository.openItems();
    if (open.isEmpty || !canProcess()) return;
    final ledger = await OrbitDao(store.runtime.db).snapshot();
    if (!ledger.txs.any((tx) => tx.recurringId != null)) return;
    final resolver = AccountResolver(await repository.config(), ledger.accounts);
    final captured = await repository.capturedTxIds();
    for (final item in open) {
      if (!canProcess()) return;
      final candidate = CaptureMatcher.recurringCandidate(item, open, ledger.txs, resolver, capturedTxIds: captured);
      if (candidate != null) {
        await _linkEntry(item, candidate, generation: generation, canAutoLink: canProcess);
      }
    }
  }

  /// "Already entered" (PLAN 2.4, 7.3): the payment is an entry you typed. One atomic under the payment's own
  /// source links [txId] and closes the item; nothing new is saved. [txId] must still be one of the item's
  /// typed-entry candidates when re-checked against the ledger. A retry is AlreadySaved and writes nothing.
  Future<ApprovalOutcome> linkTyped(CaptureItem expected, String txId, {required int generation}) =>
      _linkEntry(expected, txId, generation: generation);

  Future<ApprovalOutcome> _linkEntry(
    CaptureItem expected,
    String txId, {
    required int generation,
    CapturePassGuard? canAutoLink,
  }) async {
    if (store.runtime.datasetGeneration.value != generation) return NotApproved(expected.id, replaced);
    final result = await store.atomic(generation, (w) async {
      final current = await repository.item(expected.id);
      if (current == null || current.state != ItemState.open || current.revision != expected.revision) {
        w.refuse(changed);
      }
      if (current.match.duplicateOf != null) w.refuse(needsReview);
      final claimed = await repository.capturedTxIds();
      final ledger = await OrbitDao(w.db).snapshot();
      final config = await repository.config();
      final open = await repository.openItems();
      final resolver = AccountResolver(config, ledger.accounts);
      if (canAutoLink != null) {
        final candidate = CaptureMatcher.recurringCandidate(
          current,
          open,
          ledger.txs,
          resolver,
          capturedTxIds: claimed,
        );
        if (!canAutoLink() ||
            !config.settings.enabled ||
            candidate != txId ||
            (await repository.entriesLinkedTo(current)).isNotEmpty) {
          w.refuse(notCandidate);
        }
      } else {
        final tx = ledger.txs.where((row) => row.id == txId).firstOrNull;
        final wasClaimed = claimed.contains(txId);
        if (wasClaimed) {
          if (tx == null || tx.type != TxType.transfer || !await repository.hasOppositeTransferLink(tx, current)) {
            w.refuse(alreadyLinked);
          }
          claimed.remove(txId);
        }
        final match = CaptureMatcher.assess(
          current,
          open,
          ledger.txs,
          resolver,
          capturedTxIds: claimed,
        );
        if (!match.typedCandidates.contains(txId) || (wasClaimed && match.typedDeltas.containsKey(txId))) {
          w.refuse(notCandidate);
        }
      }
      await w.link([txId]);
      if (!await repository.markSavedInTransaction(current.id)) w.refuse(changed);
      if (canAutoLink?.call() == false) w.refuse(changed);
    }, source: sourceFor(expected));
    switch (result) {
      case AlreadySaved():
        try {
          await repository.markSaved(
            expected.id,
            expectedRevision: expected.revision,
            expectedGeneration: generation,
            canProcess: canAutoLink,
          );
        } on StateError catch (_) {}
        return ApprovedEarlier(expected.id);
      case Saved():
        return Approved(expected.id, [txId]);
      case Refused(:final message) || Failed(:final message):
        return NotApproved(expected.id, message);
    }
  }

  /// D6: the purchase a refund item was matched to, as the ledger shows it now.
  Tx? refundPurchase(CaptureItem item) {
    final id = item.match.refundOf;
    return id == null ? null : store.state.txs.where((t) => t.id == id).firstOrNull;
  }

  /// The typed entries in match order, as the ledger shows them now.
  List<Tx> typedCandidates(CaptureItem item) {
    final byId = {for (final tx in store.state.txs) tx.id: tx};
    return [for (final id in item.match.typedCandidates) ?byId[id]];
  }

  /// Late message for a payment already saved (PLAN 7.3 line "late SMS", 8.5): the SMS that follows a saved
  /// notification (or the other way round) adds a second payment key to the item. Each extra key is attached to
  /// the saved entries with `store.atomic(gen, (w) => w.link(ids), source: capture/<key>/1)`, so either message
  /// alone finds the entry after a restore or a re-scan. A key that already has a record is left alone.
  /// Returns how many keys were linked. Items touched in the last [days] days are checked.
  Future<int> linkLateKeys({required int generation, int days = 60, CapturePassGuard? canProcess}) async {
    final active = canProcess ?? store.runtime.capturePassGuard();
    if (!active()) return 0;
    var linked = 0;
    final since = _clock() - days * 24 * 60 * 60 * 1000;
    for (final item in await repository.savedWithExtraKeys(since)) {
      if (!active() || store.runtime.datasetGeneration.value != generation) break;
      final ids = await activeEntries(item);
      if (ids.isEmpty) {
        // Saved under another key first (the message order differs): use whichever key has entries.
        for (final k in item.keys) {
          final found = await _entriesFor(k);
          if (found.isNotEmpty) {
            ids.addAll(found);
            break;
          }
        }
      }
      if (ids.isEmpty) continue;
      for (final key in item.keys) {
        if (!active()) return linked;
        if (await store.sourceEntries(sourceKind, key) != null) continue;
        final r = await store.atomic(generation, (w) async {
          if (!active()) w.refuse(notTrusted);
          await w.link(ids);
          if (!active()) w.refuse(notTrusted);
        }, source: EntrySource(sourceKind, key, 1));
        if (r is Saved) linked++;
      }
    }
    return linked;
  }

  Future<List<String>> _entriesFor(String key) async {
    final linked = await store.sourceEntries(sourceKind, key);
    return [
      for (final (id, state) in linked?.$2 ?? const <(String, SourceEntryState)>[])
        if (state == SourceEntryState.active) id,
    ];
  }

  /// Entries saved for [item] that are still in the ledger (not in the bin), for Undo under "Saved automatically".
  Future<List<String>> activeEntries(CaptureItem item) => _entriesFor(item.paymentKey);

  Future<ApprovalRun> _run(
    List<CaptureItem> expected, {
    required int generation,
    required bool dryRun,
    CapturePassGuard? canAutoSave,
  }) async {
    final out = <ApprovalOutcome>[];
    for (final item in expected) {
      if (canAutoSave?.call() == false) break;
      if (store.runtime.datasetGeneration.value != generation) {
        out.add(NotApproved(item.id, replaced));
        continue;
      }
      final txId = _ids();
      Future<void> block(LedgerWriter w) => _block(w, item, txId, canAutoSave: canAutoSave);
      final source = sourceFor(item);
      final result = dryRun
          ? await store.check(generation, block, source: source)
          : await store.atomic(generation, block, source: source);
      out.add(switch (result) {
        Saved(:final ids) => Approved(item.id, dryRun ? const [] : ids),
        AlreadySaved() => ApprovedEarlier(item.id),
        Refused(:final message) => NotApproved(item.id, message),
        Failed(:final message) => NotApproved(item.id, message),
      });
      // Saved earlier (by another path, or before a restore): close the item in capture's own transaction.
      if (!dryRun && result is AlreadySaved) {
        try {
          await repository.markSaved(
            item.id,
            expectedRevision: item.revision,
            expectedGeneration: generation,
            canProcess: canAutoSave,
          );
        } on StateError catch (_) {
          // Changed meanwhile; the inbox refresh shows its current state.
        }
      }
    }
    return ApprovalRun(List.unmodifiable(out));
  }

  Future<void> _block(LedgerWriter w, CaptureItem expected, String txId, {CapturePassGuard? canAutoSave}) async {
    if (canAutoSave?.call() == false) w.refuse(notTrusted);
    final current = await repository.item(expected.id);
    if (current == null || current.state != ItemState.open || current.revision != expected.revision) {
      w.refuse(changed);
    }
    // Warnings re-checked against the ledger now, not as the inbox last saw it.
    final ledger = await OrbitDao(w.db).snapshot();
    final config = await repository.config();
    final open = await repository.openItems();
    final match = CaptureMatcher.assess(
      current,
      open,
      ledger.txs,
      AccountResolver(config, ledger.accounts),
      capturedTxIds: await repository.capturedTxIds(),
    );
    final rules = await _rules(OrbitDao(w.db));
    final proposal = CaptureProposer.propose(
      current.copyWith(match: match),
      rules: rules,
      targets: RulesModule.targets(ledger),
      purchase: ledger.txs.where((t) => t.id == match.refundOf).firstOrNull,
    );
    if (match.warnings.isNotEmpty || !proposal.complete || proposal.ruleIssues.isNotEmpty) w.refuse(needsReview);
    if (proposal.type == TxType.transfer) w.refuse(transfer);
    if (proposal.categoryId == null) w.refuse(needsReview);
    if (canAutoSave != null &&
        (!canAutoSave() ||
            !CaptureProposer.autoSaveEligible(
              current.copyWith(match: match),
              proposal,
              config,
              baseCurrency: _baseCurrency(ledger),
            ))) {
      w.refuse(notTrusted);
    }
    final now = _clock();
    if (canAutoSave != null) {
      final accounts = AccountResolver(config, ledger.accounts);
      final due = planDueRecurring(
        ledger,
        recurringCutoff(now, store.runtime.settings.value),
        now,
        idFactory: () => '',
      );
      if (CaptureMatcher.hasRecurringOccurrence(current.payment, ledger.txs.followedBy(due.transactions), accounts)) {
        w.refuse(needsReview);
      }
    }
    await w.save(
      SingleEntry(
        Tx(
          id: txId,
          type: proposal.type,
          date: current.payment.occurredAt,
          accountId: proposal.accountId!,
          amount: proposal.amount,
          categoryId: proposal.categoryId,
          note: proposal.note,
          tags: (proposal.tagIds.toList()..sort()).join(','),
          createdAt: now,
          updatedAt: now,
        ),
      ),
    );
    if (!await repository.markSavedInTransaction(current.id, auto: canAutoSave != null)) w.refuse(changed);
    if (canAutoSave?.call() == false) w.refuse(notTrusted);
  }
}

/// The main currency; the seed currency when the table is empty (only before first-run setup).
String _baseCurrency(OrbitData ledger) => ledger.currencies.where((c) => c.main).firstOrNull?.code ?? SeedCurrency.code;
