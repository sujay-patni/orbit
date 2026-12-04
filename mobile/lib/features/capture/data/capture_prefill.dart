/// F1 editor prefill (saving contract "Editor extensions", F10 slice C): the editor opens a captured item with
/// `nav.newTx(preset: 'prefill:capture:<item id>')`. The first save runs `store.atomic(source: capture/<payment key>)`
/// (R1 ruling 34: the same identity as one-tap approve); [onSaved] marks the item saved in that same transaction, so the entry and the item change together or not at all.
library;

import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_proposer.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/rules/rules.dart' show RuleCategory, RuleTargets;
import 'package:orbit/shared/ledger/data/entry_extensions.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

class CapturePrefill extends EntryPrefillProvider {
  CapturePrefill(OrbitRuntime runtime)
    : this.withRepository(CaptureRepository(runtime.db, runtime.boundary, runtime.datasetGeneration));

  CapturePrefill.withRepository(this.repository);

  final CaptureRepository repository;

  static const sourceKind = 'capture';

  /// The editor route for [itemId].
  static String preset(String itemId) => 'prefill:$sourceKind:$itemId';

  @override
  String get kind => sourceKind;

  /// Read-only. Null when the item is gone or already handled (saved, dismissed, ignored).
  @override
  Future<EntryPrefill?> load(String id) async {
    final item = await repository.item(id);
    if (item == null || item.state != ItemState.open || item.match.duplicateOf != null) return null;
    // Category and tags are left to the editor's own rule pass, which receives the hints below.
    final purchase = item.match.refundOf == null ? null : await repository.tx(item.match.refundOf!);
    final categories = purchase?.categoryId == null
        ? const <Category>[]
        : await OrbitDao(repository.db).allCategories();
    final proposal = CaptureProposer.propose(
      item,
      rules: const [],
      targets: RuleTargets(
        accounts: const {},
        categories: {
          for (final category in categories)
            if (category.id == purchase?.categoryId)
              category.id: RuleCategory(category.type, available: !category.archived && !category.isSystem),
        },
        tags: const {},
      ),
      purchase: purchase,
    );
    // D6: a refund linked to its purchase opens in the purchase's category and tags.
    final refund = purchase != null && proposal.categoryId != null;
    final p = item.payment;
    return EntryPrefill(
      type: proposal.type,
      dateMs: p.occurredAt,
      accountId: proposal.accountId,
      toAccountId: proposal.toAccountId,
      amountMinor: proposal.amount,
      currency: p.currency == 'INR' ? null : p.currency,
      note: proposal.note.isEmpty ? null : proposal.note,
      categoryId: refund ? proposal.categoryId : null,
      tags: refund && proposal.tagIds.isNotEmpty ? (proposal.tagIds.toList()..sort()).join(',') : null,
      accountFixed: item.match.accountId != null && proposal.type != TxType.transfer,
      source: EntrySource(sourceKind, item.paymentKey, 1),
      merchant: p.counterparty,
      // The rule engine's source code (`capture:<provider>`), matched by rules whose source is `capture` or that provider.
      sourceLabel: CaptureProposer.ruleSource(p),
    );
  }

  @override
  Future<void> onSaved(LedgerWriter w, String id, List<String> savedIds) async {
    if (!await repository.markSavedInTransaction(id)) {
      w.refuse('This captured payment was already handled. Close this screen.');
    }
  }
}
