import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_engine.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/features/goals/presentation/goal_editor_action.dart';
import 'package:orbit/features/goals/presentation/goals_forms.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Linked activity and card holds within the goal detail.
class GoalSpendingSection extends StatefulWidget {
  const GoalSpendingSection({super.key, required this.goal, required this.snapshot});
  final Goal goal;
  final GoalsSnapshot snapshot;

  @override
  State<GoalSpendingSection> createState() => _GoalSpendingSectionState();
}

class _GoalSpendingSectionState extends State<GoalSpendingSection> {
  bool busy = false;
  String? error;
  GoalsRepository get repository => GoalsRepository.of(LedgerScope.read(context).runtime);

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = goalError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> unlink(Goal goal, GoalLink link) async {
    final token = repository.generationToken;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Unlink this entry?'),
        content: const Text(
          'Reservations already used stay released. Money waiting for a card payment becomes an ordinary reservation again.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Unlink')),
        ],
      ),
    );
    if (ok == true) await run(() => repository.unlink(goal.id, goal.revision, link.id, token));
  }

  @override
  Widget build(BuildContext context) {
    final goal = widget.goal;
    final snapshot = widget.snapshot;
    return OrbitSection(
      title: 'Spending and links',
      padding: const EdgeInsets.all(16),
      dividers: false,
      children: _content(context, snapshot, goal),
    );
  }

  List<Widget> _content(BuildContext context, GoalsSnapshot snapshot, Goal goal) {
    final privacy = AmountPrivacy.of(context);
    String show(int v) => privacy.show(money(v, goal.currency));
    final links = snapshot.links.where((l) => l.goalId == goal.id && l.cycle == goal.cycle).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final holds = snapshot.links.where((l) => l.goalId == goal.id && l.holdMinor > 0).toList();
    final suggestions = GoalLinkEngine.suggestions(snapshot, goal, LocalDate.today(), limit: 5);
    String accountName(String? id) =>
        snapshot.accounts.where((a) => a.id == id).firstOrNull?.name ?? 'Unavailable account';
    Tx? entry(String id) => snapshot.entries.where((t) => t.id == id).firstOrNull;
    return [
      if (error != null)
        Text(
          error!,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error),
        ),
      if (!goal.archived)
        OrbitButton.secondary(
          label: goal.kind == Goal.emergency ? 'Add a withdrawal' : 'Add a purchase',
          onPressed: busy
              ? null
              : () => unawaited(OrbitShell.of(context).nav.push<void>('goal/${Uri.encodeComponent(goal.id)}/link')),
        ),
      if (holds.isNotEmpty) ...[
        Text('Waiting for card payment', style: OrbitText.on(context, OrbitText.section)),
        for (final h in holds)
          _Row(
            title: entry(h.txId)?.note.isNotEmpty == true ? entry(h.txId)!.note : 'Card purchase',
            subtitle: GoalLinkEngine.repaymentRecorded(snapshot, h)
                ? 'Card payment recorded — release ${show(h.holdMinor)} held in ${accountName(h.holdAccountId)}?'
                : '${show(h.holdMinor)} held in ${accountName(h.holdAccountId)}',
            action: TextButton(
              onPressed: busy
                  ? null
                  : () {
                      final token = repository.generationToken;
                      run(() => repository.releaseHold(goal.id, goal.revision, h.id, token));
                    },
              child: const Text('Release'),
            ),
          ),
      ],
      Text(
        goal.kind == Goal.emergency ? 'Withdrawals this cycle' : 'Linked this cycle',
        style: OrbitText.on(context, OrbitText.section),
      ),
      if (links.isEmpty) const Text('Nothing linked yet. Link a purchase from the goal or from the entry.'),
      for (final l in links)
        _Row(
          title: entry(l.txId) == null
              ? 'Entry not found'
              : '${LocalDate.fromEpochMs(entry(l.txId)!.date)} · ${entry(l.txId)!.note.isEmpty ? 'Entry' : entry(l.txId)!.note}',
          subtitle: '${_roleLabel(l.role)} · ${show(l.amountMinor)}',
          action: TextButton(onPressed: busy ? null : () => unlink(goal, l), child: const Text('Unlink')),
        ),
      if (suggestions.isNotEmpty) ...[
        Text('Possible purchases', style: OrbitText.on(context, OrbitText.section)),
        for (final t in suggestions)
          _Row(
            title: '${LocalDate.fromEpochMs(t.date)} · ${t.note.isEmpty ? 'Entry' : t.note}',
            subtitle: show(GoalLinkEngine.linkable(snapshot, t)),
            action: TextButton(
              onPressed: busy
                  ? null
                  : () => OrbitShell.of(context).nav.push<void>(
                      Uri(
                        path: 'goal/${goal.id}/link',
                        queryParameters: {'tx': t.id},
                      ).toString(),
                    ),
              child: const Text('Link'),
            ),
          ),
      ],
    ];
  }
}

