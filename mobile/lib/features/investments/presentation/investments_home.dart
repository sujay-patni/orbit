import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart' show EmptyNote, OrbitTabStrip;
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/modules/module_scope.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/account_migration.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/unaccounted.dart';
import 'package:orbit/features/investments/presentation/investment_prereqs.dart';
import 'package:orbit/features/investments/presentation/investment_ui_state.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/features/investments/presentation/pnl_screen.dart' show pnlRoute;
import 'package:orbit/features/investments/presentation/sip_ipo_lists.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Investments home (0.6 F5 PLAN §5.2, D4; DESIGN-OVERHAUL §3.2): one summary card at cost, underlined tabs —
/// Holdings (Current / Sold), Activity, SIPs & IPOs — then one line of chips (platform, view) with a quiet sort
/// action, and holdings as flat rows grouped by kind with subtotals.
class InvestmentsHome extends StatefulWidget {
  /// Host tests whose synthetic platforms predate the rework turn the one-time update banner off so it does not
  /// shift unrelated layouts; the banner's own tests leave it on.
  @visibleForTesting
  static bool offerUpdate = true;

  const InvestmentsHome({super.key});
  @override
  State<InvestmentsHome> createState() => _InvestmentsHomeState();
}

enum HomeTab { holdings, activity, plans }

enum HoldingsView { current, sold }

enum PlansView { sips, ipos }

class _InvestmentsHomeState extends State<InvestmentsHome> with InvestmentSavedUi<InvestmentsHome> {
  HomeTab tab = HomeTab.holdings;
  HoldingsView holdingsView = HoldingsView.current;
  PlansView plansView = PlansView.sips;
  HoldingSort holdingSort = HoldingSort.invested;
  HistorySort historySort = HistorySort.recent;
  int viewEpoch = 0;
  String? platformId;

  /// The one-time account update banner was dismissed (the row stays in Platforms and accounts).
  bool updateDismissed = false;
  @override
  String get uiPrefix => 'home';
  @override
  Map<String, Object?> get savedFields => {
    'tab': tab,
    'holdingsView': holdingsView,
    'plansView': plansView,
    'holdingSort': holdingSort,
    'historySort': historySort,
    'platformId': platformId,
    'viewEpoch': viewEpoch,
    'updateDismissed': updateDismissed,
  };
  @override
  void restoreFields() {
    tab = readUi('tab', tab);
    holdingsView = readUi('holdingsView', holdingsView);
    plansView = readUi('plansView', plansView);
    holdingSort = readUi('holdingSort', holdingSort);
    historySort = readUi('historySort', historySort);
    platformId = readUi('platformId', platformId);
    updateDismissed = readUi('updateDismissed', updateDismissed);
    viewEpoch = readUi('viewEpoch', viewEpoch);
  }

  /// Changing a view drops the previous view's sort (it belongs to that list).
  void _switch(VoidCallback change) => changeUi(() {
    holdingSort = HoldingSort.invested;
    historySort = HistorySort.recent;
    change();
    viewEpoch++;
  });

  Future<void> _pickPlatform(InvestmentSnapshot s) async {
    final platforms = s.platforms.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final picked = await showOrbitPickerSheet<String>(
      context,
      builder: (context, select, close) => OrbitTwoLevelPicker<String>(
        title: 'Platform',
        selected: platformId ?? '',
        groups: [
          PickerGroup(
            label: 'Platforms',
            items: [
              const PickerItem(value: '', label: 'All platforms'),
              for (final p in platforms) PickerItem(value: p.id, label: p.name),
            ],
          ),
        ],
        onSelect: select,
        onClose: close,
      ),
    );
    if (picked != null && mounted) changeUi(() => platformId = picked.isEmpty ? null : picked);
  }

