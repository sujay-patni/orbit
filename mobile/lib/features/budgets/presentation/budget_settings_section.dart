import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';

const weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// The settings edits the section offers (PLAN 2.2, 2.3, 2.5, 2.7), as pure functions so they are unit-tested.
abstract final class BudgetSettingsEdits {
  /// Monthly with the given start day (null = follow the app-wide Monthly Start Date).
  static BudgetPlan monthly(BudgetPlan p, int? startDay) =>
      p.copyWith(kind: BudgetPeriodKind.monthly, monthStartDay: startDay);

  /// Weekly from [weekStartDay], [amount] a week from the week containing [today] (no amount is guessed from
  /// the monthly one).
  static BudgetPlan weekly(BudgetPlan p, int weekStartDay, int amount, LocalDate today) => p.copyWith(
    kind: BudgetPeriodKind.weekly,
    weekStartDay: weekStartDay,
    weekAmounts: {today.previousOrSame(weekStartDay): amount},
  );

  /// Moves the week start; weekly amounts keep their values, re-keyed to the new week starts.
  static BudgetPlan weekStart(BudgetPlan p, int weekStartDay) => p.copyWith(
    weekStartDay: weekStartDay,
    weekAmounts: {for (final e in p.weekAmounts.entries) e.key.previousOrSame(weekStartDay): e.value},
  );

  /// Rollover switches. Turning rollover on starts the chain at [periodStart] (the current period, D1);
  /// turning both off clears the start, so turning it on later never carries old periods.
  static BudgetPlan rollover(BudgetPlan p, {bool? unused, bool? overspend, required LocalDate periodStart}) {
    final next = p.copyWith(carryUnused: unused ?? p.carryUnused, carryOverspend: overspend ?? p.carryOverspend);
    if (!next.rollover) return next.copyWith(rolloverFrom: null);
    return p.rollover ? next : next.copyWith(rolloverFrom: periodStart);
  }

  /// Alerts on uses the approved thresholds (G: 80% and 100%).
  static BudgetPlan alerts(BudgetPlan p, bool on) =>
      p.copyWith(alertsOn: on, notify: on && p.notify, thresholds: on ? BudgetPlan.defaultThresholds : p.thresholds);
}

/// One line for the collapsed section: "Monthly · Ledger · no rollover · alerts off".
String settingsSummary(BudgetPlan p) => [
  p.kind == BudgetPeriodKind.weekly
      ? 'Weekly from ${weekdayNames[p.weekStartDay - 1]}'
      : p.monthStartDay == null
      ? 'Monthly'
      : 'Monthly from day ${p.monthStartDay}',
  p.basis == BudgetBasis.personalShare ? 'Your share' : 'Ledger',
  switch ((p.carryUnused, p.carryOverspend)) {
    (true, true) => 'carries both ways',
    (true, false) => 'carries unused',
    (false, true) => 'carries overspending',
    _ => 'no rollover',
  },
  p.alertsOn ? (p.notify ? 'alerts on, notified' : 'alerts on') : 'alerts off',
].join(' · ');

/// Period, basis, rollover and alert settings of one budget, shown at the top of the budget editor.
/// [onSave] writes the new plan; [onWeekly] asks for the weekly amount (null = cancelled).
class BudgetSettingsSection extends StatelessWidget {
  const BudgetSettingsSection({
    super.key,
    required this.plan,
    required this.periodStart,
    required this.onSave,
    required this.onWeekly,
    required this.onNotify,
    this.error,
  });

  final BudgetPlan plan;
  final LocalDate periodStart;
  final ValueChanged<BudgetPlan> onSave;
  final Future<void> Function(int weekStartDay) onWeekly;

