import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/blocks.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/india_market.dart';
import 'package:orbit/features/trading/data/trading_repository.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/features/trading/presentation/trading_widgets.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

class TradingHome extends StatefulWidget {
  const TradingHome({super.key});
  @override
  State<TradingHome> createState() => _TradingHomeState();
}

class _TradingHomeState extends State<TradingHome> {
  int tab = 0;
  String? setup;
  OrbitRouteUiState? ui;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ui != null) return;
    ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    tab = ui!.read<int>('trading.tab') ?? 0;
    setup = ui!.read<String>('trading.setup');
  }

  @override
  Widget build(BuildContext context) => TradingPage(
    route: 'trading',
    title: 'Trading',
    actions: [
      IconButton(
        tooltip: 'Trading setup',
        onPressed: () => tradingNavigate(context, 'trading/setup'),
        icon: const Icon(Icons.settings_outlined),
      ),
      IconButton(
        tooltip: 'Deleted fills',
        onPressed: () => tradingNavigate(context, 'trading/deleted'),
        icon: const Icon(Icons.delete_outline),
      ),
    ],
    child: TradingData(
      builder: (context, data) {
        final s = data.snapshot;
        if (s.setups.isEmpty) {
          return EmptyState(
            title: 'Set up trading',
            message: 'Choose an INR broker wallet and categories for actual trading results.',
            actionLabel: 'Trading setup',
            onAction: () => tradingNavigate(context, 'trading/setup'),
          );
        }
        final selected = s.setups.containsKey(setup) ? setup : null;
        final positions = [
          for (final item in s.setups.values)
            if (selected == null || item.id == selected) ...s.matched(item.id).positions,
        ];
        final shown = positions.where((p) => tab == 0 ? p.isOpen : !p.isOpen).toList();
        final fills = s.activeFills.where((f) => selected == null || f.setupId == selected).toList()
          ..sort((a, b) => PositionMatcher.order(b.fill, a.fill));
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(OrbitSpacing.m),
              child: Picker<String?>(
                label: 'Trading wallet',
                shown: selected == null ? 'All wallets' : setupLabel(data, s.setups[selected]!),
                options: [(null, 'All wallets'), for (final item in s.setups.values) (item.id, setupLabel(data, item))],
                onPick: (v) => setState(() {
                  setup = v;
                  ui!.write('trading.setup', v);
                }),
              ),
            ),
            OrbitTabStrip(
              labels: const ['Open', 'Closed', 'Fills'],
              selected: tab,
              onSelect: (v) => setState(() {
                tab = v;
                ui!.write('trading.tab', v);
              }),
            ),
            Expanded(
              child: tab == 2
                  ? fills.isEmpty
                        ? const EmptyState(title: 'No recorded fills')
                        : ListView(
                            key: const PageStorageKey('trading.fills'),
                            children: [
                              for (final f in fills)
                                ListTile(
                                  title: Text(
                                    '${f.fill.contract.label} · ${f.fill.side.name}',
                                    style: OrbitText.on(context, OrbitText.row),
                                  ),
                                  subtitle: Text(
                                    '${f.fill.quantity} units · ${LocalDate.fromEpochMs(f.fill.at)}',
                                    style: OrbitText.dim(context, OrbitText.rowSecondary),
                                  ),
                                  trailing: const Icon(Icons.edit_outlined),
                                  onTap: () => tradingNavigate(context, 'trading/fill/${Uri.encodeComponent(f.id)}'),
                                ),
                            ],
                          )
                  : shown.isEmpty
                  ? EmptyState(title: tab == 0 ? 'No open positions' : 'No closed positions')
                  : ListView(
                      key: PageStorageKey('trading.positions.$tab'),
                      children: [
                        for (final p in shown)
                          ListTile(
                            title: Text(p.contract.label, style: OrbitText.on(context, OrbitText.row)),
                            subtitle: Text(
                              '${p.direction.name} · ${p.isOpen ? p.openQuantity : p.closedQuantity} units${p.needsReview(LocalDate.today()) ? ' · Needs review' : ''}',
                              style: OrbitText.dim(context, OrbitText.rowSecondary),
                            ),
                            trailing: AmountText.money(
                              p.realisedNetPaise,
                              IndiaMarket.currency,
                              tone: OrbitTone.bySign(p.realisedNetPaise),
                            ),
                            onTap: () => tradingNavigate(context, 'trading/position/${Uri.encodeComponent(p.id)}'),
                          ),
                      ],
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(OrbitSpacing.m),
                child: FilledButton(
                  onPressed: () => tradingNavigate(context, 'trading/new'),
                  child: const Text('Record a trading fill'),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class TradingPositionScreen extends StatefulWidget {
  const TradingPositionScreen({super.key, required this.id});
  final String id;
  @override
  State<TradingPositionScreen> createState() => _TradingPositionScreenState();
}

class _TradingPositionScreenState extends State<TradingPositionScreen> {
  bool busy = false;
  String? error;
  Future<void> trash(TradingFillRecord original, int generation) async {
    if (busy) return;
    setState(() => busy = true);
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Move whole fill to Deleted?'),
        content: const Text('All of this fill’s entries move together. Later trading results may be recalculated.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Move to Deleted')),
        ],
      ),
    );
    if (!mounted) return;
    if (yes != true) {
      setState(() => busy = false);
      return;
    }
    final outcome = await trading(context).trashFill(generation, expected: original);
    if (!mounted) return;
    if (outcome is Saved) {
      Navigator.of(context).maybePop();
    } else {
      setState(() {
        busy = false;
        error = tradingOutcome(outcome);
      });
    }
  }

  @override
  Widget build(BuildContext context) => TradingPage(
    route: 'trading/position/${widget.id}',
    title: 'Trading position',
    child: TradingData(
      builder: (context, data) {
        final all = [for (final setup in data.snapshot.setups.keys) ...data.snapshot.matched(setup).positions];
        final position = all.where((p) => p.id == widget.id).firstOrNull;
        if (position == null) {
          return const EmptyState(title: 'Position unavailable', message: 'It may have changed or moved to Deleted.');
        }
        return ListView(
          children: [
            SectionHeader(position.contract.label),
            ListTile(
              title: Text(
                '${position.direction.name} · ${position.isOpen ? 'Open' : 'Closed'}',
                style: OrbitText.on(context, OrbitText.row),
              ),
              subtitle: Text(position.product.name, style: OrbitText.dim(context, OrbitText.rowSecondary)),
            ),
            LabelAmountRow(
              label: 'Realised result after charges',
              amount: money(position.realisedNetPaise),
              tone: OrbitTone.bySign(position.realisedNetPaise),
            ),
            LabelAmountRow(label: 'Charges on this position', amount: money(position.chargesPaise)),
            if (error != null) ErrorState(message: error!, compact: true),
            const SectionHeader('Recorded fills'),
            for (final id in position.fillIds)
              if (data.snapshot.fills[id] case final r?) ...[
                ListTile(
                  title: Text(
                    '${r.fill.side.name} · ${r.fill.quantity} units',
                    style: OrbitText.on(context, OrbitText.row),
                  ),
                  subtitle: Text(
                    '${LocalDate.fromEpochMs(r.fill.at)} · ${r.fill.product.name}',
                    style: OrbitText.dim(context, OrbitText.rowSecondary),
                  ),
                ),
                LabelAmountRow(label: 'Fill price', amount: '₹${r.fill.price.toPlainString()}'),
                LabelAmountRow(label: 'Actual charges', amount: money(r.fill.charges.total)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.m),
                  child: Wrap(
                    spacing: OrbitSpacing.m,
                    children: [
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => tradingNavigate(context, 'trading/fill/${Uri.encodeComponent(r.id)}'),
                        child: const Text('Edit fill'),
                      ),
                      TextButton(
                        onPressed: busy ? null : () => trash(r, data.generation),
                        child: const Text('Delete whole fill'),
                      ),
                    ],
                  ),
                ),
              ],
          ],
        );
      },
    ),
  );
}

