import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_flows.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

class IpoScreen extends StatefulWidget {
  const IpoScreen({super.key, required this.id});
  final String id;
  @override
  State<IpoScreen> createState() => _IpoScreenState();
}

class _IpoScreenState extends State<IpoScreen> {
  String? message;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final s = view.snapshot, repo = investments(context), ledger = LedgerScope.of(context).state;
      final a = s.ipos.where((a) => a.id == widget.id).firstOrNull;
      final name = s.instruments.where((i) => i.id == a?.instrumentId).firstOrNull?.name ?? 'IPO';
      final st = a == null ? null : InvestmentFlows.ipoState(s, a);
      return InvestmentPage(
        route: ipoRoute(widget.id),
        title: name,
        child: a == null
            ? const EmptyNote('This IPO no longer exists.')
            : SingleChildScrollView(
                key: const PageStorageKey('investment-ipo'),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Text(
                      a.closed ? 'Closed' : 'Awaiting allotment or refund',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    for (final (label, value) in <(String, int?)>[
                      ('Blocked', st?.blockedPaise),
                      ('Allotted', st?.allottedPaise),
                      ('Refunded', st?.refundedPaise),
                      if (st != null && st.adjustedPaise != 0) ('Adjusted', st.adjustedPaise),
                      ('Still outstanding', st?.outstandingPaise),
                    ])
                      Row(
                        children: [
                          Expanded(child: Text(label)),
                          Text(shown(context, value ?? 0)),
                        ],
                      ),
                    if (st != null && st.allottedQuantity.signum > 0)
                      Text(
                        'Shares allotted: ${st.allottedQuantity.toPlainString()}',
                      ),
                    if (st != null && st.heldQuantity.signum > 0)
                      Text(
                        'Kept in the IPO account: ${st.heldQuantity.toPlainString()} shares',
                      ),
                    const Divider(height: 1),
                    for (final e in a.events)
                      Builder(
                        builder: (context) {
                          final pnl = ledger.txs.where((t) => t.id == e.pnlTxId).firstOrNull;
                          final label = switch (e.kind) {
                            IpoEventKind.allot =>
                              e.tradeId == null
                                  ? 'Allotted ${e.quantity ?? ''} (kept in the IPO account)'
                                  : 'Allotment',
                            IpoEventKind.sell =>
                              'Sold ${e.quantity ?? ''} from the IPO account${pnl == null ? '' : ' · ${pnl.type == TxType.expense ? 'loss' : 'profit'} ${shown(context, pnl.amount)}'}',
                            IpoEventKind.adjust => 'Adjustment',
                            IpoEventKind.apply => 'Apply',
                            IpoEventKind.refund => 'Refund',
                          };
                          return InkWell(
                            onTap: e.tradeId == null ? null : () => navigate(context, tradeRoute(e.tradeId!)),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text('${dayLabel(e.at)} · $label'),
                                  ),
                                  Text(shown(context, e.amountPaise)),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    if (message != null)
                      Text(
                        message!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    if (!a.closed)
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton(
                            onPressed: (st?.outstandingPaise ?? 0) <= 0
                                ? null
                                : () => showDialog<void>(
                                    context: context,
                                    builder: (_) => IpoEventDialog(
                                      repository: repo,
                                      ipoId: a.id,
                                      allot: true,
                                    ),
                                  ),
                            child: const Text('Allotment'),
                          ),
                          OutlinedButton(
                            onPressed: (st?.outstandingPaise ?? 0) <= 0
                                ? null
                                : () => showDialog<void>(
                                    context: context,
                                    builder: (_) => IpoEventDialog(
                                      repository: repo,
                                      ipoId: a.id,
                                      allot: false,
                                    ),
                                  ),
                            child: const Text('Refund'),
                          ),
                          OutlinedButton(
                            onPressed: () async {
                              final r = await repo.ipoClose(a.id);
                              if (mounted && r is InvestmentFailed) {
                                setState(() => message = r.reason);
                              }
                            },
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
      );
    },
  );
}

class IpoEventDialog extends StatefulWidget {
  const IpoEventDialog({
    super.key,
    required this.repository,
    required this.ipoId,
    required this.allot,
  });
  final InvestmentRepository repository;
  final String ipoId;
  final bool allot;
  @override
  State<IpoEventDialog> createState() => _IpoEventDialogState();
}

class _IpoEventDialogState extends State<IpoEventDialog> {
  LocalDate day = LocalDate.today();
  final qty = TextEditingController(), price = TextEditingController(), amount = TextEditingController();
  String? error;
  @override
  void dispose() {
    qty.dispose();
    price.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AmountEditorReveal(
    child: AlertDialog(
      title: Text(widget.allot ? 'Record allotment' : 'Record refund'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: () async {
                final d = await showOrbitDatePicker(context, day);
                if (mounted && d != null) setState(() => day = d);
              },
              child: Text('Date: ${dayLabel(day.startOfDayEpochMs)}'),
            ),
            if (widget.allot) ...[
              TextField(
                controller: qty,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Shares allotted',
                ),
                maxLines: 1,
                keyboardType: TextInputType.number,
              ),
              TextField(
                controller: price,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Issue price (₹)',
                ),
                maxLines: 1,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
            ] else
              TextField(
                controller: amount,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Amount refunded (₹)',
                ),
                maxLines: 1,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
            if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () async {
            final at = day.startOfDayEpochMs;
            InvestmentResult r;
            if (widget.allot) {
              final q = InvestmentDecimal.parseQuantity(
                    qty.text,
                    wholeOnly: true,
                  ),
                  p = InvestmentDecimal.parsePrice(price.text);
              if (q is! ParsedOk || p is! ParsedOk) {
                setState(() => error = 'Enter whole shares and the price');
                return;
              }
              r = await widget.repository.ipoAllot(
                widget.ipoId,
                at,
                q.value,
                p.value,
              );
            } else {
              final paise = rupeesToPaise(amount.text);
              if (paise == null || paise <= 0) {
                setState(() => error = 'Enter the refund');
                return;
              }
              r = await widget.repository.ipoRefund(widget.ipoId, at, paise);
            }
            if (!context.mounted) return;
            if (r is InvestmentFailed) {
              final reason = r.reason;
              setState(() => error = reason);
            } else {
              Navigator.pop(context);
            }
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}
