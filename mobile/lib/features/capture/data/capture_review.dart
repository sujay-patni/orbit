part of 'capture_approvals.dart';

class CaptureReview {
  const CaptureReview({
    required this.item,
    this.other,
    this.proposal,
    this.fee,
    this.existing,
    this.canLinkExisting = false,
    this.problem,
  });

  final CaptureItem item;
  final CaptureItem? other;
  final CaptureProposal? proposal;
  final int? fee;
  final Tx? existing;
  final bool canLinkExisting;
  final String? problem;

  bool get canSave => proposal != null && problem == null;

  Object get _signature {
    final proposed = proposal!;
    return (
      item.id,
      item.revision,
      other?.id,
      other?.revision,
      proposed.type,
      proposed.accountId,
      proposed.toAccountId,
      proposed.amount,
      proposed.categoryId,
      proposed.note,
      (proposed.tagIds.toList()..sort()).join(','),
      fee,
    );
  }
}

extension CaptureReviewActions on CaptureApprovals {
  /// Which open rows can show a reciprocal transfer, or an already-recorded other side.
  Future<Set<String>> transferReviewIds(List<CaptureItem> open) => store.runtime.boundary.read(() async {
    if (open.isEmpty) return <String>{};
    final ledger = await store.dao.snapshot();
    final resolver = AccountResolver(await repository.config(), ledger.accounts);
    final dates = open.map((item) => item.occurredAt).toList()..sort();
    final saved = await repository.savedNear(dates.first, last: dates.last);
    return {
      for (final item in open)
        if (_reciprocalPair(item, open, resolver) != null ||
            saved.any((other) => _savedSideFits(item, other, resolver)))
          item.id,
    };
  });

  Future<CaptureReview> prepareReview(CaptureItem item, {bool pair = false}) =>
      store.runtime.boundary.read(() => _review(item, pair: pair));

  Future<AtomicResult> saveReview(CaptureReview expected, {required int generation, String? note}) async {
    if (!expected.canSave) return const Refused(CaptureApprovals.needsReview);
    final other = expected.other;
    final primary = other != null && expected.item.payment.direction == PaymentDirection.credit ? other : expected.item;
    final source = CaptureApprovals.sourceFor(primary);
    return store.atomic(generation, (writer) async {
      final current = await _review(expected.item, pair: other != null);
      if (!current.canSave || current._signature != expected._signature) writer.refuse(CaptureApprovals.changed);
      final proposal = current.proposal!;
      final now = _clock();
      final tx = Tx(
        id: _ids(),
        type: proposal.type,
        date: primary.payment.occurredAt,
        accountId: proposal.accountId!,
        toAccountId: proposal.toAccountId,
        amount: proposal.amount,
        categoryId: proposal.categoryId,
        note: other == null ? proposal.note : note ?? proposal.note,
        tags: (proposal.tagIds.toList()..sort()).join(','),
        createdAt: now,
        updatedAt: now,
      );
      final ids = await writer.save(
        proposal.type == TxType.transfer ? TransferEntry(tx, current.fee) : SingleEntry(tx),
      );
      final pair = current.other;
      if (pair != null) {
        final aliases = {...current.item.keys, ...pair.keys}..remove(source.externalId);
        for (final key in aliases) {
          await writer.linkNewSource(EntrySource(CaptureApprovals.sourceKind, key, 1), ids);
        }
        if (!await repository.markSavedInTransaction(pair.id)) writer.refuse(CaptureApprovals.changed);
      }
      if (!await repository.markSavedInTransaction(current.item.id)) writer.refuse(CaptureApprovals.changed);
    }, source: source);
  }

