import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart' show RefusedNotice;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/people_home_screen.dart' show countOfPeople;
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/shared_bill_screen.dart';
import 'package:orbit/features/shared_money/presentation/shared_money_ui.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// A person or a group (0.6 F4 PLAN §6.1, §6.4, §18.3 J): a person's balance per shared account plus the total, a
/// group's own balance, Settle up (primary when a balance exists) and Split a bill, then their bills as rows. Edit
/// and Archive live in the header menu, never inline.
class PersonScreen extends StatefulWidget {
  const PersonScreen({super.key, required this.id});
  final String id;

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  bool _busy = false;
  String? _error;

  String get _route => 'people/counterparty/${widget.id}';

  Future<void> _archive(SourcesUiReady ready, Counterparty c) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final message = await SharedMoneyActions.archive(
      LedgerScope.read(context),
      ready.generation,
      c.id,
      archived: !c.archived,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
    if (message == null) OrbitShell.showMessage(context, c.archived ? 'Restored ${c.name}' : 'Archived ${c.name}');
  }

  Future<void> _addToGroups(SourcesUiReady ready, Counterparty person) async {
    final available = [
      for (final group in ready.snapshot.counterparties)
        if (group.group &&
            !group.archived &&
            group.source!.manual &&
            !ready.snapshot.members.any((m) => m.groupId == group.id && m.counterpartyId == person.id))
          group,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final picked = <String>{};
    var query = '';
    final choice = await showModalBottomSheet<({bool create, Set<String> groups})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => FractionallySizedBox(
          heightFactor: .8,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Add to group', style: Theme.of(context).textTheme.titleLarge),
                if (available.isNotEmpty)
                  TextField(
                    decoration: const InputDecoration(labelText: 'Find a group'),
                    onChanged: (value) => refresh(() => query = value.trim().toLowerCase()),
                  ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final group in available)
                        if (group.name.toLowerCase().contains(query))
                          CheckboxListTile(
                            title: Text(group.name),
                            value: picked.contains(group.id),
                            onChanged: (value) =>
                                refresh(() => value == true ? picked.add(group.id) : picked.remove(group.id)),
                          ),
                    ],
                  ),
                ),
                if (manualAccounts(ready).isNotEmpty)
                  TextButton(
                    onPressed: () => Navigator.pop(context, (create: true, groups: <String>{})),
                    child: const Text('Create group'),
                  ),
                FilledButton(
                  onPressed: picked.isEmpty ? null : () => Navigator.pop(context, (create: false, groups: picked)),
                  child: const Text('Add to selected groups'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice.create) {
      peopleOpen(
        context,
        Uri(
          path: 'people/new/group',
          queryParameters: {'member': person.id},
        ).toString(),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final error = await SharedMoneyActions.addToGroups(
        LedgerScope.read(context),
        ready.generation,
        ready.token,
        person.id,
        choice.groups,
      );
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PeopleSourcesBody(
    fallbackRoute: _route,
    fallbackTitle: 'Person',
    builder: (context, ready) {
      final s = ready.snapshot;
      final c = s.counterparty(widget.id);
      if (c == null) {
        return sharedPage(
          route: _route,
          title: 'Person',
          body: const ErrorState(message: 'This person is no longer available.'),
        );
      }
      final balances = partyBalance(ready, c.id);
      // §18.3 J: one line per shared account (never netted), then the total per currency.
      final perAccount = [
        for (final b in balancesById(ready)[c.id] ?? const <CounterpartyBalance>[])
          if (b.amount != 0) b,
      ]..sort((a, b) => sharedName(ready, a.source).compareTo(sharedName(ready, b.source)));
      final members = c.group ? s.membersOf(c.id) : const <Counterparty>[];
      final groups = [
        for (final group in s.counterparties)
          if (group.group && s.members.any((member) => member.groupId == group.id && member.counterpartyId == c.id))
            group,
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final bills = billsOf(s, c);
      final canEdit = SharedMoneyActions.editable(c) && !c.archived;
      // People are used with every shared account you record in by hand; a group with its own account.
      final canAct = !c.archived && (c.group ? c.source!.manual : manualAccounts(ready).isNotEmpty);
      final hasBalance = balances.isNotEmpty;
      final key = c.group ? 'group' : 'person';
      final splitRoute = 'people/record?$key=${Uri.encodeQueryComponent(c.id)}';
      void openSettle() => peopleOpen(context, 'people/record?mode=settle&$key=${Uri.encodeQueryComponent(c.id)}');
      void openSplit() => peopleOpen(context, splitRoute);
      // One primary action: Settle up when a balance exists, otherwise Split a bill.
      final buttons = <Widget>[
        hasBalance
            ? OrbitButton.primary(label: 'Settle up', onPressed: _busy ? null : openSettle)
            : OrbitButton.secondary(label: 'Settle up', onPressed: _busy ? null : openSettle),
        hasBalance
            ? OrbitButton.secondary(label: 'Split a bill', onPressed: _busy ? null : openSplit)
            : OrbitButton.primary(label: 'Split a bill', onPressed: _busy ? null : openSplit),
      ];

      return sharedPage(
        route: _route,
        title: c.name,
        actions: [
          if (canEdit)
            OrbitHeaderAction(
              icon: Icons.edit_outlined,
              label: 'Edit',
              onPressed: _busy ? null : () => peopleOpen(context, 'people/edit/${Uri.encodeComponent(c.id)}'),
            ),
          if (SharedMoneyActions.editable(c))
            OrbitHeaderAction(
              icon: c.archived ? Icons.unarchive_outlined : Icons.archive_outlined,
              label: c.archived ? 'Restore' : 'Archive',
              onPressed: _busy ? null : () => _archive(ready, c),
            ),
        ],
        body: ListView(
          children: [
            OrbitSection(
              children: [
                OrbitListRow(
                  leading: partyAvatar(context, c),
                  headline: c.group ? '${countOfPeople(members.length)} · ${sharedName(ready, c.source)}' : 'Total',
                  supporting: c.archived ? 'Archived' : null,
                  trailing: BalanceTrailing(balances: balances),
                ),
              ],
            ),
            if (!c.group && perAccount.isNotEmpty)
              OrbitSection(
                title: 'By shared account',
                children: [
                  for (final b in perAccount)
                    OrbitListRow(
                      key: ValueKey('balance-${b.source.code}-${b.currency}'),
                      headline: sharedName(ready, b.source),
                      trailing: BalanceTrailing(balances: {b.currency: b.amount}),
                    ),
                ],
              ),
            if (canAct)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
                child: Wrap(spacing: OrbitSpacing.s, runSpacing: OrbitSpacing.s, children: buttons),
              ),
            if (c.group && c.source == SourceKind.splitwise)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
                child: Text('Splitwise bills come from Sync.'),
              ),
            if (c.group)
              OrbitSection(
                title: 'Members',
                children: [
                  if (members.isEmpty) const OrbitListRow(headline: 'No members yet'),
                  for (final m in members)
                    OrbitListRow(
                      leading: partyAvatar(context, m),
                      headline: m.name,
                      chevron: true,
                      onTap: () => peopleOpen(context, 'people/counterparty/${Uri.encodeComponent(m.id)}'),
                    ),
                ],
              ),
            if (!c.group)
              OrbitSection(
                title: 'Groups',
                children: [
                  if (groups.isEmpty) const OrbitListRow(headline: 'No groups yet'),
                  for (final group in groups)
                    OrbitListRow(
                      headline: group.name,
                      supporting: group.archived ? 'Archived' : null,
                      chevron: true,
                      onTap: () => peopleOpen(context, 'people/counterparty/${Uri.encodeComponent(group.id)}'),
                    ),
                  if (canAct &&
                      (manualAccounts(ready).isNotEmpty ||
                          s.counterparties.any((g) => g.group && !g.archived && g.source!.manual)))
                    OrbitListRow(
                      headline: 'Add to group',
                      leading: const Icon(Icons.group_add_outlined),
                      onTap: _busy ? null : () => _addToGroups(ready, c),
                    ),
                ],
              ),
            OrbitSection(
              title: 'Bills and payments',
              children: [
                if (bills.isEmpty) const OrbitListRow(headline: 'Nothing recorded yet'),
                for (final b in bills)
                  OrbitListRow(
                    headline: b.title.isEmpty ? 'Shared record' : b.title,
                    supporting: '${LocalDate.ofEpochDay(b.date)}${b.deleted ? ' · deleted' : ''}',
                    trailing: switch (c.group ? null : billEffectOn(s, b, c.id)) {
                      final effect? when effect != 0 => BalanceTrailing(balances: {b.currency: effect}),
                      _ => sharedMoney(context, b.total, b.currency),
                    },
                    chevron: true,
                    onTap: () => peopleOpen(context, 'people?item=${Uri.encodeQueryComponent(b.id)}'),
                  ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(OrbitSpacing.gutter),
                child: RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
              ),
          ],
        ),
      );
    },
  );
}
