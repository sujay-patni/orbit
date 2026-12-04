import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/people_screen.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/shared_bill_screen.dart';
import 'package:orbit/features/shared_money/presentation/shared_money_ui.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';

enum PeopleView { people, groups }

/// People (0.6 F4 PLAN §6.1, §18.3 H–J): one title from every entry point, a People | Groups segmented control, a
/// shared-account filter, list rows with "owes you" / "you owe" next to the amount, each shared account's
/// Unaccounted as its own row (so People adds up to the accounts), and one primary action (Record shared money).
/// With no shared account yet it says to create one first and links to Add account (type Shared). Older 0.3 records
/// appear in ⋮ only when they exist.
class PeopleHomeScreen extends StatefulWidget {
  const PeopleHomeScreen({super.key, this.initialItemId});

  /// `people?item=…`: a shared bill opens its detail; a 0.3 item opens Older records at that item.
  final String? initialItemId;

  @override
  State<PeopleHomeScreen> createState() => _PeopleHomeScreenState();
}

class _PeopleHomeScreenState extends State<PeopleHomeScreen> {
  OrbitRouteUiState? _saved;
  PeopleView _view = PeopleView.people;
  String _app = 'all';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved != null) return;
    _saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _view = PeopleView.values.where((v) => v.name == _saved!.read<String>('people.view')).firstOrNull ?? _view;
    _app = _saved!.read<String>('people.app') ?? _app;
  }

  void _set(void Function() change) => setState(() {
    change();
    _saved!
      ..write('people.view', _view.name)
      ..write('people.app', _app);
  });

  @override
  Widget build(BuildContext context) => PeopleSourcesBody(
    fallbackRoute: 'people',
    fallbackTitle: 'People',
    builder: (context, ready) {
      final itemId = widget.initialItemId;
      if (itemId != null) {
        final bill = ready.snapshot.bill(itemId);
        final legacy = ready.legacy.items.any((i) => i.id == itemId);
        if (bill != null && !legacy) return SharedBillView(ready: ready, bill: bill);
        if (legacy && bill == null) return PeopleScreen(readOnly: true, initialItemId: itemId);
        return sharedPage(
          route: 'people',
          title: 'People',
          body: ErrorState(
            message: bill != null
                ? 'This shared link is ambiguous. Open its source in People.'
                : 'This shared record is no longer available.',
          ),
        );
      }
      return _home(context, ready);
    },
  );

  Widget _home(BuildContext context, SourcesUiReady ready) {
    final s = ready.snapshot;
    final accounts = ready.accounts;
    final filter = accounts.where((a) => a.kind.code == _app).firstOrNull?.kind;
    bool counts(SourceKind k) => accounts.any((a) => a.kind == k) && (filter == null || k == filter);
    final people = s.people.where((c) => !c.archived).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final groups = s.counterparties.where((c) => c.group && !c.archived && counts(c.source!)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    Map<String, int> balanceOf(String id) =>
        filter == null ? partyBalance(ready, id) : partyBalance(ready, id, kind: filter);

    // Totals per currency over the accounts shown: what others owe you and what you owe, never netted.
    final owedToYou = <String, int>{}, youOwe = <String, int>{};
    for (final b in ready.balances) {
      if (b.counterpartyId == null || !counts(b.source)) continue;
      final into = b.amount > 0 ? owedToYou : youOwe;
      into[b.currency] = addExact(into[b.currency] ?? 0, b.amount.abs());
    }
    final currencies = {...owedToYou.keys, ...youOwe.keys}.toList()..sort();
    final hasLegacy = ready.legacy.items.isNotEmpty || ready.legacy.parties.isNotEmpty;
    final reviews = s.reviews.where((r) => r.state == ReviewState.open).length;

    // §18.3 I: what no person or group explains yet, one row per shared account; tap to assign it.
    final unaccounted = [
      for (final a in accounts)
        if (counts(a.kind) && ready.unaccounted(a.kind) != 0)
          OrbitListRow(
            key: ValueKey('unaccounted-${a.kind.code}'),
            leading: const CircleAvatar(radius: 20, child: Icon(Icons.help_outline, size: 20)),
            headline: 'Unaccounted',
            supporting: '${a.name} · tap to assign',
            trailing: BalanceTrailing(balances: {a.currency: ready.unaccounted(a.kind)}),
            chevron: true,
            onTap: () => peopleOpen(context, 'people/assign/${a.kind.code}'),
          ),
    ];

    final List<Widget> rows;
    if (_view == PeopleView.people) {
      rows = [
        ...unaccounted,
        for (final p in people)
          if (filter == null || balanceOf(p.id).isNotEmpty || s.groupsOf(p.id).any((g) => g.source == filter))
            OrbitListRow(
              leading: partyAvatar(context, p),
              headline: p.name,
              supporting: s.groupsOf(p.id).where((g) => !g.archived).map((g) => g.name).join(' · '),
              trailing: BalanceTrailing(balances: balanceOf(p.id)),
              chevron: true,
              onTap: () => peopleOpen(context, 'people/counterparty/${Uri.encodeComponent(p.id)}'),
            ),
      ];
    } else {
      rows = [
        for (final g in groups)
          OrbitListRow(
            leading: partyAvatar(context, g),
            headline: g.name,
            supporting: '${countOfPeople(s.membersOf(g.id).length)} · ${sharedName(ready, g.source)}',
            trailing: BalanceTrailing(balances: groupBalance(ready, g)),
            chevron: true,
            onTap: () => peopleOpen(context, 'people/counterparty/${Uri.encodeComponent(g.id)}'),
          ),
      ];
    }

    return sharedPage(
      route: 'people',
      title: 'People',
      actions: [
        OrbitHeaderAction(
          icon: Icons.person_add_alt_outlined,
          label: 'Add a person',
          onPressed: () => peopleOpen(context, 'people/new/person'),
        ),
        OrbitHeaderAction(
          icon: Icons.group_add_outlined,
          label: 'New group',
          onPressed: () => peopleOpen(context, 'people/new/group'),
        ),
        OrbitHeaderAction(
          icon: Icons.sync_alt,
          label: reviews > 0 ? 'Shared accounts ($reviews to review)' : 'Shared accounts',
          onPressed: () => peopleOpen(context, 'people/apps'),
        ),
        OrbitHeaderAction(
          icon: Icons.pie_chart_outline,
          label: 'Personal spending',
          onPressed: () => peopleOpen(context, 'personal-spending'),
        ),
        if (hasLegacy)
          OrbitHeaderAction(
            icon: Icons.history,
            label: 'Older records',
            onPressed: () => peopleOpen(context, 'people/older'),
          ),
      ],
      floatingAction: FloatingActionButton.extended(
        heroTag: 'people-record',
        onPressed: () => peopleOpen(context, 'people/record'),
        icon: const Icon(Icons.add),
        label: const Text('Record shared money'),
      ),
      body: ListView(
        key: const PageStorageKey('people'),
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          // §18.3 H: People needs a shared account first.
          if (accounts.isEmpty)
            EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Create a shared account first',
              message: 'Shared accounts (like Splitwise, Splitkaro or Borrow) hold the money you share with people.',
              actionLabel: 'Create a shared account',
              onAction: () => peopleOpen(context, newSharedAccountRoute),
            ),
          if (currencies.isNotEmpty)
            OrbitSection(
              children: [
                for (final c in currencies) ...[
                  if (owedToYou[c] case final v?) _TotalRow(label: 'Owed to you', amount: v, currency: c),
                  if (youOwe[c] case final v?) _TotalRow(label: 'You owe', amount: v, currency: c, owe: true),
                ],
              ],
            ),
          if (reviews > 0)
            OrbitSection(
              children: [
                OrbitListRow(
                  leading: const Icon(Icons.rate_review_outlined),
                  headline: 'Review Splitwise changes',
                  supporting: '$reviews waiting',
                  chevron: true,
                  onTap: () => peopleOpen(context, 'people/review'),
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: OrbitSegmentedControl<PeopleView>(
                    segments: const [
                      OrbitSegment(PeopleView.people, 'People'),
                      OrbitSegment(PeopleView.groups, 'Groups'),
                    ],
                    selected: _view,
                    onChanged: (v) => _set(() => _view = v),
                  ),
                ),
                if (accounts.length > 1) ...[
                  const SizedBox(width: OrbitSpacing.s),
                  // The filter never squeezes People | Groups below 48 dp segments (§18.13, text 1.3).
                  Flexible(
                    flex: 2,
                    child: PopupMenuButton<String>(
                      tooltip: 'Choose shared account',
                      initialValue: _app,
                      onSelected: (v) => _set(() => _app = v),
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'all', child: Text('All accounts')),
                        for (final a in accounts) PopupMenuItem(value: a.kind.code, child: Text(a.name)),
                      ],
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                filter == null ? 'All accounts' : sharedName(ready, filter),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (rows.isEmpty && accounts.isEmpty)
            const SizedBox.shrink()
          else if (rows.isEmpty)
            _view == PeopleView.people
                ? EmptyState(
                    icon: Icons.people_outline,
                    title: 'Track money you share with friends.',
                    actionLabel: 'Add a person',
                    onAction: () => peopleOpen(context, 'people/new/person'),
                  )
                : EmptyState(
                    icon: Icons.group_outlined,
                    title: 'Groups pre-select the people you split with.',
                    actionLabel: 'New group',
                    onAction: () => peopleOpen(context, 'people/new/group'),
                  )
          else
            OrbitSection(children: rows),
        ],
      ),
    );
  }
}

String countOfPeople(int n) => n == 1 ? '1 person' : '$n people';

class _TotalRow extends StatelessWidget {
  const _TotalRow({required this.label, required this.amount, required this.currency, this.owe = false});
  final String label, currency;
  final int amount;
  final bool owe;

  @override
  Widget build(BuildContext context) => OrbitListRow(
    headline: label,
    trailing: sharedMoney(
      context,
      amount,
      currency,
      tone: owe ? MoneyTextTone.expense : MoneyTextTone.income,
      size: MoneyTextSize.large,
    ),
  );
}