  Future<CaptureReview> _review(CaptureItem expected, {required bool pair}) async {
    final item = await repository.item(expected.id);
    if (item == null ||
        item.revision != expected.revision ||
        item.state != ItemState.open ||
        item.match.duplicateOf != null) {
      return CaptureReview(item: expected, problem: CaptureApprovals.changed);
    }
    final ledger = await store.dao.snapshot();
    final resolver = AccountResolver(await repository.config(), ledger.accounts);
    final open = await repository.openItems();
    final byId = {for (final entry in ledger.txs) entry.id: entry};
    // Include entries previously linked by Capture here. They must still prevent a duplicate save.
    MatchInfo match(CaptureItem candidate) => CaptureMatcher.assess(candidate, open, ledger.txs, resolver);
    final currentMatch = match(item);
    final existing = currentMatch.typedCandidates.where((id) => (currentMatch.typedDeltas[id] ?? 0) == 0).singleOrNull;
    if (existing != null) {
      final entry = byId[existing]!;
      final claimed = await repository.capturedTxIds();
      final linkable =
          !claimed.contains(existing) ||
          entry.type == TxType.transfer && await repository.hasOppositeTransferLink(entry, item);
      return CaptureReview(
        item: item,
        existing: entry,
        canLinkExisting: linkable,
        problem: 'This payment already has a matching entry.',
      );
    }
    if (pair) {
      final other = _reciprocalPair(item, open, resolver);
      if (other == null) {
        final saved = (await repository.savedNear(item.occurredAt))
            .where((candidate) => _savedSideFits(item, candidate, resolver))
            .singleOrNull;
        if (saved != null) {
          final entries = await repository.entriesLinkedTo(saved);
          return CaptureReview(
            item: item,
            other: saved,
            existing: entries.map((id) => byId[id]).whereType<Tx>().firstOrNull,
            problem: 'The other payment was already recorded. Review the existing entry.',
          );
        }
        return CaptureReview(
          item: item,
          problem: 'There is no unique matching transfer. Review the entries separately.',
        );
      }
      final otherMatch = match(other);
      if (otherMatch.typedCandidates.isNotEmpty || currentMatch.typedCandidates.isNotEmpty) {
        return CaptureReview(
          item: item,
          other: other,
          existing: byId[otherMatch.typedCandidates.firstOrNull ?? currentMatch.typedCandidates.firstOrNull],
          problem: 'One side matches an existing entry. Review it before recording a transfer.',
        );
      }
      final debit = item.payment.direction == PaymentDirection.debit ? item : other;
      final credit = debit.id == item.id ? other : item;
      return CaptureReview(
        item: item,
        other: other,
        fee: explicitTransferFee(debit.payment, credit.payment),
        proposal: CaptureProposal(
          type: TxType.transfer,
          accountId: resolver.resolve(debit.payment.account).$1,
          toAccountId: resolver.resolve(credit.payment.account).$1,
          amount: credit.payment.amount,
          note: debit.payment.counterparty ?? credit.payment.counterparty ?? '',
        ),
      );
    }

    final proposed = CaptureProposer.propose(
      item.copyWith(match: currentMatch),
      rules: await _rules(store.dao),
      targets: RulesModule.targets(ledger),
      purchase: byId[currentMatch.refundOf],
    );
    final problem = currentMatch.typedCandidates.isNotEmpty
        ? 'Check the possible existing entry before adding another.'
        : currentMatch.warnings.contains(MatchWarning.foreignCurrency)
        ? 'Choose an account in the payment currency.'
        : (proposed.problems.firstOrNull ??
              proposed.ruleIssues.firstOrNull ??
              (proposed.categoryId == null && proposed.type != TxType.transfer
                  ? 'Choose a category in the editor.'
                  : null));
    return CaptureReview(item: item, proposal: proposed, problem: problem);
  }
}

CaptureItem? _reciprocalPair(CaptureItem item, List<CaptureItem> open, AccountResolver resolver) {
  Iterable<CaptureItem> candidates(CaptureItem from) => open.where((to) => _pairFits(from, to, resolver));
  final other = candidates(item).singleOrNull;
  return other != null && candidates(other).singleOrNull?.id == item.id ? other : null;
}

bool _savedSideFits(CaptureItem item, CaptureItem saved, AccountResolver resolver) =>
    (item.occurredAt - saved.occurredAt).abs() <= mergeWindowMs && _pairFits(item, saved, resolver);

bool _pairFits(CaptureItem a, CaptureItem b, AccountResolver resolver) {
  if (a.id == b.id || a.match.duplicateOf != null || b.match.duplicateOf != null) return false;
  final p = a.payment, q = b.payment;
  bool refund(ParsedPayment payment) => payment.kind == PaymentKind.refund || payment.kind == PaymentKind.reversal;
  if (p.direction == q.direction ||
      refund(p) ||
      refund(q) ||
      p.currency != q.currency ||
      (p.amount != q.amount && explicitTransferFee(p, q) == null)) {
    return false;
  }
  final from = resolver.resolve(p.account).$1, to = resolver.resolve(q.account).$1;
  if (from == null ||
      to == null ||
      from == to ||
      resolver.account(from)?.currency != p.currency ||
      resolver.account(to)?.currency != p.currency) {
    return false;
  }
  final left = p.reference?.toUpperCase(), right = q.reference?.toUpperCase();
  if (left != null && right != null) return left == right;
  return (p.occurredAt - q.occurredAt).abs() <= mergeWindowMs;
}
