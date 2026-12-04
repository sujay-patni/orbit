import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/unaccounted.dart';
import 'package:orbit/features/investments/presentation/investment_prereqs.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// One Stocks or Mutual funds account's Unaccounted (investments rework, PLAN R.3 D–E, R.12): the amount,
/// the entries from the Transactions page behind it, what was moved into holdings, and the actions.
class UnaccountedScreen extends StatelessWidget {
  const UnaccountedScreen({super.key, required this.accountId});
  final String accountId;

  /// What [tx] does to [account]'s balance.
  static int effectOn(Tx tx, String account) => switch (tx.type) {
    TxType.transfer =>
      (tx.toAccountId == account ? (tx.toAmount ?? tx.amount) : 0) - (tx.accountId == account ? tx.amount : 0),
    TxType.income => tx.accountId == account ? tx.amount : 0,
    TxType.expense => tx.accountId == account ? -tx.amount : 0,
    _ => 0,
  };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final ledger = LedgerScope.of(context).state;
      final s = view.snapshot;
      final row = Unaccounted.of(s, todayBalances(ledger)).where((r) => r.accountId == accountId).firstOrNull;
      final name = ledger.accountById[accountId]?.name ?? 'Account';
      return PageFrame(
        route: 'investments/unaccounted',
        child: OrbitScaffold(
          title: name,
          leading: OrbitLeading.back,
          bottomBar: row == null
              ? null
              : Padding(
                  padding: const EdgeInsets.all(OrbitSpacing.gutter),
                  child: OverflowBar(
                    spacing: OrbitSpacing.s,
                    overflowSpacing: OrbitSpacing.s,
                    alignment: MainAxisAlignment.spaceBetween,
                    children: [
                      OrbitButton.secondary(
                        label: 'Record a sale',
                        wrapLabel: true,
                        onPressed: () => navigate(context, newTradeRoute(null, TradeSide.sell, null, accountId)),
                      ),
                      OrbitButton.primary(
                        label: 'Move to a holding',
                        wrapLabel: true,
                        onPressed: () => navigate(context, newTradeRoute(null, TradeSide.buy, null, accountId)),
                      ),
                    ],
                  ),
                ),
          body: !view.ready
              ? const LoadingState()
              : row == null
              ? const EmptyState(
                  title: 'Not a platform account',
                  message: 'Unaccounted is shown for a platform\'s Stocks and Mutual funds accounts.',
                )
              : _body(context, s, ledger, row),
        ),
      );
    },
  );

  Widget _body(BuildContext context, InvestmentSnapshot s, LedgerView ledger, TypeAccount row) {
    final owned = InvestmentLedger.ownedTxIds(s);
    final entries = ledger.txs.where((t) => !owned.contains(t.id) && effectOn(t, accountId) != 0).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final instruments = {for (final i in s.instruments) i.id: i};
    final moved =
        s.trades
            .where((t) => !t.trashed && t.origin == TradeOrigin.unaccounted && t.cashAccountId == accountId)
            .toList()
          ..sort((a, b) => b.at.compareTo(a.at));
    final unaccounted = row.unaccountedPaise;
    final categories = {for (final c in ledger.categories) c.id: c.name};
    String entryTitle(Tx t) {
      if (t.note.trim().isNotEmpty) return t.note.trim();
      if (t.type == TxType.transfer) {
        final other = t.accountId == accountId ? t.toAccountId : t.accountId;
        return '${t.accountId == accountId ? 'To' : 'From'} ${ledger.accountById[other]?.name ?? 'another account'}';
      }
      return categories[t.categoryId] ?? (t.type == TxType.income ? 'Income' : 'Expense');
    }

    return ListView(
      key: const PageStorageKey('unaccounted-list'),
      padding: const EdgeInsets.only(bottom: OrbitSpacing.l),
      children: [
        OrbitCard(
          key: const Key('unaccounted-summary'),
          margin: const EdgeInsets.fromLTRB(
            OrbitSpacing.gutter,
            OrbitSpacing.screenTop,
            OrbitSpacing.gutter,
            OrbitSpacing.s,
          ),
          padding: const EdgeInsets.all(OrbitSpacing.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Unaccounted', style: OrbitText.dim(context, OrbitText.label)),
              const SizedBox(height: OrbitSpacing.xs),
              if (unaccounted == null)
                Text('Needs attention', style: OrbitText.on(context, OrbitText.amount))
              else
                investmentMoney(
                  context,
                  unaccounted,
                  size: MoneyTextSize.display,
                  alignment: AlignmentDirectional.centerStart,
                ),
              const SizedBox(height: OrbitSpacing.s),
              Divider(height: 1, thickness: 1, color: Theme.of(context).colorScheme.outlineVariant),
              cardLine(
                context,
                'Balance',
                investmentMoney(context, row.balancePaise),
                key: const Key('unaccounted-balance'),
              ),
              cardLine(
                context,
                'Invested in holdings',
                investmentMoney(context, row.investedPaise),
                key: const Key('unaccounted-invested'),
              ),
              const SizedBox(height: OrbitSpacing.s),
              Text(
                unaccounted == null
                    ? 'A holding on this account needs attention, so Unaccounted is unknown.'
                    : unaccounted < 0
                    ? 'More left this account than its holdings explain. Record the sale to match.'
                    : 'Money on this account that no holding explains. Move it into a holding.',
                style: OrbitText.dim(context, OrbitText.caption),
              ),
            ],
          ),
        ),
        if (entries.isNotEmpty)
          OrbitSection(
            title: 'From transactions',
            children: [
              for (final t in entries)
                OrbitListRow(
                  key: ValueKey('unaccounted-entry-${t.id}'),
                  headline: entryTitle(t),
                  supporting: dayLabel(t.date),
                  trailing: investmentPnl(context, effectOn(t, accountId)),
                ),
            ],
          ),
        if (moved.isNotEmpty)
          OrbitSection(
            title: 'Moved to holdings',
            children: [
              for (final t in moved)
                OrbitListRow(
                  key: ValueKey('unaccounted-trade-${t.id}'),
                  headline: instruments[t.instrumentId]?.name ?? 'Holding',
                  supporting:
                      '${dayLabel(t.at)} · ${t.side == TradeSide.buy ? 'Bought from Unaccounted' : 'Sold into Unaccounted'}',
                  trailing: investmentMoney(context, t.grossPaise),
                  onTap: () => navigate(context, tradeRoute(t.id)),
                ),
            ],
          ),
      ],
    );
  }
}