  /// The chip line under the tabs: platform filter, the tab's view chips, and the sort action.
  Widget? _controls(InvestmentSnapshot s, int pending, String? platformName) {
    final chips = <Widget>[
      if (s.platforms.length > 1)
        _FilterChip(
          key: const Key('investments-platform-chip'),
          label: platformName ?? 'All platforms',
          selected: platformName != null,
          dropdown: true,
          onTap: () => _pickPlatform(s),
        ),
      if (tab == HomeTab.holdings)
        for (final (view, label) in [(HoldingsView.current, 'Current'), (HoldingsView.sold, 'Sold')])
          _FilterChip(
            label: label,
            selected: holdingsView == view,
            onTap: () {
              if (holdingsView != view) _switch(() => holdingsView = view);
            },
          ),
      if (tab == HomeTab.plans)
        for (final (view, label) in [
          (PlansView.sips, pending > 0 ? 'SIPs ($pending)' : 'SIPs'),
          (PlansView.ipos, 'IPOs'),
        ])
          _FilterChip(
            label: label,
            selected: plansView == view,
            onTap: () {
              if (plansView != view) _switch(() => plansView = view);
            },
          ),
    ];
    final sort = tab != HomeTab.holdings
        ? null
        : holdingsView == HoldingsView.current
        ? _SortAction<HoldingSort>(
            values: HoldingSort.values,
            current: holdingSort,
            labels: const ['Invested amount', 'Name', 'Recently bought'],
            onPick: (v) => changeUi(() => holdingSort = v),
          )
        : _SortAction<HistorySort>(
            values: HistorySort.values,
            current: historySort,
            labels: const ['Latest sale', 'Profit, highest first', 'Loss, biggest first', 'Name'],
            onPick: (v) => changeUi(() => historySort = v),
          );
    if (chips.isEmpty && sort == null) return null;
    // The chips scroll sideways at narrow widths or large text instead of wrapping (§2.1 rule 9); the sort
    // action keeps its own trailing slot so it is never pushed off screen.
    return Padding(
      key: const Key('investments-controls'),
      padding: const EdgeInsetsDirectional.only(
        start: OrbitSpacing.gutter,
        end: OrbitSpacing.gutter - OrbitSpacing.s,
        top: OrbitSpacing.xs,
        bottom: OrbitSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              key: const Key('investments-chips'),
              scrollDirection: Axis.horizontal,
              child: Row(mainAxisSize: MainAxisSize.min, spacing: OrbitSpacing.s, children: chips),
            ),
          ),
          if (sort != null) ...[const SizedBox(width: OrbitSpacing.xs), sort],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final s = view.snapshot;
      if (platformId != null && !s.platforms.any((p) => p.id == platformId)) platformId = null;
      final onPlatform = instrumentsOn(s, platformId);
      final pending = s.trades
          .where((t) => !t.trashed && t.sipScheduleId != null && !t.confirmed && onPlatform.contains(t.instrumentId))
          .length;
      final ledger = LedgerScope.of(context).state;
      final balances = todayBalances(ledger);
      final all = Holdings.of(s, accountBalances: balances);
      final holdings = platformId == null ? all : all.where((h) => h.instrument.platformId == platformId).toList();
      final unaccounted = Unaccounted.total(
        Unaccounted.of(
          s,
          balances,
          holdings: all,
        ).where((r) => platformId == null || r.platform.id == platformId).toList(),
      );
      final showUpdate =
          InvestmentsHome.offerUpdate && !updateDismissed && AccountMigration.needed(s, ledger.groups, ledger.accounts);
      final (label, route) = switch (tab) {
        HomeTab.plans when plansView == PlansView.ipos => ('Apply for IPO', 'investments/ipo/new'),
        HomeTab.plans => ('New SIP', sipFormRoute(platformId)),
        _ => ('Record trade', newTradeRoute(null, null, platformId)),
      };
      final ready = view.ready && view.error == null;
      final platformName = s.platforms.where((p) => p.id == platformId).firstOrNull?.name;
      final controls = _controls(s, pending, platformName);
      return PageFrame(
        route: 'investments',
        child: OrbitScaffold(
          title: 'Investments',
          leading: OrbitLeading.none,
          actions: [
            OrbitHeaderAction(
              icon: Icons.insights_outlined,
              label: 'Profit & loss',
              onPressed: () => navigate(context, pnlRoute),
            ),
          ],
          floatingAction: ready && s.platforms.isNotEmpty
              ? FloatingActionButton.extended(
                  heroTag: null,
                  onPressed: () => navigate(context, route),
                  icon: const Icon(Icons.add),
                  label: Text(label),
                )
              : null,
          body: InvestmentLoading(
            view: view,
            child: s.platforms.isEmpty
                ? ListView(
                    children: [
                      noPlatformGate(context),
                      const _TradingRow(),
                      const RouteHelpLink(topic: 'investments'),
                    ],
                  )
                // The card, tabs and chip line lead each tab's list and scroll with it, so the list keeps its own
                // restored scroll position and nothing is fixed above it at large text sizes.
                : KeyedSubtree(
                    key: PageStorageKey('investment-view-$viewEpoch'),
                    child: Builder(
                      builder: (context) {
                        final header = InvestmentListHeader(
                          top: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              PortfolioCard(
                                holdings: holdings,
                                unaccountedPaise: unaccounted,
                                onUnaccounted: () => navigate(context, setupRoute),
                              ),
                              if (showUpdate)
                                OrbitListRow(
                                  key: const Key('investments-update-banner'),
                                  leading: const Icon(Icons.update),
                                  headline: 'Update investment accounts',
                                  supporting: 'One Stocks and one Mutual funds account per platform',
                                  supportingLines: 2,
                                  chevron: true,
                                  actions: [
                                    OrbitRowAction(
                                      label: 'Dismiss',
                                      onSelected: () => changeUi(() => updateDismissed = true),
                                    ),
                                  ],
                                  onTap: () => navigate(context, migrationRoute),
                                ),
                            ],
                          ),
                          pinned: [
                            OrbitTabStrip(
                              labels: ['Holdings', 'Activity', pending > 0 ? 'SIPs & IPOs ($pending)' : 'SIPs & IPOs'],
                              selected: tab.index,
                              onSelect: (i) {
                                if (i != tab.index) _switch(() => tab = HomeTab.values[i]);
                              },
                            ),
                            ?controls,
                          ],
                        );
                        return switch (tab) {
                          HomeTab.holdings when holdingsView == HoldingsView.sold => HistoryList(
                            header: header,
                            holdings: holdings,
                            sort: historySort,
                            showPlatform: platformId == null,
                          ),
                          HomeTab.holdings => HoldingsList(
                            header: header,
                            holdings: holdings,
                            sort: holdingSort,
                            showPlatform: platformId == null,
                          ),
                          HomeTab.plans when plansView == PlansView.ipos => IpoList(
                            header: header,
                            snapshot: s,
                            platformId: platformId,
                          ),
                          HomeTab.plans => SipList(header: header, snapshot: s, platformId: platformId),
                          HomeTab.activity => ActivityList(
                            header: header,
                            trades: s.trades
                                .where(
                                  (t) =>
                                      platformId == null ||
                                      s.instruments.any((i) => i.id == t.instrumentId && i.platformId == platformId),
                                )
                                .toList(),
                            names: {for (final i in s.instruments) i.id: i.name},
                          ),
                        };
                      },
                    ),
                  ),
          ),
        ),
      );
    },
  );
}

