import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/design_system.dart' show OrbitButton, SelectorField;
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/presentation/investment_prereqs.dart' show pickInrAccount;
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

class InstrumentScreen extends StatelessWidget {
  const InstrumentScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final h = Holdings.of(
        view.snapshot,
        accountBalances: todayBalances(LedgerScope.of(context).state),
      ).where((h) => h.instrument.id == id).firstOrNull;
      final trades = h?.trades.toList() ?? <Trade>[];
      trades.sort(
        (a, b) => a.at != b.at ? b.at.compareTo(a.at) : b.seq.compareTo(a.seq),
      );
      return InvestmentPage(
        route: instrumentRoute(id),
        title: h?.instrument.name ?? 'Investment',
        child: InvestmentLoading(
          view: view,
          child: h == null
              ? const EmptyNote('This investment no longer exists.')
              : ListView(
                  key: const PageStorageKey('investment-instrument'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        spacing: 16,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: InvestmentLabelValue(
                              'Holding',
                              h.quantity?.toPlainString() ?? 'Units unknown',
                            ),
                          ),
                          Expanded(
                            child: InvestmentLabelValue(
                              'Recorded cost',
                              shown(context, h.costPaise),
                            ),
                          ),
                          Expanded(
                            child: InvestmentLabelValue(
                              'Realised P/L',
                              shown(context, h.realisedPaise),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (h.quantity != null && h.open)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Average cost ${priceShown(context, h.average())}',
                            ),
                            Text(
                              'Broker-style average incl. buy charges ${priceShown(context, h.average(includeCharges: true))}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              'Sales use the oldest purchases first (FIFO), not this average.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        spacing: 12,
                        children: [
                          OrbitButton.primary(
                            label: 'Buy more',
                            onPressed: () => navigate(context, newTradeRoute(id, TradeSide.buy)),
                          ),
                          OrbitButton.secondary(
                            label: 'Sell',
                            onPressed: h.open ? () => navigate(context, newTradeRoute(id, TradeSide.sell)) : null,
                          ),
                        ],
                      ),
                    ),
                    if (h.lots.isNotEmpty) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Text(
                          'Remaining purchases (oldest first)',
                          style: TextStyle(fontSize: 14),
                        ),
                      ),
                      for (final lot in h.lots)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Expanded(child: Text(dayLabel(lot.at))),
                              Expanded(
                                child: Text(lot.quantity.toPlainString()),
                              ),
                              Text(shown(context, lot.costPaise)),
                            ],
                          ),
                        ),
                      const Divider(height: 1),
                    ],
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Text('Trades', style: TextStyle(fontSize: 14)),
                    ),
                    for (final t in trades) InvestmentTradeRow(trade: t, name: h.instrument.name),
                    if (h.instrument.mode == HoldingMode.amount)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          h.followsAccount
                              ? "Shown at its account's balance, so contributions recorded there count automatically."
                              : h.instrument.kind == AssetKind.other
                              ? 'Orbit tracks the amount contributed.'
                              : 'Units and NAV are unknown for this fund; Orbit tracks the amount invested.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      );
    },
  );
}

class TradeScreen extends StatefulWidget {
  const TradeScreen({super.key, required this.id});
  final String id;
  @override
  State<TradeScreen> createState() => _TradeScreenState();
}

