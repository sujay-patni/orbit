import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/modules/module_scope.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/goals/goals.dart' show GoalsRepository, GoalsSnapshot;
import 'package:orbit/features/home/domain/home_summary.dart';
import 'package:orbit/features/home/presentation/home_attention.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/home/presentation/home_card_observation.dart';
import 'package:orbit/features/home/presentation/home_card_view.dart';
import 'package:orbit/features/home/presentation/home_catalogue.dart';
import 'package:orbit/features/home/presentation/home_layout.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

export 'package:orbit/features/home/domain/home_summary.dart' show HomeCash, homeCash;

/// Owns only page listeners; the real repository belongs to the runtime.
class HomeRoute extends StatelessWidget {
  const HomeRoute({super.key});
  @override
  Widget build(BuildContext context) {
    final repository = GoalsRepository.of(LedgerScope.read(context).runtime);
    return ValueListenableBuilder<GoalsSnapshot>(
      valueListenable: repository.state,
      builder: (context, snapshot, _) => ValueListenableBuilder<bool>(
        valueListenable: repository.ready,
        builder: (context, ready, _) => HomeScreen(snapshot: snapshot, ledgerReady: ready),
      ),
    );
  }
}

/// Read inputs come from M4's coherent Goals read model; this page never reads or writes its tables.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.snapshot,
    required this.ledgerReady,
    this.cards,
    this.actions,
    this.attentionSources,
  });
  final GoalsSnapshot snapshot;
  final bool ledgerReady;

  /// The catalogue, [HomeCatalogue] when null (tests pass fakes); ordered and hidden by the saved layout.
  final List<HomeCatalogueCard>? cards;
  final List<HomeQuickActionEntry>? actions;
  final List<HomeCardSource>? attentionSources;

  @override
  Widget build(BuildContext context) {
    final s = LedgerScope.of(context).state;
    final nav = OrbitShell.of(context).nav;
    final privacy = AmountPrivacy.of(context);
    String amount(int v) => privacy.show(money(v, s.mainCurrency));
    void accounts() => nav.openMoney('accounts');
    void goals() => nav.push<void>('goals');
    final cash = snapshot.error == null && snapshot.loaded && ledgerReady ? homeCash(snapshot, s.mainCurrency) : null;
    final totals = s.totals;
    final cardsToPay = homeCardsToPay(s);
    final runtime = LedgerScope.read(context).runtime;
    return ValueListenableBuilder<Settings>(
      valueListenable: runtime.settings,
      builder: (context, settings, _) => _page(
        context,
        settings.homeLayout,
        runtime,
        s,
        nav,
        privacy,
        amount,
        accounts,
        goals,
        cash,
        totals,
        cardsToPay,
      ),
    );
  }

  Widget _page(
    BuildContext context,
    String layoutText,
    OrbitRuntime runtime,
    LedgerView s,
    OrbitNavigator nav,
    AmountPrivacy privacy,
    String Function(int) amount,
    VoidCallback accounts,
    VoidCallback goals,
    HomeCash? cash,
    Totals totals,
    int cardsToPay,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = OrbitTokens.of(context);
    return PageFrame(
      route: 'home',
      child: Stack(
        children: [
          Column(
            children: [
              OrbitTopBar(
                title: 'Home',
                actions: [
                  IconButton(
                    tooltip: 'Edit Home',
                    onPressed: () => nav.push<void>('home/edit'),
                    icon: const Icon(Icons.dashboard_customize_outlined),
                  ),
                  IconButton(
                    tooltip: 'Search transactions',
                    onPressed: () => nav.push<void>('search'),
                    icon: const Icon(Icons.search),
                  ),
                ],
              ),
              Expanded(
                child: SingleChildScrollView(
                  key: const PageStorageKey('money.home'),
                  // No side padding here: Home's cards are F9 SummaryCards, which inset themselves by
                  // OrbitSpacing.l; the summary panel and quick actions use the same inset.
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          margin: const EdgeInsets.symmetric(
                            horizontal: OrbitSpacing.l,
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [scheme.surfaceContainerLow, scheme.primaryContainer],
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Net worth',
                                style: OrbitText.rowSecondary.copyWith(color: scheme.onSurfaceVariant),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 2,
                                  bottom: 8,
                                ),
                                child: Text(
                                  amount(totals.net),
                                  style: totals.net < 0
                                      ? OrbitText.displayFigure.copyWith(
                                          color: tokens.expense,
                                        )
                                      : OrbitText.displayFigure.copyWith(color: scheme.onSurface),
                                ),
                              ),
                              InkWell(
                                onTap: accounts,
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Assets',
                                              style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                                            ),
                                            Text(
                                              privacy.show(
                                                moneyAbs(
                                                  totals.assets,
                                                  s.mainCurrency,
                                                ),
                                              ),
                                              style: OrbitText.summaryFigure.copyWith(
                                                color: tokens.income,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              'Liabilities',
                                              style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                                            ),
                                            Text(
                                              privacy.show(
                                                moneyAbs(
                                                  totals.liabilities,
                                                  s.mainCurrency,
                                                ),
                                              ),
                                              style: OrbitText.summaryFigure.copyWith(
                                                color: tokens.expense,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (snapshot.error != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    'Cash balances are unavailable right now.',
                                    style: OrbitText.row.copyWith(color: scheme.error),
                                  ),
                                )
                              else if (cash == null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    'Loading balances…',
                                    style: OrbitText.row.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                )
                              else ...[
                                _CashLine(
                                  title: 'Cash in bank accounts',
                                  detail: 'Today',
                                  value: amount(cash.total),
                                  onTap: accounts,
                                ),
                                if (cash.reserved > 0) ...[
                                  _CashLine(
                                    title: 'Reserved for goals',
                                    detail: 'Kept in your accounts, not spent',
                                    value: amount(cash.reserved),
                                    onTap: goals,
                                  ),
                                  _CashLine(
                                    title: 'Not reserved',
                                    detail: 'Per account · not a spending limit',
                                    value: amount(cash.unreserved),
                                    onTap: accounts,
                                  ),
                                ],
                                if (cash.shortfall > 0)
                                  _CashLine(
                                    title: cash.shortAccounts.length == 1
                                        ? '${cash.shortAccounts.single} is short'
                                        : '${cash.shortAccounts.length} accounts are short',
                                    detail: 'Below their goal reservations · not offset by other cash',
                                    value: amount(cash.shortfall),
                                    color: tokens.expense,
                                    onTap: goals,
                                  ),
                                if (cardsToPay > 0)
                                  _CashLine(
                                    title: 'Cards to pay',
                                    detail: 'Billed, due on the payment date',
                                    value: amount(cardsToPay),
                                    onTap: accounts,
                                  ),
                                _CashLine(
                                  title: 'Accounts',
                                  detail: 'All balances, cards and loans',
                                  onTap: accounts,
                                ),
                              ],
                            ],
                          ),
                        ),
                        ..._afterSummary(context, runtime, layoutText, s),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            right: 16,
            bottom: 16,
            child: Semantics(
              label: 'Add expense',
              button: true,
              child: ExcludeSemantics(
                child: FloatingActionButton.extended(
                  onPressed: () => nav.newTx<void>(type: 'expense'),
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                  icon: const Icon(Icons.add),
                  label: const Text('Expense'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Quick actions, Needs attention, then the user's cards in their order (PLAN section 2).
  List<Widget> _afterSummary(
    BuildContext context,
    OrbitRuntime runtime,
    String layoutText,
    LedgerView ledger,
  ) {
    final nav = OrbitShell.of(context).nav;
    final layout = HomeLayout.decode(layoutText);
    final modules = ModuleScope.of(context);
    bool on(OrbitModule? m) => m == null || modules.isOn(m);
    // An off module's cards and actions are left out entirely (F8); their data is untouched.
    final placements = layout.resolve(cards ?? HomeCatalogue.cards).where((p) => on(p.card.module)).toList();
    final quick = layout.resolveActions(actions ?? HomeCatalogue.actions).where((a) => on(a.module)).toList();
    // Every real-money source, shown or hidden (decision D8 = A); practice never raises attention.
    final attention = <(int, HomeCardSource)>[
      for (final (i, p) in placements.indexed)
        if (p.card.source case final src? when !src.practice) (i, src),
      for (final (i, src)
          in (attentionSources ?? HomeCatalogue.attentionOnly).where((src) => on(OrbitModule.byId(src.id))).indexed)
        if (!src.practice) (placements.length + i, src),
    ];
    final missingEntries = ledger.uncategorisedEntries.length;
    final missingRecurring = ledger.uncategorisedRecurringCount;
    final ledgerAttention = [
      if (missingEntries > 0)
        HomeAttention(
          id: 'ledger.uncategorised',
          text: missingEntries == 1 ? '1 entry needs a category' : '$missingEntries entries need a category',
          severity: 2,
          target: const PushRoute('entries/needs-category'),
        ),
      if (missingRecurring > 0)
        HomeAttention(
          id: 'ledger.recurring.uncategorised',
          text: missingRecurring == 1
              ? '1 repeating entry needs a category'
              : '$missingRecurring repeating entries need a category',
          severity: 2,
          target: const PushRoute('repeats'),
        ),
    ];
    final watched = [
      for (final (_, src) in attention) HomeCardObservation.of(runtime, src),
    ];
    final availability = {
      for (final entry in quick)
        if (entry.requiresReadySource case final source?) entry: HomeCardObservation.of(runtime, source),
    };
    // DESIGN-OVERHAUL §3.6: an action new to a saved list is offered once, when its source is ready.
    final offers = [
      for (final entry in actions ?? HomeCatalogue.actions)
        if (entry.offerOnce && on(entry.module) && layout.offerAction(entry.action.id) != null)
          if (entry.requiresReadySource case final source?) (entry.action.id, HomeCardObservation.of(runtime, source)),
    ];
    return [
      if (offers.isNotEmpty) _QuickActionOffer(offers: offers),
      if (quick.isNotEmpty)
        ListenableBuilder(
          listenable: Listenable.merge(availability.values),
          builder: (context, _) {
            final visible = quick.where((entry) {
              final observation = availability[entry];
              return observation == null || observation.value is HomeCardReady;
            }).toList();
            if (visible.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(OrbitSpacing.l, 12, OrbitSpacing.l, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in visible)
                    OutlinedButton.icon(
                      key: ValueKey('quick:${q.action.id}'),
                      onPressed: () => openHomeTarget(nav, q.action.target),
                      icon: Icon(q.action.icon, size: 18),
                      label: Text(q.action.label),
                    ),
                ],
              ),
            );
          },
        ),
      ListenableBuilder(
        listenable: Listenable.merge([...watched, runtime.ledgerUpgradeNotice]),
        builder: (context, _) {
          final notice = runtime.ledgerUpgradeNotice.value;
          final items = [
            if (notice != null)
              HomeAttentionItem(
                'ledger',
                HomeAttention(
                  id: 'ledger.upgrade',
                  text: notice,
                  severity: 1,
                  target: const PushRoute('entries/needs-category'),
                ),
                placements.length + attention.length,
              ),
            for (final item in ledgerAttention) HomeAttentionItem('ledger', item, placements.length + attention.length),
            for (final (k, (rank, src)) in attention.indexed)
              if (watched[k].value case HomeCardReady(attention: final list))
                for (final a in list) HomeAttentionItem(src.id, a, rank),
          ];
          return items.isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: OrbitSpacing.xs),
                  child: HomeAttentionSection(
                    items: items,
                    onItemOpened: (item) {
                      if (item.id == 'ledger.upgrade') unawaited(runtime.dismissLedgerUpgradeNotice());
                    },
                  ),
                );
        },
      ),
      for (final p in placements)
        if (p.shown)
          Padding(
            key: ValueKey('home.card:${p.card.id}'),
            padding: const EdgeInsets.only(top: OrbitSpacing.xs),
            child: p.card.view != null
                ? p.card.view!(context)
                : p.card.source == null
                ? _shortcuts(nav)
                : _sourceCard(p.card, HomeCardObservation.of(runtime, p.card.source!)),
          ),
      const SizedBox(height: 80),
    ];
  }

  /// An `onlyWhenReady` card draws nothing until its source has something to show (Capture while off).
  Widget _sourceCard(HomeCatalogueCard card, HomeCardObservation observation) {
    final view = HomeSourceCard(card: card, observation: observation);
    if (!card.onlyWhenReady) return view;
    return ValueListenableBuilder<HomeCardState>(
      valueListenable: observation,
      builder: (context, state, _) => switch (state) {
        HomeCardLoading() || HomeCardNotSetUp() => const SizedBox.shrink(),
        _ => view,
      },
    );
  }

  Widget _shortcuts(OrbitNavigator nav) {
    void accounts() => nav.openMoney('accounts');
    void goals() => nav.push<void>('goals');
    return HomeCardFrame(
      title: 'Shortcuts',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _tileRow(
            _LinkTile(
              'Transactions',
              'Daily, calendar, notes',
              () => nav.openMoney('txs'),
            ),
            _LinkTile(
              'Stats',
              'Income and spending',
              () => nav.openMoney('stats'),
            ),
          ),
          const SizedBox(height: 12),
          _tileRow(
            _LinkTile('Goals', 'Savings and reserves', goals),
            _LinkTile('Accounts', 'Balances by group', accounts),
          ),
          const SizedBox(height: 12),
          _tileRow(
            _LinkTile(
              'People',
              'To receive and to pay',
              () => nav.push<void>('people'),
            ),
            _LinkTile(
              'Personal spending',
              'Your share when you bought',
              () => nav.push<void>('personal-spending'),
            ),
          ),
          const SizedBox(height: 12),
          _tileRow(
            _LinkTile(
              'Investments',
              'Holdings at recorded cost',
              () => nav.openTab('investments'),
            ),
            const SizedBox(),
          ),
        ],
      ),
    );
  }

  Widget _tileRow(Widget first, Widget second) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: first),
      const SizedBox(width: 8),
      Expanded(child: second),
    ],
  );
}

