import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_summary.dart';
import 'package:orbit/features/goals/presentation/goals_forms.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// F6 (0.5) PLAN rev 3 §4.3: a small read-only report for one goal (route `goal/{id}/report`). Every figure is
/// a field of [GoalSummaries.current] or [GoalSummaries.period] shown as is; no money arithmetic here. Loading
/// and unavailable reads are shown as text, never as zero. Amounts follow the hide-amounts setting.
class GoalReportScreen extends StatefulWidget {
  const GoalReportScreen({super.key, required this.goalId});
  final String goalId;
  @override
  State<GoalReportScreen> createState() => _GoalReportScreenState();
}

/// Each range ends on the snapshot day, so the period read also has the current progress.
enum GoalReportRange {
  month('This month'),
  quarter('Last 3 months'),
  year('This year');

  const GoalReportRange(this.label);
  final String label;

  LocalDate start(LocalDate asOf) => switch (this) {
    month => LocalDate(asOf.year, asOf.month, 1),
    quarter => asOf.minusMonths(3).plusDays(1),
    year => LocalDate(asOf.year, 1, 1),
  };
}

class _GoalReportScreenState extends State<GoalReportScreen> {
  OrbitRouteUiState? saved;
  GoalReportRange range = GoalReportRange.month;
  GoalsRepository get repository => GoalsRepository.of(LedgerScope.read(context).runtime);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (saved != null) return;
    saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    range = GoalReportRange.values.where((r) => r.name == saved!.read<String>('range')).firstOrNull ?? range;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<GoalsSnapshot>(
    valueListenable: repository.state,
    builder: (context, snapshot, _) => ValueListenableBuilder<bool>(
      valueListenable: repository.ready,
      builder: (context, ready, _) {
        final goal = snapshot.goals.where((g) => g.id == widget.goalId).firstOrNull;
        return PageFrame(
          route: 'goal/${widget.goalId}/report',
          child: Column(
            children: [
              OrbitHeader(
                title: goal == null ? 'Goal report' : '${goal.name} report',
                leading: OrbitLeading.back,
              ),
              Expanded(
                child: ListView(
                  key: const PageStorageKey('goal-report'),
                  padding: const EdgeInsets.all(16),
                  children: _content(
                    context,
                    snapshot,
                    ready,
                    goal,
                  ).expand((w) => [w, const SizedBox(height: 12)]).toList(),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  List<Widget> _content(
    BuildContext context,
    GoalsSnapshot snapshot,
    bool ready,
    Goal? goal,
  ) {
    if (snapshot.error != null) return [Text(snapshot.error!)];
    if (!snapshot.loaded || !ready) {
      return [const Text('Loading goals and current balances…')];
    }
    if (goal == null) {
      return [
        const Text(
          'This goal is no longer available. Go back and reopen Goals.',
        ),
      ];
    }
    final asOf = LocalDate.fromDateTime(repository.clock());
    final privacy = AmountPrivacy.of(context);
    String show(int v) => privacy.show(money(v, goal.currency));
    Widget line(String label, int v) => Text('$label: ${show(v)}', style: OrbitText.on(context, OrbitText.amount));
    final emergency = goal.kind == Goal.emergency;
    final now = switch (GoalSummaries.current(snapshot, asOf)) {
      GoalsReady(:final value) => value.goals.where((s) => s.goal.id == goal.id).firstOrNull,
      _ => null,
    };
    final period = GoalSummaries.period(
      snapshot,
      range.start(asOf),
      asOf,
      asOf: asOf,
    );
    Tx? entry(String id) => snapshot.entries.where((t) => t.id == id).firstOrNull;
    return [
      Text('${goalKindLabel(goal.kind)} · as of $asOf'),
      OrbitSection(
        title: 'Now',
        padding: const EdgeInsets.all(16),
        dividers: false,
        children: [
          if (now == null)
            const Text(GoalSummaries.unavailable)
          else ...[
            if (!privacy.hidden) LinearProgressIndicator(value: now.progress.fraction),
            line('Target', now.progress.target),
            line('Reserved', now.progress.reserved),
            line(emergency ? 'Withdrawn' : 'Spent', now.progress.spent),
            if (now.progress.held > 0) line('Waiting for card payment', now.progress.held),
            line(
              emergency ? 'Refill gap' : 'Still to set aside',
              now.progress.toSetAside,
            ),
            if (now.contribution.monthly != null) line('Suggested monthly', now.contribution.monthly!),
            Text(
              '${now.contribution.label}${now.contribution.first == null ? '' : '; next ${now.contribution.first}'}',
            ),
            Text(
              '${emergency ? 'Refill by' : 'Target date'}: ${now.due ?? 'Not set'}',
            ),
          ],
        ],
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final r in GoalReportRange.values)
            ChoiceChip(
              label: Text(r.label),
              selected: r == range,
              onSelected: (_) => setState(() {
                range = r;
                saved!.write('range', r.name);
              }),
            ),
        ],
      ),
      ...switch (period) {
        GoalsLoading() => [const Text('Loading goals and current balances…')],
        GoalsUnavailable(:final reason) => [Text(reason)],
        GoalsReady(:final value) => () {
          final totals = value.goals.where((g) => g.goal.id == goal.id).firstOrNull?.totals;
          if (totals == null) return [const Text(GoalSummaries.unavailable)];
          final links = value.links.where((l) => l.goalId == goal.id).toList()
            ..sort((a, b) => b.entryDate.compareTo(a.entryDate));
          return <Widget>[
            OrbitSection(
              title: '${value.start} to ${value.end}',
              padding: const EdgeInsets.all(16),
              dividers: false,
              children: [
                line('Set aside', totals.contributed),
                line(emergency ? 'Withdrawn' : 'Spent', totals.used),
                line('Refunded', totals.refunded),
                line('Released', totals.released),
                line('Reserved again', totals.rereserved),
                if (links.isEmpty) const Text('Nothing linked in this range.'),
                for (final l in links)
                  Text(
                    '${l.entryDate} · ${entry(l.txId)?.note.isNotEmpty == true ? entry(l.txId)!.note : 'Entry'} · '
                    '${_roleLabel(l.role)} · ${show(l.minor)}',
                    style: OrbitText.on(context, OrbitText.row),
                  ),
                Text(
                  '${value.basis}.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ];
        }(),
      },
    ];
  }
}

String _roleLabel(String role) => switch (role) {
  GoalLink.refund => 'Refund',
  GoalLink.withdrawal => 'Withdrawal',
  _ => 'Purchase',
};