/// A filter or view chip in the home's chip line, in F1's chip style (fill, accent tint when selected).
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.dropdown = false,
  });
  final String label;
  final bool selected, dropdown;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.onPrimaryContainer : scheme.onSurface;
    return ChoiceChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, maxLines: 1),
          if (dropdown) Icon(Icons.arrow_drop_down, size: 18, color: color),
        ],
      ),
      tooltip: dropdown ? 'Platform: $label' : null,
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      labelStyle: OrbitText.row.copyWith(color: color, fontWeight: selected ? FontWeight.w600 : FontWeight.w400),
    );
  }
}

/// The screen's one summary card (DESIGN-OVERHAUL §2.1 rule 8, §3.2): invested at cost, then a hairline and
/// key–value lines. Only figures Orbit records; market value is not tracked.
class PortfolioCard extends StatelessWidget {
  const PortfolioCard({super.key, required this.holdings, this.unaccountedPaise = 0, this.onUnaccounted});
  final List<Holding> holdings;

  /// Money on the platform accounts that no holding explains (investments rework, PLAN R.3 D); shown when
  /// not zero.
  final int unaccountedPaise;
  final VoidCallback? onUnaccounted;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final summary = Holdings.summary(holdings);
    final realised = holdings.fold(0, (sum, h) => sum + (h.problem == null ? h.realisedPaise : 0));
    Widget line(String label, Widget value) => cardLine(context, label, value);
    return OrbitCard(
      key: const Key('investments-summary'),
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
          Text('Invested at cost', style: OrbitText.dim(context, OrbitText.label)),
          const SizedBox(height: OrbitSpacing.xs),
          investmentMoney(
            context,
            summary.investedPaise,
            size: MoneyTextSize.display,
            alignment: AlignmentDirectional.centerStart,
          ),
          const SizedBox(height: OrbitSpacing.s),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          line(
            'Current holdings',
            Text(
              '${summary.count}',
              textAlign: TextAlign.end,
              style: OrbitText.on(context, OrbitText.amount),
            ),
          ),
          if (realised != 0) line('Realised P/L', investmentPnl(context, realised)),
          if (unaccountedPaise != 0)
            InkWell(
              key: const Key('investments-unaccounted-line'),
              onTap: onUnaccounted,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
                child: line('Unaccounted in platforms', investmentMoney(context, unaccountedPaise)),
              ),
            ),
          const SizedBox(height: OrbitSpacing.s),
          Text('Market value is not tracked.', style: OrbitText.dim(context, OrbitText.caption)),
        ],
      ),
    );
  }
}

