import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart' show RefusedNotice;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/split_engine.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/shared_money_ui.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart' show AlreadySaved, Failed, Refused, Saved;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

String splitMethodLabel(SplitMethod m) => switch (m) {
  SplitMethod.equal => 'Equal',
  SplitMethod.exact => 'Exact amounts',
  SplitMethod.percent => 'Percent',
  SplitMethod.shares => 'Shares',
};

/// One shared bill, settlement or loan: what moved in your accounts, each person's share, and Edit / Delete for
/// records made in Orbit. Splitwise bills change only through Sync (their month can still be moved, D6 of 0.5).
class SharedBillView extends StatefulWidget {
  const SharedBillView({super.key, required this.ready, required this.bill});
  final SourcesUiReady ready;
  final SourceBill bill;

  @override
  State<SharedBillView> createState() => _SharedBillViewState();
}

class _SharedBillViewState extends State<SharedBillView> {
  bool _busy = false;
  String? _error;

  Future<void> _delete() async {
    final bill = widget.bill;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this record?'),
        content: const Text('Its entries move to the bin and the balances go back.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final store = LedgerScope.read(context);
    final result = await SharedMoneyActions.delete(store, widget.ready.generation, bill);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Saved() || AlreadySaved():
        OrbitShell.showMessage(context, 'Deleted ${bill.title}');
        await Navigator.of(context).maybePop();
      case Refused(:final message) || Failed(:final message):
        setState(() => _error = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.ready, bill = widget.bill, s = ready.snapshot;
    final split = s.splitOf(bill.id);
    final party = s.counterparty(bill.counterpartyId ?? '');
    String nameOf(String? id) => id == null ? 'You' : (s.counterparty(id)?.name ?? 'Someone');
    final editable = bill.source.manual && !bill.deleted && (split != null || bill.kind == BillKind.money);
    final c = bill.currency;
    final rows = <Widget>[
      OrbitListRow(headline: 'Date', trailing: Text('${LocalDate.ofEpochDay(bill.date)}')),
      OrbitListRow(headline: 'Shared account', trailing: Text(sharedName(ready, bill.source))),
      if (party != null) OrbitListRow(headline: party.group ? 'Group' : 'With', trailing: Text(party.name)),
      if (bill.kind == BillKind.bill) OrbitListRow(headline: 'Total', trailing: sharedMoney(context, bill.total, c)),
      if (bill.paid > 0)
        OrbitListRow(
          headline: bill.kind == BillKind.bill ? 'You paid' : 'You gave',
          supporting: accountName(ready.ledger, bill.bankAccountId),
          trailing: sharedMoney(context, bill.paid, c),
        ),
      if (bill.owed > 0)
        OrbitListRow(
          headline: bill.kind == BillKind.bill ? 'Your share' : 'You got',
          supporting: bill.kind == BillKind.bill
              ? 'Counted as your spending'
              : accountName(ready.ledger, bill.bankAccountId),
          trailing: sharedMoney(context, bill.owed, c),
        ),
      if (bill.deleted) const OrbitListRow(headline: 'Deleted', supporting: 'Its entries are in the bin.'),
    ];
    return sharedPage(
      route: 'people',
      title: bill.title.isEmpty ? 'Shared record' : bill.title,
      actions: [
        if (editable && split != null)
          OrbitHeaderAction(
            icon: Icons.edit_outlined,
            label: 'Edit',
            onPressed: _busy
                ? null
                : () => peopleOpen(context, 'people/record?bill=${Uri.encodeQueryComponent(bill.id)}'),
          ),
        if (editable) OrbitHeaderAction(icon: Icons.delete_outline, label: 'Delete', onPressed: _busy ? null : _delete),
      ],
      body: ListView(
        children: [
          OrbitSection(children: rows),
          if (split != null)
            OrbitSection(
              title: 'Split · ${splitMethodLabel(split.method)}',
              children: [
                if (split.groupId != null)
                  const OrbitListRow(
                    headline: 'Between you and the group',
                    supporting: 'Shares are shown only; they do not change anyone\'s own balance',
                  ),
                OrbitListRow(headline: 'Paid by', trailing: Text(nameOf(split.payer))),
                for (final p in split.participants)
                  OrbitListRow(headline: nameOf(p.who), trailing: sharedMoney(context, p.share, c)),
              ],
            ),
          if (bill.source == SourceKind.splitwise && bill.kind == BillKind.bill && bill.owed > 0 && !bill.deleted)
            Padding(
              padding: const EdgeInsets.all(OrbitSpacing.gutter),
              child: PrivateMonthPicker(ready: ready, bill: bill),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(OrbitSpacing.gutter),
              child: RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
            ),
        ],
      ),
    );
  }
}

/// Whether [bill] involves [counterpartyId], and how much it moved that person's balance (positive: they owe
/// you more). Used for the person screen's list.
int? billEffectOn(SourcesSnapshot s, SourceBill bill, String counterpartyId) {
  if (bill.deleted) return null;
  final split = s.splitOf(bill.id);
  if (split != null) {
    final effects = split.balanceEffects();
    final involved = split.payer == counterpartyId || split.participants.any((p) => p.who == counterpartyId);
    return involved ? (effects[counterpartyId] ?? 0) : null;
  }
  return bill.counterpartyId == counterpartyId ? bill.net : null;
}

/// Bills a person or group appears in, newest first.
List<SourceBill> billsOf(SourcesSnapshot s, Counterparty c) => [
  for (final b in s.bills)
    if (c.group ? (b.counterpartyId == c.id || s.splitOf(b.id)?.groupId == c.id) : billEffectOn(s, b, c.id) != null) b,
]..sort((a, b) => a.date != b.date ? b.date.compareTo(a.date) : b.id.compareTo(a.id));

/// Used by [SourcesEngine] callers that need the plain entry wording on review.
String entryWording(ProposedEntry e, String Function(String) account) => switch (e.role) {
  EntryRole.paidTransfer ||
  EntryRole.moneyOut ||
  EntryRole.moneyIn => 'Transfer ${account(e.accountId)} → ${account(e.toAccountId!)}',
  EntryRole.ownShare => 'Your share, expense from ${account(e.accountId)}',
};
