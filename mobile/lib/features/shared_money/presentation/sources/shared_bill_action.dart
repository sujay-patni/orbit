import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// "Split this expense…" on a saved expense (0.6 F4 D7; F5 action id kept): opens Record shared money as
/// "Split a bill, I paid" with this entry preselected. Saving adopts the entry as the transfer you paid, so the full
/// amount is never counted as spending; only your share is. Nothing is saved here. Shown on ordinary expenses (a
/// capture link cannot be checked synchronously); the flow refuses an entry that is already part of a shared bill
/// or changed meanwhile. F3 owns the entry form and the optional after-save offer that reuses this route.
EditorAction sharedBillAction() => EditorAction(
  id: 'shared-bill',
  label: 'Split this expense…',
  icon: Icons.call_split,
  // F3 D-F3-5: offered in the "Saved" snackbar after a new expense (never on Continue).
  offerAfterSave: true,
  appliesTo: (tx) => tx.type == TxType.expense && tx.amount > 0 && tx.splitId == null && tx.feeId == null,
  run: (context, tx) async {
    await OrbitShell.of(context).nav.push<void>(Uri(path: 'people/record', queryParameters: {'tx': tx.id}).toString());
  },
);