class TradingDeletedScreen extends StatefulWidget {
  const TradingDeletedScreen({super.key});
  @override
  State<TradingDeletedScreen> createState() => _TradingDeletedScreenState();
}

class _TradingDeletedScreenState extends State<TradingDeletedScreen> {
  bool busy = false;
  String? error;
  Future<void> restore(DeletedTradingFill item, int gen) async {
    if (busy) return;
    setState(() => busy = true);
    final result = await trading(context).restoreFill(gen, expected: item.record);
    if (mounted) {
      setState(() {
        busy = false;
        error = result is Saved ? null : tradingOutcome(result);
      });
    }
  }

  @override
  Widget build(BuildContext context) => TradingPage(
    route: 'trading/deleted',
    title: 'Deleted trading fills',
    child: TradingData(
      builder: (context, data) => ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(OrbitSpacing.m),
            child: Text(
              'Whole fills stay here for up to 30 days. Restoring a fill recalculates its trading results.',
              style: OrbitText.dim(context, OrbitText.rowSecondary),
            ),
          ),
          if (error != null) ErrorState(message: error!, compact: true),
          if (data.deleted.isEmpty) const EmptyState(title: 'No deleted fills', compact: true),
          for (final item in data.deleted)
            ListTile(
              title: Text(item.record.fill.contract.label, style: OrbitText.on(context, OrbitText.row)),
              subtitle: Text(
                item.reason ?? '${item.record.fill.side.name} · ${item.record.fill.quantity} units',
                style: OrbitText.dim(context, OrbitText.rowSecondary),
              ),
              trailing: TextButton(
                onPressed: busy || !item.canRestore ? null : () => restore(item, data.generation),
                child: const Text('Restore whole fill'),
              ),
            ),
        ],
      ),
    ),
  );
}