/// "More": platform setup and the Trading records entry when Trading is on (D6).
class _TradingRow extends StatelessWidget {
  const _TradingRow();
  @override
  Widget build(BuildContext context) => OrbitSection(
    title: 'More',
    children: [
      OrbitListRow(
        leading: const Icon(Icons.settings_outlined),
        headline: 'Platforms and accounts',
        supporting: 'Each platform, its accounts and Unaccounted money',
        onTap: () => navigate(context, setupRoute),
      ),
      if (ModuleScope.of(context).isOn(OrbitModule.trading))
        OrbitListRow(
          leading: const Icon(Icons.candlestick_chart_outlined),
          headline: 'Trading',
          supporting: 'Intraday and F&O records',
          onTap: () => navigate(context, 'trading'),
        ),
    ],
  );
}

String kindSection(AssetKind k) => switch (k) {
  AssetKind.stock => 'Stocks',
  AssetKind.mf => 'Mutual funds',
  AssetKind.other => 'Other holdings',
};

/// One holding as a flat list row (DESIGN-OVERHAUL §3.2): name, "Platform · quantity", the invested amount on the
/// right with a signed realised P/L line under it only when non-zero. No icon: the kind section says the type.
class HoldingCard extends StatelessWidget {
  const HoldingCard({super.key, required this.holding, this.platformName});
  final Holding holding;
  final String? platformName;

  @override
  Widget build(BuildContext context) {
    final h = holding, i = h.instrument;
    final units = i.kind == AssetKind.stock ? 'shares' : 'units';
    final detail =
        h.problem ??
        [
          ?platformName,
          if (h.quantity != null)
            '${decimal(h.quantity!)} $units'
          else
            i.kind == AssetKind.other ? 'Invested amount' : 'Amount only',
        ].join(' · ');
    final realised = h.problem == null ? h.realisedPaise : 0;
    return OrbitListRow(
      headline: i.name,
      supporting: detail,
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          investmentMoney(context, h.costPaise),
          if (realised != 0) investmentPnlLine(context, realised),
        ],
      ),
      onTap: () => navigate(context, instrumentRoute(i.id)),
    );
  }
}

String kindLabelOf(AssetKind k) => switch (k) {
  AssetKind.stock => 'Stock',
  AssetKind.mf => 'Mutual fund',
  AssetKind.other => 'Other holding',
};

/// The kind section's subtotal, bounded so a long amount scales down instead of overflowing the label row.
Widget _subtotal(BuildContext context, Widget amount) => ConstrainedBox(
  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.55),
  child: Padding(
    padding: const EdgeInsetsDirectional.only(end: OrbitSpacing.m),
    child: amount,
  ),
);

class HoldingsList extends StatelessWidget {
  const HoldingsList({
    super.key,
    required this.holdings,
    this.sort = HoldingSort.invested,
    this.showPlatform = true,
    this.header,
  });
  final List<Holding> holdings;

  /// The home's summary card, tabs and chip line, first in the list.
  final InvestmentListHeader? header;
  final HoldingSort sort;
  final bool showPlatform;

  @override
  Widget build(BuildContext context) {
    final held = Holdings.sorted(Holdings.current(holdings), sort);
    final names = _platformNames(context);
    return InvestmentHomeList(
      key: const PageStorageKey('investment-holdings'),
      header: header,
      children: [
        if (held.isEmpty) const EmptyNote('No holdings yet. Record a purchase to start.'),
        for (final k in AssetKind.values)
          if (held.any((h) => h.instrument.kind == k))
            OrbitSection(
              title: kindSection(k),
              trailing: _subtotal(
                context,
                investmentMoney(
                  context,
                  held.where((h) => h.instrument.kind == k).fold(0, (sum, h) => sum + h.costPaise),
                ),
              ),
              children: [
                for (final h in held.where((h) => h.instrument.kind == k))
                  HoldingCard(holding: h, platformName: showPlatform ? names[h.instrument.platformId] : null),
              ],
            ),
        const _TradingRow(),
        const RouteHelpLink(topic: 'investments'),
      ],
    );
  }
}

Map<String, String> _platformNames(BuildContext context) => {
  for (final p in investments(context).view.value.snapshot.platforms) p.id: p.name,
};