class _TradeScreenState extends State<TradeScreen> {
  String? message;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final repo = investments(context), s = LedgerScope.of(context).state;
      final t = view.snapshot.trades.where((t) => t.id == widget.id).firstOrNull;
      final name = view.snapshot.instruments.where((i) => i.id == t?.instrumentId).firstOrNull?.name ?? '';
      final sharing = t == null
          ? 0
          : InvestmentLedger.sharingGroup(
                  view.snapshot,
                  t.id,
                  trashed: t.trashed,
                ).length -
                1;
      final movable =
          t != null &&
          !t.trashed &&
          t.origin != TradeOrigin.ipo &&
          sharing == 0 &&
          !t.legs.any(
            (l) => l.allocatedPaise != null || l.role == PostingRole.contribution,
          );
      return InvestmentPage(
        route: tradeRoute(widget.id),
        title: t?.side == TradeSide.sell ? 'Sale' : 'Purchase',
        child: InvestmentLoading(
          view: view,
          child: t == null
              ? const EmptyNote('This trade no longer exists.')
              : ListView(
                  key: const PageStorageKey('investment-trade'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            '${dayLabel(t.at)} · ${tradeSummary(context, t)}',
                          ),
                          Row(
                            spacing: 16,
                            children: [
                              Expanded(
                                child: InvestmentLabelValue(
                                  'Trade value',
                                  shown(context, t.grossPaise),
                                ),
                              ),
                              Expanded(
                                child: InvestmentLabelValue(
                                  'Charges',
                                  shown(context, t.chargesPaise),
                                ),
                              ),
                            ],
                          ),
                          if (t.origin == TradeOrigin.sip)
                            Text(
                              'Recorded from a SIP schedule; not yet checked against the broker.',
                              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          if (t.brokerGrossPaise != null || t.brokerChargesPaise != null || t.brokerNetPnlPaise != null)
                            Text(
                              'Broker: ${[if (t.brokerGrossPaise != null) 'value ${shown(context, t.brokerGrossPaise!)}', if (t.brokerChargesPaise != null) 'charges ${shown(context, t.brokerChargesPaise!)}', if (t.brokerNetPnlPaise != null) 'net P/L ${shown(context, t.brokerNetPnlPaise!)}'].join(' · ')}',
                              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          if (sharing > 0)
                            Text(
                              'Shares an entry with $sharing other ${sharing == 1 ? 'trade' : 'trades'}; they are deleted and restored together.',
                              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          if (t.trashed)
                            Text(
                              'Deleted. Its entries are in the recycle bin.',
                              style: TextStyle(color: Theme.of(context).colorScheme.error),
                            ),
                          if (movable)
                            Builder(
                              builder: (context) {
                                final label = t.side == TradeSide.buy ? 'Paid from' : 'Received in';
                                return SelectorField<String>(
                                  label: label,
                                  value: t.cashAccountId,
                                  display: (id) => s.accountById[id]?.name ?? 'Choose',
                                  pick: (context) => pickInrAccount(context, title: label, selectedId: t.cashAccountId),
                                  onChanged: (target) async {
                                    if (target == t.cashAccountId) return;
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (dialog) => AlertDialog(
                                        title: const Text('Change account?'),
                                        content: Text(
                                          "This trade's money entries move from ${s.accountById[t.cashAccountId]?.name ?? ''} to ${s.accountById[target]?.name ?? ''}. Both balances update; notes and tags stay.",
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(dialog, false),
                                            child: const Text('Cancel'),
                                          ),
                                          TextButton(
                                            onPressed: () => Navigator.pop(dialog, true),
                                            child: const Text('Change'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirmed != true) return;
                                    final r = await repo.changeCashAccount(
                                      t.id,
                                      target,
                                    );
                                    if (mounted && r is InvestmentFailed) {
                                      setState(() => message = r.reason);
                                    }
                                  },
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Text(
                        'Money entries',
                        style: TextStyle(fontSize: 14),
                      ),
                    ),
                    if (t.trashed)
                      const EmptyNote('Restore the trade to see its entries.')
                    else
                      for (final leg in t.legs)
                        if (s.txs.any((tx) => tx.id == leg.txId)) ...[
                          Padding(
                            padding: const EdgeInsets.only(left: 16, top: 4),
                            child: Text(
                              '${roleLabel(leg.role)}${leg.allocatedPaise == null ? '' : " · this trade's part ${shown(context, leg.allocatedPaise!)}"}',
                              style: TextStyle(
                                fontSize: 11,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          TxRow(
                            t: s.txs.firstWhere((tx) => tx.id == leg.txId),
                            s: s,
                            onClick: () => navigate(
                              context,
                              'edit/${Uri.encodeComponent(leg.txId)}',
                            ),
                          ),
                        ],
                    if (message != null)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          message!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                    if (!t.trashed)
                      if (InvestmentLedger.editIssue(view.snapshot, t) case final reason?)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: Text(
                            "Can't edit: $reason",
                            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: OrbitButton.primary(
                            label: 'Edit trade',
                            onPressed: () => navigate(context, editTradeRoute(t.id)),
                          ),
                        ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: t.trashed
                            ? FilledButton(
                                onPressed: () async {
                                  final r = await repo.restoreTrade(t.id);
                                  if (mounted && r is InvestmentFailed) {
                                    setState(() => message = r.reason);
                                  }
                                },
                                child: const Text('Restore trade'),
                              )
                            : OutlinedButton(
                                onPressed: () async {
                                  final confirmed = await showDialog<bool>(
                                    context: context,
                                    builder: (dialog) => AlertDialog(
                                      title: const Text('Delete this trade?'),
                                      content: const Text(
                                        'All its money entries move to the recycle bin together. You can restore the whole trade later.',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(dialog, false),
                                          child: const Text('Cancel'),
                                        ),
                                        TextButton(
                                          onPressed: () => Navigator.pop(dialog, true),
                                          child: Text(
                                            'Delete',
                                            style: TextStyle(
                                              color: Theme.of(context).colorScheme.error,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirmed != true) return;
                                  final r = await repo.deleteTrade(t.id);
                                  if (!context.mounted) return;
                                  if (r is InvestmentFailed) {
                                    setState(() => message = r.reason);
                                  } else {
                                    Navigator.maybePop(context);
                                  }
                                },
                                child: const Text('Delete whole trade'),
                              ),
                      ),
                    ),
                  ],
                ),
        ),
      );
    },
  );
}
