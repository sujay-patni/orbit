import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// F6 "Link to goal" on a saved expense or income entry (saving contract, editor extensions). It only opens
/// `goalLink?tx=<id>`; the link is written there through [GoalsRepository], never from the editor.
EditorAction linkToGoalAction() => EditorAction(
  id: 'goal-link',
  label: 'Link to goal',
  icon: Icons.flag_outlined,
  appliesTo: (tx) => tx.type == TxType.expense || tx.type == TxType.income,
  run: (context, tx) async {
    await OrbitShell.of(context).nav.push<void>(
      Uri(path: 'goalLink', queryParameters: {'tx': tx.id}).toString(),
    );
  },
);

/// PLAN rev 3 "Paid from a different bank": a link that used money reserved in another account than the one
/// that paid can offer "Record a transfer `from` → `to` for `amount`?". The offer only opens the normal editor
/// prefilled (R1 ruling 33); nothing is saved unless the owner saves it.
class GoalTransferOffer {
  const GoalTransferOffer(this.linkId, this.fromAccountId, this.toAccountId, this.amountMinor);
  final String linkId, fromAccountId, toAccountId;
  final int amountMinor;

  /// The editor launch (`edit/new?preset=…`). Link ids are UUIDs, so the first ':' after the kind splits them.
  String get preset => 'prefill:${GoalTransferPrefill.sourceKind}:$linkId:$fromAccountId';

  @override
  bool operator ==(Object other) =>
      other is GoalTransferOffer &&
      other.linkId == linkId &&
      other.fromAccountId == fromAccountId &&
      other.toAccountId == toAccountId &&
      other.amountMinor == amountMinor;
  @override
  int get hashCode => Object.hash(linkId, fromAccountId, toAccountId, amountMinor);
}

/// One offer per released reservation in another account than [tx]'s, with exactly the released amount
/// (no new arithmetic). Refunds and card holds release nothing elsewhere, so they never offer a transfer.
List<GoalTransferOffer> goalTransferOffers(String linkId, String role, Map<String, int> sources, Tx tx) {
  if (role == GoalLink.refund) return const [];
  final keys = sources.keys.toList()..sort();
  return [
    for (final k in keys)
      if (k != tx.accountId && sources[k]! > 0) GoalTransferOffer(linkId, k, tx.accountId, sources[k]!),
  ];
}

/// The typed prefill behind the offer (kind `goal-transfer`, id `<link id>:<from account>`). Read-only: it
/// re-reads the link, its entry and both accounts each time; a link that is gone or changed gives null.
/// No entry source and no on-saved step: F6 writes nothing when the transfer is saved.
class GoalTransferPrefill extends EntryPrefillProvider {
  GoalTransferPrefill(OrbitRuntime runtime) : _runtime = (() => runtime);

  /// For harnesses that create the runtime after the editor extensions.
  GoalTransferPrefill.lazy(OrbitRuntime Function() runtime) : _runtime = runtime;

  final OrbitRuntime Function() _runtime;

  static const sourceKind = 'goal-transfer';

  @override
  String get kind => sourceKind;

  @override
  Future<EntryPrefill?> load(String id) async {
    final i = id.indexOf(':');
    if (i <= 0 || i == id.length - 1) return null;
    final linkId = id.substring(0, i), from = id.substring(i + 1);
    final runtime = _runtime();
    final db = runtime.db;
    return runtime.boundary.read(() async {
      final row = await (db.select(db.goalLinks)..where((l) => l.id.equals(linkId))).getSingleOrNull();
      if (row == null) return null;
      final link = GoalsModule.linkFromRow(row);
      final txRow = await (db.select(db.txs)..where((t) => t.id.equals(link.txId))).getSingleOrNull();
      if (txRow == null) return null;
      final tx = OrbitDao.txFrom(txRow);
      final offer = goalTransferOffers(
        link.id,
        link.role,
        link.sources,
        tx,
      ).where((o) => o.fromAccountId == from).firstOrNull;
      if (offer == null) return null;
      final accounts = {
        for (final r in await (db.select(db.accounts)..where((a) => a.id.isIn([from, tx.accountId]))).get())
          r.id: OrbitDao.accountFrom(r),
      };
      if (!accounts.containsKey(from) || !accounts.containsKey(tx.accountId)) return null;
      final goal = await db
          .customSelect(
            'SELECT name FROM goals WHERE id = ?',
            variables: [Variable(link.goalId)],
            readsFrom: {db.goals},
          )
          .getSingleOrNull();
      final name = goal?.read<String>('name');
      return EntryPrefill(
        type: TxType.transfer,
        accountId: offer.fromAccountId,
        toAccountId: offer.toAccountId,
        amountMinor: offer.amountMinor,
        note: name == null || name.isEmpty ? null : 'Goal: $name',
      );
    });
  }
}
