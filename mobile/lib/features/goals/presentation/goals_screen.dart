import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/money_text.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/inputs/orbit_segmented_control.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_engine.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/features/goals/presentation/goal_link_screens.dart';
import 'package:orbit/features/goals/presentation/goals_forms.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show GroupKind;
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:orbit/shared/prerequisites/prereq_rules.dart';
import 'package:orbit/shared/prerequisites/prereq_widgets.dart';

/// Goal list, detail, edit, funding, and lifecycle actions.
class GoalsScreen extends StatefulWidget {
  const GoalsScreen({super.key, this.goalId});
  final String? goalId;
  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  OrbitRouteUiState? saved;
  String mode = 'list', selected = '';
  bool archived = false, busy = false;
  int historyLimit = 30;
  String? error;
  GoalsRepository get repository => GoalsRepository.of(LedgerScope.read(context).runtime);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (saved != null) return;
    saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    mode = saved!.read<String>('mode') ?? (widget.goalId == null ? 'list' : 'detail');
    selected = saved!.read<String>('selected') ?? widget.goalId ?? '';
    archived = saved!.read<bool>('archived') ?? false;
    historyLimit = saved!.read<int>('historyLimit') ?? 30;
  }

  void remember() {
    saved!.write('mode', mode);
    saved!.write('selected', selected);
    saved!.write('archived', archived);
    saved!.write('historyLimit', historyLimit);
  }

  void go(String destination, {String? id}) => setState(() {
    if (id != null && id != selected) historyLimit = 30;
    selected = id ?? selected;
    mode = destination;
    error = null;
    saved!.remove('goal-form');
    saved!.remove('goal-allocation');
    remember();
  });

  void back() {
    if (busy) return;
    if (const {'edit', 'funding', 'renew'}.contains(mode) && selected.isNotEmpty) {
      go('detail');
    } else {
      go('list', id: '');
    }
  }

  Future<void> run(Future<void> Function() action, {VoidCallback? done}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      if (mounted) done?.call();
    } catch (e) {
      if (mounted) setState(() => error = goalError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> confirm(Goal goal) async {
    final action = goal.archived ? 'reopen' : 'archive';
    final token = repository.generationToken;
    var waiting = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialog) => StatefulBuilder(
        builder: (_, update) => PopScope(
          canPop: !waiting,
          child: AlertDialog(
            title: Text(
              action == 'archive' ? 'Archive this goal?' : 'Reopen this goal?',
            ),
            content: Text(
              action == 'archive'
                  ? 'All reservations will be released. The goal and its history stay available.'
                  : 'The goal will reopen with no money reserved. Review its target and dates before reserving again.',
            ),
            actions: [
              TextButton(
                onPressed: waiting ? null : () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: waiting
                    ? null
                    : () async {
                        update(() => waiting = true);
                        await run(
                          () => repository.lifecycle(
                            goal.id,
                            goal.revision,
                            action,
                            token,
                          ),
                          done: () => Navigator.pop(dialog),
                        );
                        if (dialog.mounted) update(() => waiting = false);
                      },
                child: const Text('Confirm'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Planned goals: release any leftover (shown first), archive, and summarise the cycle.
  Future<void> complete(Goal goal, GoalsSnapshot snapshot) async {
    final token = repository.generationToken;
    final p = GoalLinkEngine.progress(snapshot, goal);
    final leftover = GoalEngine.sum(
      snapshot.allocations.where((a) => a.goalId == goal.id).map((a) => a.amountMinor),
    );
    final show = AmountPrivacy.of(context).show;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Complete this goal?'),
        content: Text(
          [
            'Set aside ${show(money(addExact(p.spent, leftover), goal.currency))}',
            'Spent ${show(money(p.spent, goal.currency))}',
            leftover > 0 ? 'Released now ${show(money(leftover, goal.currency))}' : 'Nothing left to release',
            'The goal is archived with its history; linked entries stay as they are.',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Complete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await run(
        () => repository.lifecycle(goal.id, goal.revision, 'complete', token),
      );
    }
  }

  Widget amount(BuildContext context, String label, int value, String currency) => OrbitListRow(
    headline: label,
    trailing: goalMoney(context, value, currency),
  );

  Widget progressBar(GoalProgress progress) => LinearProgressIndicator(
    value: progress.fraction,
    semanticsLabel: 'Goal progress',
    semanticsValue: '${(progress.fraction * 100).round()}%',
    borderRadius: BorderRadius.circular(4),
  );

  Widget progressCard(BuildContext context, Goal goal, GoalsSnapshot snapshot) {
    final p = GoalLinkEngine.progress(snapshot, goal);
    final hidden = AmountPrivacy.of(context).hidden;
    final contribution = GoalLinkEngine.contribution(snapshot, goal, LocalDate.today());
    return OrbitSection(
      title: 'Progress',
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!hidden) ...[
                Text('${(p.fraction * 100).round()}%', style: Theme.of(context).textTheme.titleLarge),
                progressBar(p),
              ],
              if (p.shortAccounts.isNotEmpty)
                Text('Reservations need review.', style: Theme.of(context).textTheme.bodyMedium)
              else if (p.toSetAside == 0)
                const Text('Target reached'),
            ],
          ),
        ),
        amount(context, 'Target', p.target, goal.currency),
        amount(context, 'Reserved', p.reserved, goal.currency),
        if (p.spent != 0) amount(context, goal.kind == Goal.emergency ? 'Withdrawn' : 'Spent', p.spent, goal.currency),
        if (p.held > 0) amount(context, 'Waiting for card payment', p.held, goal.currency),
        amount(context, goal.kind == Goal.emergency ? 'Refill gap' : 'To go', p.toSetAside, goal.currency),
        if (p.funded > p.target) amount(context, 'Above target', p.funded - p.target, goal.currency),
        if (contribution.monthly case final monthly?)
          OrbitListRow(
            headline: 'Suggested monthly',
            supporting: contribution.first == null ? null : 'Next ${contribution.first}',
            trailing: goalMoney(context, monthly, goal.currency),
          ),
      ],
    );
  }

  Widget goalCard(BuildContext context, Goal goal, GoalsSnapshot snapshot) {
    final p = GoalLinkEngine.progress(snapshot, goal);
    return OrbitSection(
      dividers: false,
      children: [
        OrbitListRow(
          headline: goal.name,
          supporting: goalKindLabel(goal.kind),
          chevron: true,
          onTap: () => go('detail', id: goal.id),
        ),
        if (!AmountPrivacy.of(context).hidden)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(child: progressBar(p)),
                const SizedBox(width: 12),
                Text('${(p.fraction * 100).round()}%'),
              ],
            ),
          ),
        amount(context, 'Funded', p.funded, goal.currency),
        amount(context, 'Target', p.target, goal.currency),
        if (p.shortAccounts.isNotEmpty)
          const OrbitListRow(headline: 'Reservations need review', leading: Icon(Icons.warning_amber))
        else if (p.toSetAside == 0)
          const OrbitListRow(headline: 'Target reached', leading: Icon(Icons.check_circle_outline))
        else
          OrbitListRow(
            headline: goal.kind == Goal.emergency ? 'Refill gap' : 'To go',
            supporting: goal.kind == Goal.emergency ? snapshot.options[goal.id]?.refillBy : goal.dueDate,
            trailing: goalMoney(context, p.toSetAside, goal.currency),
          ),
      ],
    );
  }

  List<Widget> content(
    BuildContext context,
    GoalsSnapshot snapshot,
    bool ready,
  ) {
    final store = LedgerScope.of(context).state;
    final goal = snapshot.goals.where((g) => g.id == selected).firstOrNull;
    if (!snapshot.loaded || !ready) {
      return [const Text('Loading goals and current balances…')];
    }
    if (mode == 'list') {
      final goals = snapshot.goals.where((g) => g.archived == archived).toList();
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OrbitSegmentedControl<bool>(
            segments: const [OrbitSegment(false, 'Active'), OrbitSegment(true, 'Archived')],
            selected: archived,
            onChanged: (value) => setState(() {
              archived = value;
              remember();
            }),
          ),
        ),
        if (goals.isEmpty)
          EmptyState(
            icon: Icons.savings_outlined,
            title: archived ? 'No archived goals.' : 'Save for something specific.',
            actionLabel: archived ? null : 'New goal',
            onAction: archived ? null : () => go('edit', id: ''),
          )
        else ...[
          if (!archived)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OrbitButton.primary(
                label: 'New goal',
                icon: Icons.add,
                onPressed: () => go('edit', id: ''),
              ),
            ),
          for (final goal in goals) goalCard(context, goal, snapshot),
        ],
      ];
    }
    if (mode == 'edit' || mode == 'renew') {
      return [
        if (selected.isNotEmpty && goal == null)
          const Text('This goal no longer exists. Reopen Goals.')
        else
          GoalForm(
            key: ValueKey('$mode:$selected'),
            original: goal,
            renew: mode == 'renew',
            snapshot: snapshot,
            busy: busy,
            saveError: mode == 'edit' ? error : null,
            token: repository.generationToken,
            mainCurrency: store.mainCurrency,
            currencies: store.currencies,
            options: goal == null ? GoalOptions.none : snapshot.options[goal.id] ?? GoalOptions.none,
            categories: store.categories,
            tags: store.tags,
            save: (draft, token, revision, options, carry) => run(() async {
              if (mode == 'renew') {
                await repository.lifecycle(
                  draft.id,
                  revision!,
                  'renew',
                  token,
                  due: draft.dueDate,
                  next: draft.nextContributionDate,
                  target: draft.targetMinor,
                  carry: carry,
                );
              } else {
                selected = await repository.save(
                  draft,
                  expectedGeneration: token,
                  expectedRevision: revision,
                  options: options,
                );
              }
            }, done: () => go('detail')),
          ),
      ];
    }
    if (mode == 'funding') {
      return [
        if (goal == null)
          const Text('This goal no longer exists.')
        else
          AllocationForm(
            key: ValueKey(selected),
            goal: goal,
            snapshot: snapshot,
            token: repository.generationToken,
            busy: busy,
            amountText: (label, value, currency) => amount(context, label, value, currency),
            save: (values, token, revision) => run(
              () => repository.allocate(goal.id, revision, values, token),
              done: () => go('detail'),
            ),
          ),
      ];
    }
    if (goal == null) {
      return [
        const Text(
          'This goal is no longer available. Go back and reopen Goals.',
        ),
      ];
    }
    final p = GoalLinkEngine.progress(snapshot, goal);
    final history = snapshot.events.where((e) => e.goalId == goal.id).toList();
    final allocations = snapshot.allocations.where((a) => a.goalId == goal.id).toList();
    final eligible = snapshot.accounts.any((a) => GoalEngine.eligible(a, snapshot.groups, goal.currency));
    final need = Need.account(
      kinds: const {GroupKind.bank, GroupKind.cash, GroupKind.savings, GroupKind.wallet},
      currency: goal.currency,
    );
    return [
      OrbitSection(
        children: [
          OrbitListRow(
            headline: '${goalKindLabel(goal.kind)}${goal.kind == Goal.sinking ? ' · cycle ${goal.cycle}' : ''}',
            supporting: goal.dueDate,
            actions: [
              OrbitRowAction(label: 'Edit', onSelected: () => go('edit')),
              if (!goal.archived && goal.kind == Goal.sinking)
                OrbitRowAction(label: 'Renew recurring cost', onSelected: () => go('renew')),
              if (!goal.archived && goal.kind == Goal.planned)
                OrbitRowAction(label: 'Complete goal', onSelected: () => unawaited(complete(goal, snapshot))),
              OrbitRowAction(
                label: goal.archived ? 'Reopen' : 'Archive',
                destructive: !goal.archived,
                onSelected: () => unawaited(confirm(goal)),
              ),
              OrbitRowAction(
                label: 'Report',
                onSelected: () => unawaited(
                  OrbitShell.of(context).nav.push<void>(
                    'goal/${Uri.encodeComponent(goal.id)}/report',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      progressCard(context, goal, snapshot),
      if (!goal.archived)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OrbitButton.primary(
            label: 'Reserve money',
            onPressed: busy || (!eligible && allocations.isEmpty) ? null : () => go('funding'),
          ),
        ),
      if (!goal.archived && !eligible && allocations.isEmpty)
        PrereqBanner(
          missing: [
            Prereq(
              need: need,
              missingText: 'Add a cash, bank, savings or wallet account in ${goal.currency} to reserve money.',
              createLabel: 'Add account',
              createRoute: PrereqRules.accountRoute(kind: GroupKind.bank, currency: goal.currency),
              helpId: 'accounts-add',
            ),
          ],
        ),
      if (!goal.archived && (goal.kind == Goal.planned || goal.kind == Goal.sinking))
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OrbitButton.secondary(
            label: goal.kind == Goal.planned ? 'Complete goal' : 'Renew recurring cost',
            onPressed: busy
                ? null
                : goal.kind == Goal.planned
                ? () => unawaited(complete(goal, snapshot))
                : () => go('renew'),
          ),
        ),
      if (allocations.isNotEmpty)
        OrbitSection(
          title: 'Reserved in',
          children: [
            for (final allocation in allocations)
              OrbitListRow(
                headline:
                    snapshot.accounts.where((a) => a.id == allocation.accountId).firstOrNull?.name ??
                    'Unavailable account',
                supporting: p.shortAccounts.contains(allocation.accountId) ? 'Needs review' : null,
                trailing: goalMoney(context, allocation.amountMinor, goal.currency),
                chevron: !goal.archived,
                onTap: goal.archived || busy ? null : () => go('funding'),
              ),
          ],
        ),
      GoalSpendingSection(key: ValueKey(goal.id), goal: goal, snapshot: snapshot),
      OrbitSection(
        title: 'History',
        children: [
          for (final event in history.take(historyLimit)) ...[
            OrbitListRow(
              headline: '${LocalDate.fromEpochMs(event.timestamp)} · ${event.kind}',
              supporting: 'Cycle ${event.cycle}',
              trailing: event.accountId == null ? null : goalMoney(context, event.deltaMinor, goal.currency),
            ),
            if (const {'create', 'edit', 'renew'}.contains(event.kind))
              amount(
                context,
                'Target',
                GoalsModule.goalFrom(jsonDecode(event.snapshotJson) as Map<String, dynamic>).targetMinor,
                goal.currency,
              ),
          ],
          if (history.length > historyLimit)
            OrbitListRow(
              headline: 'Show older history',
              onTap: () => setState(() {
                historyLimit += 30;
                remember();
              }),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<GoalsSnapshot>(
    valueListenable: repository.state,
    builder: (_, snapshot, _) => ValueListenableBuilder<bool>(
      valueListenable: repository.ready,
      builder: (_, ready, _) {
        final localBack = mode != 'list' && (mode != 'detail' || widget.goalId == null);
        Widget page(BuildContext context) => PageFrame(
          route: widget.goalId == null ? 'goals' : 'goal/${widget.goalId}',
          onBack: localBack ? back : null,
          child: Column(
            children: [
              OrbitHeader(
                title: mode == 'list'
                    ? 'Goals'
                    : snapshot.goals.where((g) => g.id == selected).firstOrNull?.name ?? 'New goal',
                leading: OrbitLeading.back,
                onLeading: localBack ? back : null,
                actions: [
                  OrbitHeaderAction(
                    icon: Icons.help_outline,
                    label: 'Goals help',
                    onPressed: () => unawaited(OrbitShell.of(context).nav.push<void>('help/goals')),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  key: const PageStorageKey('goals'),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  children: [
                    if (snapshot.error != null)
                      Text(
                        snapshot.error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    if (error != null && mode != 'edit')
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ...content(
                      context,
                      snapshot,
                      ready,
                    ).expand((w) => [w, const SizedBox(height: 12)]),
                  ],
                ),
              ),
            ],
          ),
        );
        return const {'edit', 'renew', 'funding'}.contains(mode)
            ? AmountEditorReveal(
                child: Theme(
                  data: Theme.of(context).copyWith(
                    inputDecorationTheme: Theme.of(context).inputDecorationTheme.copyWith(
                      constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
                    ),
                  ),
                  child: Builder(builder: page),
                ),
              )
            : Builder(builder: page);
      },
    ),
  );
}

Widget goalMoney(BuildContext context, int minor, String currency) => MoneyText(
  minor,
  currency: currency,
  currencySymbol: LedgerScope.of(context).state.currencies.where((c) => c.code == currency).firstOrNull?.symbol,
  format:
      OrbitFormat.maybeOf(context)?.numbers ??
      OrbitNumberFormat(grouping: OrbitNumberFormat.defaultGroupingFor(currency)),
);

/// Use today's date regardless of the historical period in
/// Account detail. The full Goals page is ported after this read foundation.
class GoalAccountSummary extends StatelessWidget {
  const GoalAccountSummary({super.key, required this.accountId});
  final String accountId;

  @override
  Widget build(BuildContext context) {
    final repository = GoalsRepository.of(LedgerScope.read(context).runtime);
    return ValueListenableBuilder<GoalsSnapshot>(
      valueListenable: repository.state,
      builder: (context, snapshot, _) {
        if (!snapshot.loaded) return const SizedBox.shrink();
        final account = snapshot.accounts.where((a) => a.id == accountId).firstOrNull;
        if (account == null) return const SizedBox.shrink();
        final allocations = snapshot.allocations.where((a) => a.accountId == accountId).toList();
        if (allocations.isEmpty) return const SizedBox.shrink();
        final reserved = GoalEngine.sum(allocations.map((a) => a.amountMinor));
        if (reserved == 0) return const SizedBox.shrink();
        final needsCurrencyReview = allocations.any(
          (allocation) =>
              snapshot.goals.where((goal) => goal.id == allocation.goalId).firstOrNull?.currency != account.currency,
        );
        final funding = GoalEngine.funding(snapshot.balances[accountId] ?? 0, reserved);
        return OrbitSection(
          children: [
            OrbitListRow(
              headline: 'Reserved for goals',
              supporting: needsCurrencyReview
                  ? 'Review the account currency'
                  : funding.shortfall > 0
                  ? 'Shortage: ${AmountPrivacy.of(context).show(money(funding.shortfall, account.currency))}'
                  : null,
              trailing: needsCurrencyReview ? null : goalMoney(context, reserved, account.currency),
              chevron: true,
              onTap: () => unawaited(OrbitShell.of(context).nav.push<void>('goals')),
            ),
          ],
        );
      },
    );
  }
}