  /// "Notify me" switched; turning it on is the only place the notification permission is asked.
  final Future<void> Function(bool on) onNotify;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final weekly = plan.kind == BudgetPeriodKind.weekly;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(text, style: OrbitText.on(context, OrbitText.section)),
    );
    Widget toggle(String key, String title, String note, bool value, ValueChanged<bool> onChanged) => SwitchListTile(
      key: Key(key),
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: OrbitText.on(context, OrbitText.row)),
      subtitle: Text(note, style: OrbitText.dim(context, OrbitText.rowSecondary)),
      value: value,
      onChanged: onChanged,
    );
    return ExpansionTile(
      key: const PageStorageKey('budget-settings'), // its own slot: never the editor's scroll offset
      initiallyExpanded: error != null,
      tilePadding: const EdgeInsets.symmetric(horizontal: 23),
      title: Text('Budget settings', style: OrbitText.on(context, OrbitText.row)),
      subtitle: Text(
        settingsSummary(plan),
        key: const Key('budget-settings-summary'),
        style: OrbitText.dim(context, OrbitText.rowSecondary),
      ),
      children: [
        Padding(
          // Separate slot for the pickers' text fields, apart from the tile's open / closed state.
          key: const PageStorageKey('budget-settings-body'),
          padding: const EdgeInsets.symmetric(horizontal: 23),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading('Period'),
              SegmentedButton<BudgetPeriodKind>(
                key: const Key('budget-period'),
                segments: const [
                  ButtonSegment(value: BudgetPeriodKind.monthly, label: Text('Monthly')),
                  ButtonSegment(value: BudgetPeriodKind.weekly, label: Text('Weekly')),
                ],
                selected: {plan.kind},
                onSelectionChanged: (s) => s.single == BudgetPeriodKind.weekly
                    ? onWeekly(plan.weekStartDay)
                    : onSave(BudgetSettingsEdits.monthly(plan, plan.monthStartDay)),
              ),
              const SizedBox(height: 10),
              if (weekly)
                Picker<int>(
                  key: const Key('budget-week-start'),
                  label: 'Week starts on',
                  shown: weekdayNames[plan.weekStartDay - 1],
                  options: [for (var d = 1; d <= 7; d++) (d, weekdayNames[d - 1])],
                  onPick: (d) => onSave(BudgetSettingsEdits.weekStart(plan, d)),
                )
              else
                Picker<int?>(
                  key: const Key('budget-month-start'),
                  label: 'Month starts on',
                  shown: plan.monthStartDay == null ? 'App setting (Monthly Start Date)' : 'Day ${plan.monthStartDay}',
                  options: [(null, 'App setting (Monthly Start Date)'), for (var d = 1; d <= 31; d++) (d, 'Day $d')],
                  onPick: (d) => onSave(BudgetSettingsEdits.monthly(plan, d)),
                ),
              heading('What counts'),
              SegmentedButton<BudgetBasis>(
                key: const Key('budget-basis'),
                segments: const [
                  ButtonSegment(value: BudgetBasis.personalShare, label: Text('Your share')),
                  ButtonSegment(value: BudgetBasis.ledger, label: Text('Ledger')),
                ],
                selected: {plan.basis},
                onSelectionChanged: (s) => onSave(plan.copyWith(basis: s.single)),
              ),
              const SizedBox(height: 6),
              Text(
                plan.basis == BudgetBasis.personalShare
                    ? 'Only your share of shared spending counts; money others owe you does not.'
                    : 'Every expense entry counts in full.',
                style: OrbitText.dim(context, OrbitText.caption),
              ),
              heading('Rollover'),
              toggle(
                'budget-carry-unused',
                'Carry unused amount',
                'What is left adds to the next period.',
                plan.carryUnused,
                (v) => onSave(BudgetSettingsEdits.rollover(plan, unused: v, periodStart: periodStart)),
              ),
              toggle(
                'budget-carry-overspend',
                'Carry overspending',
                'Going over reduces the next period.',
                plan.carryOverspend,
                (v) => onSave(BudgetSettingsEdits.rollover(plan, overspend: v, periodStart: periodStart)),
              ),
              if (plan.rolloverFrom != null)
                Text('Carrying since ${plan.rolloverFrom}', style: OrbitText.dim(context, OrbitText.caption)),
              heading('Alerts'),
              toggle(
                'budget-alerts',
                'Alert me',
                'Once at 80% and once at 100% of the limit each period, shown in the app.',
                plan.alertsOn,
                (v) => onSave(BudgetSettingsEdits.alerts(plan, v)),
              ),
              if (plan.alertsOn)
                toggle(
                  'budget-notify',
                  'Also notify on this phone',
                  'Android asks for permission when you turn this on. Notifications never show amounts.',
                  plan.notify,
                  onNotify,
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    error!,
                    key: const Key('budget-settings-error'),
                    style: OrbitText.rowSecondary.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }
}