/// Applies [HomeLayout.offerAction] for each offered action once its source is ready. Draws nothing.
class _QuickActionOffer extends StatefulWidget {
  const _QuickActionOffer({required this.offers});
  final List<(String, HomeCardObservation)> offers;
  @override
  State<_QuickActionOffer> createState() => _QuickActionOfferState();
}

class _QuickActionOfferState extends State<_QuickActionOffer> {
  final _requested = <String>{};

  void _listen(List<(String, HomeCardObservation)> offers, {required bool on}) {
    for (final (_, o) in offers) {
      on ? o.addListener(_check) : o.removeListener(_check);
    }
  }

  @override
  void initState() {
    super.initState();
    _listen(widget.offers, on: true);
    _check();
  }

  @override
  void didUpdateWidget(_QuickActionOffer old) {
    super.didUpdateWidget(old);
    _listen(old.offers, on: false);
    _listen(widget.offers, on: true);
    _check();
  }

  @override
  void dispose() {
    _listen(widget.offers, on: false);
    super.dispose();
  }

  void _check() {
    final ready = [
      for (final (id, o) in widget.offers)
        if (o.value is HomeCardReady && _requested.add(id)) id,
    ];
    if (ready.isEmpty) return;
    final store = LedgerScope.read(context);
    final generation = store.runtime.datasetGeneration.value;
    // Outside build: the settings notifier must not fire while Home is building.
    scheduleMicrotask(() {
      final runtime = store.runtime;
      if (runtime.datasetGeneration.value != generation) return;
      final settings = runtime.settings.value;
      var layout = HomeLayout.decode(settings.homeLayout);
      for (final id in ready) {
        layout = layout.offerAction(id) ?? layout;
      }
      final text = layout.encode();
      if (text != settings.homeLayout) unawaited(store.updateSettings(settings.copyWith(homeLayout: text)));
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _CashLine extends StatelessWidget {
  const _CashLine({
    required this.title,
    required this.detail,
    required this.onTap,
    this.value,
    this.color,
  });
  final String title, detail;
  final String? value;
  final Color? color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Divider(
        height: 1,
        thickness: 1,
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
      InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: OrbitText.row.copyWith(color: Theme.of(context).colorScheme.onSurface)),
                      Text(
                        detail,
                        style: OrbitText.caption.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    value ?? '›',
                    style: OrbitText.row.copyWith(
                      color: value == null
                          ? Theme.of(context).colorScheme.onSurfaceVariant
                          : color ?? Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

class _LinkTile extends StatelessWidget {
  const _LinkTile(this.title, this.detail, this.onTap);
  final String title, detail;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 56),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(8),
    ),
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: OrbitText.row.copyWith(color: Theme.of(context).colorScheme.onSurface)),
            Text(detail, style: OrbitText.caption.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    ),
  );
}