class HistoryList extends StatelessWidget {
  const HistoryList({
    super.key,
    required this.holdings,
    this.sort = HistorySort.recent,
    this.showPlatform = true,
    this.header,
  });
  final List<Holding> holdings;
  final InvestmentListHeader? header;
  final HistorySort sort;
  final bool showPlatform;

  @override
  Widget build(BuildContext context) {
    final sold = Holdings.sortedSold(Holdings.withSales(holdings).map(Holdings.sold).toList(), sort);
    final total = sold.fold(0, (sum, c) => sum + c.realisedPaise);
    final names = _platformNames(context);
    return InvestmentHomeList(
      key: const PageStorageKey('investment-history'),
      header: header,
      children: [
        if (sold.isEmpty)
          const EmptyNote('Investments you sell, fully or partly, appear here.')
        else
          // Sold totals as one flat row: the summary card above stays the screen's only card.
          OrbitListRow(
            headline: 'Realised P/L',
            supporting:
                'Sold for ${shown(context, sold.fold(0, (sum, c) => sum + c.soldPaise))} · '
                'cost ${shown(context, sold.fold(0, (sum, c) => sum + c.soldCostPaise))}',
            trailing: investmentPnl(context, total),
          ),
        for (final k in AssetKind.values)
          if (sold.any((c) => c.holding.instrument.kind == k))
            OrbitSection(
              title: kindSection(k),
              children: [
                for (final c in sold.where((c) => c.holding.instrument.kind == k))
                  OrbitListRow(
                    headline: c.holding.instrument.name,
                    supporting: [
                      if (showPlatform) ?names[c.holding.instrument.platformId],
                      c.soldQuantity == null
                          ? 'Sold'
                          : '${decimal(c.soldQuantity!)} ${k == AssetKind.stock ? 'shares' : 'units'} sold',
                      c.stillHeld
                          ? c.holding.quantity == null
                                ? 'partly held'
                                : '${decimal(c.holding.quantity!)} still held'
                          : 'sold out',
                      if (c.lastSaleAt != null) dayLabel(c.lastSaleAt!),
                    ].join(' · '),
                    supportingLines: 2,
                    trailing: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        investmentPnl(context, c.realisedPaise),
                        if (c.returnPercent != null)
                          Text(
                            '${c.returnPercent!.signum > 0 ? '+' : ''}${decimal(c.returnPercent!)}%',
                            style: OrbitText.dim(context, OrbitText.rowSecondary),
                          ),
                      ],
                    ),
                    onTap: () => navigate(context, instrumentRoute(c.holding.instrument.id)),
                  ),
              ],
            ),
      ],
    );
  }
}

/// Sort as a quiet icon action in the chip line's trailing slot (DESIGN-OVERHAUL §2.3): a 48 dp target
/// whose tooltip and semantics label name the current order, so it never clips at narrow widths or large text.
class _SortAction<T> extends StatelessWidget {
  const _SortAction({required this.values, required this.current, required this.labels, required this.onPick});
  final List<T> values;
  final T current;
  final List<String> labels;
  final ValueChanged<T> onPick;
  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<T>(
      key: const Key('investments-sort'),
      onSelected: onPick,
      tooltip: 'Sort: ${labels[values.indexOf(current)]}',
      icon: Icon(Icons.sort, color: Theme.of(context).colorScheme.onSurfaceVariant),
      itemBuilder: (_) => [
        for (final (i, value) in values.indexed)
          CheckedPopupMenuItem(value: value, checked: current == value, child: Text(labels[i])),
      ],
    );
  }
}

class ActivityList extends StatelessWidget {
  const ActivityList({super.key, required this.trades, required this.names, this.header});
  final List<Trade> trades;
  final InvestmentListHeader? header;
  final Map<String, String> names;
  @override
  Widget build(BuildContext context) {
    final live = trades.where((t) => !t.trashed).toList()
      ..sort(
        (a, b) => a.at != b.at ? b.at.compareTo(a.at) : b.seq.compareTo(a.seq),
      );
    final deleted = trades.where((t) => t.trashed);
    return InvestmentHomeList(
      key: const PageStorageKey('investment-activity'),
      header: header,
      children: [
        if (live.isEmpty) const EmptyNote('No trades recorded yet.'),
        for (final t in live) InvestmentTradeRow(trade: t, name: names[t.instrumentId] ?? ''),
        if (deleted.isNotEmpty)
          OrbitSection(
            title: 'Deleted trades',
            dividers: false,
            children: [for (final t in deleted) InvestmentTradeRow(trade: t, name: names[t.instrumentId] ?? '')],
          ),
      ],
    );
  }
}
