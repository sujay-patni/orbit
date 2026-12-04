import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

enum _Mode { normal, showHide, delete, order }

class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  /// Overflow item and message that replace the old "Includes future entries" caption (§3.1).
  static const aboutTotals = 'About totals';
  static const totalsNote = 'Totals include future-dated entries.';
  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  OrbitRouteUiState? _ui;
  var _mode = _Mode.normal;
  final _collapsed = <String>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    final ui = _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _mode = _Mode.values[ui.read<int>('accounts.mode') ?? 0];
    _collapsed.addAll(ui.read<List<String>>('accounts.collapsed') ?? []);
  }

  void _setMode(_Mode mode) => setState(() {
    _mode = mode;
    _ui!.write('accounts.mode', mode.index);
  });

  void _collapse(String id) => setState(() {
    if (!_collapsed.remove(id)) _collapsed.add(id);
    _ui!.write('accounts.collapsed', _collapsed.toList());
  });

  Future<void> _pick(Account account) async {
    final store = LedgerScope.read(context);
    final nav = OrbitShell.of(context).nav;
    switch (_mode) {
      case _Mode.normal:
        unawaited(nav.push<void>('account/${Uri.encodeComponent(account.id)}'));
      case _Mode.showHide:
        final current = store.state.accountById[account.id];
        if (current != null && !current.deleted) {
          await store.saveAccount(current.copyWith(hidden: !current.hidden));
        }
      case _Mode.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('Delete ${account.name}?'),
            content: const Text(
              'It moves to Deleted accounts (More → Settings), where you can restore it. Its past transactions stay.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(
                  'Delete',
                  style: TextStyle(color: Theme.of(c).colorScheme.error),
                ),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
        final current = store.state.accountById[account.id];
        if (current != null && !current.deleted) {
          await store.saveAccount(current.copyWith(deleted: true));
        }
      case _Mode.order:
        break;
    }
  }

  Future<void> _move(Account account, int direction) async {
    final store = LedgerScope.read(context);
    final rows = store.state.liveAccounts.where((a) => a.groupId == account.groupId && !a.hidden).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final from = rows.indexWhere((a) => a.id == account.id);
    final to = from + direction;
    if (from < 0 || to < 0 || to >= rows.length) return;
    final firstOrder = rows.first.sortOrder;
    rows.insert(to, rows.removeAt(from));
    await store.saveAccounts([
      for (final (index, a) in rows.indexed) a.copyWith(sortOrder: firstOrder + index),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = LedgerScope.of(context).state;
    final nav = OrbitShell.of(context).nav;
    final help = OrbitShell.helpActionOf(context);
    final title = switch (_mode) {
      _Mode.normal => 'Accounts',
      _Mode.showHide => 'Show/Hide',
      _Mode.delete => 'Delete',
      _Mode.order => 'Modify Orders',
    };
    final shown = s.liveAccounts.where(
      (a) => _mode == _Mode.showHide || !a.hidden,
    );
    final groups = [
      for (final group in s.groups)
        if (shown.any((a) => a.groupId == group.id)) group,
    ];
    return PageFrame(
      route: 'accounts',
      onBack: _mode == _Mode.normal ? () => nav.openMoney('txs') : () => _setMode(_Mode.normal),
      child: Column(
        children: [
          OrbitTopBar(
            title: title,
            actions: [
              if (_mode == _Mode.normal) ...[
                IconButton(
                  tooltip: 'Total stats',
                  onPressed: () => nav.push<void>('totalstats'),
                  icon: const Icon(Icons.bar_chart_outlined),
                ),
                PopupMenuButton<String>(
                  tooltip: 'More',
                  onSelected: (value) {
                    if (value == 'Help') {
                      help?.onPressed?.call();
                      return;
                    }
                    if (value == 'Add') {
                      nav.push<void>('accountEdit/new');
                      return;
                    }
                    if (value == AccountsScreen.aboutTotals) {
                      OrbitShell.showMessage(context, AccountsScreen.totalsNote);
                      return;
                    }
                    _setMode(switch (value) {
                      'Show/Hide' => _Mode.showHide,
                      'Delete' => _Mode.delete,
                      _ => _Mode.order,
                    });
                  },
                  itemBuilder: (_) => [
                    for (final value in [
                      'Add',
                      'Show/Hide',
                      'Delete',
                      'Modify Orders',
                      AccountsScreen.aboutTotals,
                    ])
                      PopupMenuItem(value: value, child: Text(value)),
                    if (help != null) PopupMenuItem(value: 'Help', child: Text(help.label)),
                  ],
                ),
              ] else
                TextButton(
                  onPressed: () => _setMode(_Mode.normal),
                  child: const Text('Done'),
                ),
            ],
          ),
          Expanded(
            child: ListView(
              key: const PageStorageKey('money.accounts'),
              // Explicit: a null padding would add the status-bar inset again under the bar (§3.9).
              padding: EdgeInsets.zero,
              children: [
                // DESIGN-OVERHAUL §3.1: the screen's one summary card, then flat groups.
                _NetWorthCard(s: s),
                for (final group in groups) ...[
                  _GroupHeader(
                    s: s,
                    group: group,
                    accounts: shown.where((a) => a.groupId == group.id).toList(),
                    onTap: () => _collapse(group.id),
                  ),
                  if (!_collapsed.contains(group.id))
                    for (final (i, a)
                        in (shown.where((a) => a.groupId == group.id).toList()..sort(
                              (a, b) => a.sortOrder.compareTo(b.sortOrder),
                            ))
                            .indexed) ...[
                      if (i > 0) const _Hairline(),
                      _AccountRow(
                        key: ValueKey(a.id),
                        s: s,
                        account: a,
                        mode: _mode,
                        onTap: () => _pick(a),
                        onMove: (direction) => _move(a, direction),
                      ),
                    ],
                ],
                const SizedBox(height: OrbitSpacing.xxl),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Net worth, then Assets and Liabilities as a key–value table (DESIGN-OVERHAUL §3.1).
class _NetWorthCard extends StatelessWidget {
  const _NetWorthCard({required this.s});
  final LedgerView s;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final privacy = AmountPrivacy.of(context);
    Widget line(String label, int amount) => Padding(
      padding: const EdgeInsets.only(top: OrbitSpacing.s),
      child: Row(
        children: [
          Expanded(child: Text(label, style: OrbitText.dim(context, OrbitText.row))),
          const SizedBox(width: OrbitSpacing.m),
          Text(
            privacy.show(moneyAbs(amount, s.mainCurrency)),
            maxLines: 1,
            softWrap: false,
            style: OrbitText.on(context, OrbitText.amount),
          ),
        ],
      ),
    );
    return OrbitCard(
      key: const Key('accounts-summary'),
      margin: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.screenTop, OrbitSpacing.gutter, 0),
      padding: const EdgeInsets.all(OrbitSpacing.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Net worth', style: OrbitText.dim(context, OrbitText.label)),
          const SizedBox(height: OrbitSpacing.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              privacy.show(money(s.totals.net, s.mainCurrency)),
              key: const Key('accounts-net-worth'),
              maxLines: 1,
              style: OrbitText.displayFigure.copyWith(
                color: s.totals.net < 0 ? OrbitTokens.of(context).expense : scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: OrbitSpacing.s),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          line('Assets', s.totals.assets),
          line('Liabilities', s.totals.liabilities),
        ],
      ),
    );
  }
}

class _Hairline extends StatelessWidget {
  const _Hairline();
  @override
  Widget build(BuildContext context) => Divider(
    height: 1,
    thickness: 1,
    indent: OrbitSpacing.gutter,
    endIndent: OrbitSpacing.gutter,
    color: Theme.of(context).colorScheme.outlineVariant,
  );
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.s,
    required this.group,
    required this.accounts,
    required this.onTap,
  });
  final LedgerView s;
  final AccountGroup group;
  final List<Account> accounts;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final live = accounts.where((a) => !a.hidden);
    final total = live.fold(
      0,
      (n, a) => n + s.toMain(s.balances[a.id] ?? 0, a.id),
    );
    // A flat group label (DESIGN-OVERHAUL §3.1): 13 sp w600 label, the group total on the same line.
    return Padding(
      padding: const EdgeInsets.only(top: OrbitSpacing.sectionGap - OrbitSpacing.s),
      child: InkWell(
        key: ValueKey('group:${group.id}'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      group.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OrbitText.dim(context, OrbitText.label),
                    ),
                  ),
                ),
                const SizedBox(width: OrbitSpacing.m),
                Text(
                  AmountPrivacy.of(context).show(money(total, s.mainCurrency)),
                  maxLines: 1,
                  softWrap: false,
                  style: OrbitText.label.copyWith(
                    fontFeatures: OrbitText.amount.fontFeatures,
                    color: _balanceColor(context, total),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The second line of a card row: the due date and the billed amount, or this cycle's spending.
String? _cardSupporting(BuildContext context, CardStatus status, String currency) {
  final privacy = AmountPrivacy.of(context);
  if (status.payable > 0) {
    final due = status.dueDate;
    return 'Due ${due.day} ${_months[due.month - 1]} · payable ${privacy.show(moneyAbs(status.payable, currency))}';
  }
  if (status.outstanding > 0) return 'Unbilled ${privacy.show(moneyAbs(status.outstanding, currency))}';
  return null;
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    super.key,
    required this.s,
    required this.account,
    required this.mode,
    required this.onTap,
    required this.onMove,
  });
  final LedgerView s;
  final Account account;
  final _Mode mode;
  final VoidCallback onTap;
  final ValueChanged<int> onMove;
  @override
  Widget build(BuildContext context) {
    final a = account;
    final balance = s.balances[a.id] ?? 0;
    final scheme = Theme.of(context).colorScheme;
    final note = a.note?.trim();
    final supporting = a.isCard
        ? _cardSupporting(context, s.cardStatus(a), a.currency)
        : (note == null || note.isEmpty ? null : note);
    return InkWell(
      onTap: mode == _Mode.order ? null : onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: supporting == null ? OrbitDimensions.listRow : OrbitDimensions.listRowSupporting,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
          child: Row(
            children: [
              if (mode == _Mode.showHide || mode == _Mode.delete)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: OrbitSpacing.m),
                  child: Icon(
                    mode == _Mode.delete
                        ? Icons.delete_outline
                        : (a.hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    color: mode == _Mode.delete ? scheme.error : (a.hidden ? scheme.onSurfaceVariant : scheme.primary),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: a.hidden ? OrbitText.dim(context, OrbitText.row) : OrbitText.on(context, OrbitText.row),
                    ),
                    if (supporting != null)
                      Text(
                        supporting,
                        key: ValueKey('${a.id}:supporting'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrbitText.dim(context, OrbitText.rowSecondary),
                      ),
                  ],
                ),
              ),
              if (mode == _Mode.order) ...[
                IconButton(
                  tooltip: 'Move up',
                  onPressed: () => onMove(-1),
                  icon: const Icon(Icons.keyboard_arrow_up),
                ),
                IconButton(
                  tooltip: 'Move down',
                  onPressed: () => onMove(1),
                  icon: const Icon(Icons.keyboard_arrow_down),
                ),
              ] else ...[
                const SizedBox(width: OrbitSpacing.m),
                Text(
                  AmountPrivacy.of(context).show(money(balance, a.currency)),
                  maxLines: 1,
                  softWrap: false,
                  style: OrbitText.amount.copyWith(color: _balanceColor(context, balance)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Balances are neutral text; only a negative balance is red, and it always carries its sign (§2.1 rule 10).
Color _balanceColor(BuildContext context, int v) =>
    v < 0 ? OrbitTokens.of(context).expense : Theme.of(context).colorScheme.onSurface;