String _roleLabel(String role) => switch (role) {
  GoalLink.refund => 'Refund',
  GoalLink.withdrawal => 'Withdrawal',
  _ => 'Purchase',
};

class _Row extends StatelessWidget {
  const _Row({required this.title, required this.subtitle, required this.action});
  final String title, subtitle;
  final Widget action;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: OrbitText.on(context, OrbitText.row)),
            Text(subtitle, style: OrbitText.dim(context, OrbitText.rowSecondary)),
          ],
        ),
      ),
      action,
    ],
  );
}

/// F6 (0.5): link (part of) a saved entry to a goal. Opened from a goal (`goal/{id}/link`, pick the entry) or
/// from the entry editor's "Link to goal" action (`goalLink?tx={tx}`, pick the goal). D2 default or chosen sources.
class GoalLinkScreen extends StatefulWidget {
  const GoalLinkScreen({super.key, this.goalId, this.txId});
  final String? goalId, txId;
  @override
  State<GoalLinkScreen> createState() => _GoalLinkScreenState();
}

class _GoalLinkScreenState extends State<GoalLinkScreen> {
  OrbitRouteUiState? saved;
  String? goalId, txId;
  final amount = TextEditingController();
  bool rereserve = false, busy = false;
  bool initialized = false, manual = false, manualInitialized = false;
  final sourceAmounts = <String, String>{};
  String? holdAccountId, paymentKind;
  String holdAmount = '';
  String? error, token;
  int? revision;
  GoalsRepository get repository => GoalsRepository.of(LedgerScope.read(context).runtime);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (saved != null) return;
    saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    goalId = widget.goalId ?? saved!.read<String>('goal');
    txId = widget.txId ?? saved!.read<String>('tx');
    amount.text = saved!.read<String>('amount') ?? '';
    rereserve = saved!.read<bool>('rereserve') ?? false;
    initialized = saved!.read<bool>('initialized') ?? false;
    manual = saved!.read<bool>('manual') ?? false;
    manualInitialized = saved!.read<bool>('manual-initialized') ?? false;
    sourceAmounts.addAll(
      saved!.read<Map<String, String>>('sources') ?? const {},
    );
    holdAccountId = saved!.read<String>('hold-account');
    holdAmount = saved!.read<String>('hold-amount') ?? '';
    paymentKind = saved!.read<String>('payment-kind');
    token = saved!.read<String>('generation');
    revision = saved!.read<int>('revision');
    amount.addListener(_remember);
  }

  void _remember() {
    saved!.write('goal', goalId);
    saved!.write('tx', txId);
    saved!.write('amount', amount.text);
    saved!.write('rereserve', rereserve);
    saved!.write('initialized', initialized);
    saved!.write('manual', manual);
    saved!.write('manual-initialized', manualInitialized);
    saved!.write('sources', Map<String, String>.from(sourceAmounts));
    saved!.write('hold-account', holdAccountId);
    saved!.write('hold-amount', holdAmount);
    saved!.write('payment-kind', paymentKind);
    saved!.write('generation', token);
    saved!.write('revision', revision);
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  void _choose({String? goal, String? tx, required GoalsSnapshot snapshot}) => setState(() {
    goalId = goal ?? goalId;
    txId = tx ?? txId;
    error = null;
    token = null;
    revision = null;
    initialized = manual = manualInitialized = rereserve = false;
    sourceAmounts.clear();
    holdAccountId = paymentKind = null;
    holdAmount = '';
    final t = snapshot.entries.where((e) => e.id == txId).firstOrNull;
    if (t != null && goalId != null) {
      amount.text = GoalEngine.input(GoalLinkEngine.linkable(snapshot, t));
    }
    _remember();
  });

  String _paymentKind(GoalsSnapshot snapshot, Tx tx) => GoalLinkEngine.isRefund(tx)
      ? 'refund'
      : snapshot.accounts.where((a) => a.id == tx.accountId).firstOrNull?.isCard == true
      ? 'card'
      : 'purchase';

  void _mode(bool chosen, GoalsSnapshot snapshot, Goal goal, Tx tx) => setState(() {
    manual = chosen;
    if (chosen && !manualInitialized) {
      final plan = GoalLinkEngine.defaultPlan(
        snapshot,
        goal,
        tx,
        GoalEngine.parseAmount(amount.text) ?? 0,
      );
      sourceAmounts.addAll({
        for (final e in plan.sources.entries) e.key: GoalEngine.input(e.value),
      });
      holdAccountId = plan.holdAccountId;
      holdAmount = GoalEngine.input(plan.hold);
      manualInitialized = true;
    }
    error = null;
    _remember();
  });

  int _sourceAmount(String text) {
    if (text.trim().isEmpty) return 0;
    final value = GoalEngine.parseAmount(text, allowZero: true);
    if (value == null) {
      throw const FormatException(
        'Use reservation amounts of zero or more, with at most two decimal places.',
      );
    }
    return value;
  }

  LinkPlan _plan(GoalsSnapshot snapshot, Goal goal, Tx tx, int value) {
    final role = GoalLinkEngine.roleFor(goal, tx);
    if (role == GoalLink.refund) {
      return LinkPlan(
        role: role,
        amount: value,
        rereserve: rereserve ? value : 0,
      );
    }
    if (!manual) return GoalLinkEngine.defaultPlan(snapshot, goal, tx, value);
    final card = paymentKind == 'card';
    final sources = card
        ? <String, int>{}
        : {
            for (final e in sourceAmounts.entries)
              if (_sourceAmount(e.value) > 0) e.key: _sourceAmount(e.value),
          };
    final hold = card ? _sourceAmount(holdAmount) : 0;
    return LinkPlan(
      role: role,
      amount: value,
      sources: sources,
      holdAccountId: hold > 0 ? holdAccountId : null,
      hold: hold,
    );
  }

  Future<void> _save(Goal goal, Tx tx, LinkPlan plan) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final linkId = await repository.link(goal.id, revision!, tx.id, plan, token!);
      if (!mounted) return;
      final offers = goalTransferOffers(linkId, plan.role, plan.sources, tx);
      final offer = offers.isEmpty ? null : await _offerTransfer(offers, goal.currency);
      if (!mounted) return;
      final nav = OrbitShell.of(context).nav;
      Navigator.of(context).pop();
      // Only opens the normal editor, prefilled; the owner saves the transfer themselves (or not).
      if (offer != null) unawaited(nav.newTx<void>(preset: offer.preset));
    } catch (e) {
      if (mounted) setState(() => error = goalError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// PLAN rev 3 "Paid from a different bank". The dialog sits outside [AmountEditorReveal], so amounts follow
  /// the app's hide-amounts setting. Returns the chosen transfer, or null for "Not now".
  Future<GoalTransferOffer?> _offerTransfer(List<GoalTransferOffer> offers, String currency) {
    final accounts = repository.state.value.accounts;
    String name(String id) => accounts.where((a) => a.id == id).firstOrNull?.name ?? 'Unavailable account';
    return showDialog<GoalTransferOffer>(
      context: context,
      builder: (dialog) {
        final privacy = AmountPrivacy.of(dialog);
        String line(GoalTransferOffer o) =>
            '${name(o.fromAccountId)} → ${name(o.toAccountId)} for ${privacy.show(money(o.amountMinor, currency))}';
        final single = offers.length == 1;
        return AlertDialog(
          title: Text(single ? 'Record a transfer ${line(offers.single)}?' : 'Record a transfer?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'The reserved money was in another account. This only opens the entry form, filled in; nothing '
                'is saved unless you save it.',
              ),
              if (!single)
                for (final o in offers)
                  TextButton(onPressed: () => Navigator.pop(dialog, o), child: Text('Record ${line(o)}')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Not now')),
            if (single)
              TextButton(onPressed: () => Navigator.pop(dialog, offers.single), child: const Text('Record transfer')),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<GoalsSnapshot>(
    valueListenable: repository.state,
    builder: (context, snapshot, _) => ValueListenableBuilder<bool>(
      valueListenable: repository.ready,
      builder: (context, ready, _) => PageFrame(
        route: widget.txId != null ? 'goalLink' : 'goal/${widget.goalId}/link',
        child: Column(
          children: [
            const OrbitTopBar(title: 'Link to goal', back: true),
            Expanded(
              child: ListView(
                key: const PageStorageKey('goal-link'),
                padding: const EdgeInsets.all(16),
                children: [
                  ..._content(
                    context,
                    snapshot,
                    ready,
                  ).expand((w) => [w, const SizedBox(height: 12)]),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _sourceFields(
    GoalsSnapshot snapshot,
    Goal goal,
    String Function(int, String) show,
  ) {
    final eligible = {
      for (final a in snapshot.allocations.where((a) => a.goalId == goal.id))
        if (GoalLinkEngine.reservationEligible(snapshot, goal, a.accountId)) a.accountId,
    };
    String name(String id) => snapshot.accounts.where((a) => a.id == id).firstOrNull?.name ?? 'Unavailable account';
    String available(String id) => 'Available: ${show(GoalLinkEngine.available(snapshot, goal.id, id), goal.currency)}';
    Widget field(String id) => TextFormField(
      key: ValueKey('goal-source-$id'),
      initialValue: sourceAmounts[id] ?? '',
      enabled: !busy,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: 'Use reservation in ${name(id)} (${goal.currency})',
        helperText: available(id),
        border: const OutlineInputBorder(),
      ),
      onChanged: (v) => setState(() {
        sourceAmounts[id] = v;
        _remember();
      }),
    );
    if (paymentKind != 'card') {
      final ids = {...eligible, ...sourceAmounts.keys}.toList()..sort();
      return [
        Text(
          'Choose how much to release from each reservation. Leave zero to keep it reserved.',
          style: OrbitText.dim(context, OrbitText.rowSecondary),
        ),
        if (ids.isEmpty)
          const Text(
            'No eligible reservations. The spending can still be linked without a reservation.',
          ),
        for (final id in ids) field(id),
      ];
    }
    final ids = {...eligible, ?holdAccountId}.toList()..sort();
    return [
      Text(
        'Choose one reservation to keep for the card payment. It is released only when you choose Release.',
        style: OrbitText.dim(context, OrbitText.rowSecondary),
      ),
      DropdownButtonFormField<String>(
        key: ValueKey('goal-hold-account-$holdAccountId'),
        initialValue: holdAccountId,
        decoration: const InputDecoration(
          labelText: 'Hold reservation in',
          border: OutlineInputBorder(),
        ),
        items: [
          for (final id in ids)
            DropdownMenuItem(
              value: id,
              child: Text('${name(id)} · ${available(id)}'),
            ),
        ],
        onChanged: busy
            ? null
            : (v) => setState(() {
                holdAccountId = v;
                _remember();
              }),
        isExpanded: true,
      ),
      TextFormField(
        key: const ValueKey('goal-hold-amount'),
        initialValue: holdAmount,
        enabled: !busy,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Keep for card payment (${goal.currency})',
          border: const OutlineInputBorder(),
        ),
        onChanged: (v) => setState(() {
          holdAmount = v;
          _remember();
        }),
      ),
    ];
  }

  List<Widget> _content(
    BuildContext context,
    GoalsSnapshot snapshot,
    bool ready,
  ) {
    if (!snapshot.loaded || !ready) {
      return [const Text('Loading goals and current balances…')];
    }
    final privacy = AmountPrivacy.of(context);
    final today = LocalDate.today();
    final goal = snapshot.goals.where((g) => g.id == goalId).firstOrNull;
    final tx = snapshot.entries.where((t) => t.id == txId).firstOrNull;
    String show(int v, String currency) => privacy.show(money(v, currency));
    final errorText = [
      if (error != null)
        Text(
          error!,
          style: OrbitText.row.copyWith(
            color: Theme.of(context).colorScheme.error,
          ),
        ),
    ];
    if (txId != null && tx == null) {
      return [const Text('This entry is no longer available.')];
    }
    if (goalId != null && goal == null) {
      return [const Text('This goal is no longer available.')];
    }
    if (goal == null) {
      final goals = snapshot.goals
          .where(
            (g) => !g.archived && GoalLinkEngine.linkableIssue(snapshot, g, tx!, today) == null,
          )
          .toList();
      return [
        Text(
          'Choose the goal this entry was for.',
          style: OrbitText.on(context, OrbitText.section),
        ),
        if (goals.isEmpty)
          Text(
            snapshot.goals.any((g) => !g.archived)
                ? 'No open goal can take this entry. Only saved, already-dated expenses and refunds in a goal’s currency can be linked.'
                : 'No open goals yet. Create one in Goals first.',
          ),
        for (final g in goals)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(g.name, style: OrbitText.on(context, OrbitText.row)),
            subtitle: Text(
              'Reserved ${show(GoalLinkEngine.progress(snapshot, g).reserved, g.currency)}',
              style: OrbitText.dim(context, OrbitText.rowSecondary),
            ),
            onTap: () => _choose(goal: g.id, snapshot: snapshot),
          ),
      ];
    }
    if (tx == null) {
      final entries = [
        ...GoalLinkEngine.candidates(snapshot, goal, today),
        ...GoalLinkEngine.candidates(snapshot, goal, today, refunds: true),
      ]..sort((a, b) => b.date.compareTo(a.date));
      return [
        Text(
          'Choose the entry paid for ${goal.name}.',
          style: OrbitText.on(context, OrbitText.section),
        ),
        if (entries.isEmpty) Text('No expenses or refunds in ${goal.currency} can be linked yet.'),
        for (final t in entries.take(50))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              '${LocalDate.fromEpochMs(t.date)} · ${t.note.isEmpty ? 'Entry' : t.note}',
              style: OrbitText.on(context, OrbitText.row),
            ),
            subtitle: Text(
              '${GoalLinkEngine.isRefund(t) ? 'Refund' : 'Expense'} · ${show(GoalLinkEngine.linkable(snapshot, t), goal.currency)}',
              style: OrbitText.dim(context, OrbitText.rowSecondary),
            ),
            onTap: () => _choose(tx: t.id, snapshot: snapshot),
          ),
      ];
    }
    final issue = GoalLinkEngine.linkableIssue(snapshot, goal, tx, today);
    if (issue != null && !busy) return [Text(issue), ...errorText];
    if (!initialized) {
      token = repository.generationToken;
      revision = goal.revision;
      paymentKind = _paymentKind(snapshot, tx);
      if (amount.text.isEmpty) {
        amount.text = GoalEngine.input(GoalLinkEngine.linkable(snapshot, tx));
      }
      initialized = true;
      _remember();
    }
    final value = GoalEngine.parseAmount(amount.text);
    LinkPlan? plan;
    String? validation;
    try {
      if (token != repository.generationToken) {
        throw const FormatException(
          'The dataset changed. Reopen this goal before saving.',
        );
      }
      if (revision != goal.revision) {
        throw const FormatException(
          'This goal changed. Reopen it before saving.',
        );
      }
      if (paymentKind != _paymentKind(snapshot, tx)) {
        throw const FormatException(
          'This entry changed. Reopen it before linking.',
        );
      }
      if (value == null) {
        throw const FormatException(
          'Use a positive amount with at most two decimal places.',
        );
      }
      final chosen = _plan(snapshot, goal, tx, value);
      GoalLinkEngine.validateLink(snapshot, goal, tx, chosen, today);
      plan = chosen;
    } catch (e) {
      validation = goalError(e);
    }
    String name(String? id) => snapshot.accounts.where((a) => a.id == id).firstOrNull?.name ?? 'Unavailable account';
    final released = plan == null ? 0 : GoalEngine.sum(plan.sources.values);
    return [
      Text(
        '${goal.name} · ${LocalDate.fromEpochMs(tx.date)} · ${tx.note.isEmpty ? 'Entry' : tx.note}',
        style: OrbitText.on(context, OrbitText.section),
      ),
      Text(
        'Can link up to ${show(GoalLinkEngine.linkable(snapshot, tx), goal.currency)}',
        style: OrbitText.dim(context, OrbitText.rowSecondary),
      ),
      TextField(
        controller: amount,
        enabled: !busy,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Amount to link (${goal.currency})',
          border: const OutlineInputBorder(),
        ),
      ),
      if (paymentKind != 'refund') ...[
        Text('Reservation sources', style: OrbitText.on(context, OrbitText.section)),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Default')),
            ButtonSegment(value: true, label: Text('Choose reservations')),
          ],
          selected: {manual},
          onSelectionChanged: busy ? null : (v) => _mode(v.single, snapshot, goal, tx),
        ),
        if (manual) ..._sourceFields(snapshot, goal, show),
      ],
      if (paymentKind == 'refund')
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: rereserve,
          onChanged: busy
              ? null
              : (v) => setState(() {
                  rereserve = v ?? false;
                  _remember();
                }),
          title: Text(
            'Reserve it again in ${name(tx.accountId)}',
            style: OrbitText.on(context, OrbitText.row),
          ),
        ),
      if (plan != null) ...[
        for (final e in plan.sources.entries)
          Text(
            'Releases ${show(e.value, goal.currency)} reserved in ${name(e.key)}',
            style: OrbitText.on(context, OrbitText.row),
          ),
        if (plan.hold > 0)
          Text(
            'Keeps ${show(plan.hold, goal.currency)} in ${name(plan.holdAccountId)} as waiting for card payment',
            style: OrbitText.on(context, OrbitText.row),
          ),
        if (plan.role != GoalLink.refund && plan.amount > released + plan.hold)
          Text(
            '${show(plan.amount - released - plan.hold, goal.currency)} is not covered by a reservation; it still counts as spent.',
            style: OrbitText.dim(context, OrbitText.rowSecondary),
          ),
        Text(
          'No money entry changes. Only the goal’s figures change.',
          style: OrbitText.dim(context, OrbitText.caption),
        ),
      ],
      if (validation != null)
        Text(
          validation,
          style: OrbitText.row.copyWith(
            color: Theme.of(context).colorScheme.error,
          ),
        ),
      ...errorText,
      FilledButton(
        onPressed: busy || plan == null ? null : () => _save(goal, tx, plan!),
        child: Text(busy ? 'Linking…' : 'Link'),
      ),
    ];
  }
}
