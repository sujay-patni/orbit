import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/core/design_system/catalogue/design_catalogue_screen.dart' show designCatalogueRoute;
import 'package:orbit/core/design_system/components.dart' show OrbitSwitch;
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/onboarding/onboarding.dart' show showNumberFormatSheet;
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// App preferences, grouped by task.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final ledger = store.state;
    final settings = ledger.settings;
    void update(Settings value) => unawaited(store.updateSettings(value));
    void go(String route) => unawaited(OrbitShell.of(context).nav.push<void>(route));
    Widget link(String label, String route, {String? value}) => OrbitListRow(
      headline: label,
      trailing: value == null ? null : Text(value),
      chevron: true,
      onTap: () => go(route),
    );

    Widget toggle(String label, bool enabled, ValueChanged<bool> onChanged, {String? supporting}) => OrbitListRow(
      headline: label,
      supporting: supporting,
      trailing: Semantics(
        label: label,
        child: OrbitSwitch(checked: enabled, onChange: onChanged),
      ),
      onTap: () => onChanged(!enabled),
    );

    Widget choice<T>(String title, List<(T, String)> options, T current, ValueChanged<T> pick) => OrbitListRow(
      headline: title,
      trailing: Text(options.firstWhere((option) => option.$1 == current).$2),
      chevron: true,
      onTap: () => unawaited(
        showOrbitSheet<void>(
          context,
          title: title,
          builder: (sheet) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final option in options)
                OrbitListRow(
                  headline: option.$2,
                  selected: option.$1 == current,
                  onTap: () {
                    pick(option.$1);
                    Navigator.pop(sheet);
                  },
                ),
            ],
          ),
        ),
      ),
    );

    void accountSheet({required bool deleted}) => unawaited(
      showOrbitSheet<void>(
        context,
        title: deleted ? 'Deleted accounts' : 'Count transfers as spending',
        height: OrbitSheetHeight.half,
        builder: (_) => _AccountSettingsSheet(deleted: deleted),
      ),
    );

    final grouping = OrbitNumberFormat.resolveGrouping(settings.digitGrouping, ledger.mainCurrency);
    final example = OrbitNumberFormat(grouping: grouping).formatExpression('100000');
    return PageFrame(
      route: 'settings',
      child: Column(
        children: [
          OrbitHeader(
            title: 'Settings',
            leading: OrbitLeading.back,
            actions: [
              OrbitHeaderAction(
                icon: Icons.help_outline,
                label: 'Settings help',
                onPressed: () => go('help/currency-format'),
              ),
            ],
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: OrbitSpacing.l),
              children: [
                OrbitSection(
                  first: true,
                  title: 'General',
                  children: [
                    OrbitListRow(
                      headline: 'Main currency',
                      trailing: Text('${ledger.mainCurrency} (${symbol(ledger.mainCurrency)})'),
                    ),
                    link(
                      'Other currencies',
                      'currencies',
                      value: ledger.currencies.where((c) => !c.main).map((c) => c.symbol).join(', '),
                    ),
                    OrbitListRow(
                      headline: 'Number format',
                      trailing: Text(example),
                      chevron: true,
                      onTap: () => unawaited(showNumberFormatSheet(context)),
                    ),
                    choice(
                      'Open app on',
                      const [(false, 'Daily'), (true, 'Calendar')],
                      settings.startInCalendar,
                      (value) => update(settings.copyWith(startInCalendar: value)),
                    ),
                    choice(
                      'Week starts on',
                      [for (final (i, day) in _weekdays.indexed) (i + 1, day)],
                      settings.weekStart,
                      (value) => update(settings.copyWith(weekStart: value)),
                    ),
                    OrbitListRow(
                      headline: 'Month starts on',
                      trailing: Text('Day ${settings.monthStartDay}'),
                      chevron: true,
                      onTap: () => unawaited(
                        showOrbitSheet<void>(
                          context,
                          title: 'Month starts on',
                          builder: (_) => _MonthStartSheet(settings: settings, onSave: update),
                        ),
                      ),
                    ),
                    toggle(
                      'Swipe changes period',
                      settings.swipeChangesPeriod,
                      (value) => update(settings.copyWith(swipeChangesPeriod: value)),
                    ),
                  ],
                ),
                OrbitSection(
                  title: 'Accounts',
                  children: [
                    link('Account groups', 'groups'),
                    link('Order and visibility', 'accountsSetting'),
                    OrbitListRow(
                      headline: 'Deleted accounts',
                      chevron: true,
                      onTap: () => accountSheet(deleted: true),
                    ),
                    OrbitListRow(
                      headline: 'Count transfers as spending',
                      supporting: 'For savings, investment or loan accounts',
                      supportingLines: 2,
                      chevron: true,
                      onTap: () => accountSheet(deleted: false),
                    ),
                    choice(
                      'Card spending',
                      const [(Settings.cardAtTime, 'When you buy'), (Settings.cardLumpSum, 'When you pay the bill')],
                      settings.cardDisplay,
                      (value) => update(settings.copyWith(cardDisplay: value)),
                    ),
                  ],
                ),
                OrbitSection(
                  title: 'Categories & tags',
                  children: [
                    link('Income categories', 'categories/${TxType.income}'),
                    link('Expense categories', 'categories/${TxType.expense}'),
                    toggle(
                      'Subcategories',
                      settings.subcategories,
                      (value) => update(settings.copyWith(subcategories: value)),
                    ),
                    link('Tags', 'tags'),
                  ],
                ),
                OrbitSection(
                  title: 'Planning',
                  children: [
                    link('Budgets', 'budgets'),
                    link('Repeating entries', 'repeats'),
                    toggle(
                      'Carry over balance',
                      settings.carryOver,
                      (value) => update(settings.copyWith(carryOver: value)),
                      supporting: "Adds earlier months to this month's total",
                    ),
                  ],
                ),
                OrbitSection(
                  title: 'Entry form',
                  children: [
                    toggle(
                      'Show notes in lists',
                      settings.showDescription,
                      (value) => update(settings.copyWith(showDescription: value)),
                    ),
                    toggle(
                      'Suggest from past entries',
                      settings.autocomplete,
                      (value) => update(settings.copyWith(autocomplete: value)),
                    ),
                    choice(
                      'Start with',
                      const [(true, 'Amount'), (false, 'Account')],
                      settings.inputFromAmount,
                      (value) => update(settings.copyWith(inputFromAmount: value)),
                    ),
                  ],
                ),
                OrbitSection(
                  children: [
                    link('Features', 'settings/features'),
                    link('About Orbit', 'settings/about'),
                    if (kDebugMode) link('Design catalogue', designCatalogueRoute),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A 46dp settings row with an accent-coloured value and no chevron.
class SettingLine extends StatelessWidget {
  const SettingLine(this.title, {super.key, this.value, required this.onTap});
  final String title;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    // A 46dp row; grows and wraps instead of overflowing at large text sizes.
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Padding(
        padding: const EdgeInsets.only(left: 20, right: 15),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontSize: 14, height: 19 / 14),
              ),
            ),
            if (value != null)
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 5),
                  child: Text(
                    value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 19 / 14,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class SettingsSection extends StatelessWidget {
  const SettingsSection(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => Container(
    height: 47,
    padding: const EdgeInsets.only(left: 23, top: 18),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      border: Border.symmetric(
        horizontal: BorderSide(color: Theme.of(context).colorScheme.outlineVariant, width: 0.5),
      ),
    ),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 14,
        height: 19 / 14,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class MoreChoice<T> extends StatelessWidget {
  const MoreChoice({
    super.key,
    required this.title,
    required this.options,
    required this.current,
    required this.onPick,
    this.help,
  });
  final String title;
  final List<(T, String)> options;
  final T current;
  final ValueChanged<T> onPick;
  final String? help;

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 15),
    child: SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 57,
              padding: const EdgeInsets.only(left: 23, right: 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        height: 22 / 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            if (help != null)
              SizedBox(
                height: 88,
                width: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 23,
                    vertical: 12,
                  ),
                  child: Text(
                    help!,
                    style: TextStyle(
                      fontSize: 14,
                      height: 19 / 14,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            for (final option in options)
              InkWell(
                onTap: () => onPick(option.$1),
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 23),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          option.$2,
                          style: TextStyle(
                            fontSize: 14,
                            height: 19 / 14,
                            color: option.$1 == current
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                      if (option.$1 == current)
                        Icon(Icons.check, size: 18, color: Theme.of(context).colorScheme.primary),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _MonthStartSheet extends StatefulWidget {
  const _MonthStartSheet({required this.settings, required this.onSave});
  final Settings settings;
  final ValueChanged<Settings> onSave;

  @override
  State<_MonthStartSheet> createState() => _MonthStartSheetState();
}

class _MonthStartSheetState extends State<_MonthStartSheet> {
  late final day = TextEditingController(text: widget.settings.monthStartDay.toString());
  late String rule = widget.settings.monthStartWeekend;

  @override
  void dispose() {
    day.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        TextField(
          controller: day,
          decoration: const InputDecoration(labelText: 'Day of month'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
        ),
        const Text("If it's a weekend"),
        for (final option in const [
          (Settings.weekendNone, 'Keep the date'),
          (Settings.weekendPrevFriday, 'Previous Friday'),
          (Settings.weekendNextMonday, 'Following Monday'),
        ])
          OrbitListRow(
            headline: option.$2,
            selected: rule == option.$1,
            onTap: () => setState(() => rule = option.$1),
          ),
        OrbitButton.primary(
          label: 'Save',
          onPressed: () {
            widget.onSave(
              widget.settings.copyWith(
                monthStartDay: (int.tryParse(day.text) ?? 1).clamp(1, 31),
                monthStartWeekend: rule,
              ),
            );
            Navigator.pop(context);
          },
        ),
      ],
    ),
  );
}

class _AccountSettingsSheet extends StatelessWidget {
  const _AccountSettingsSheet({required this.deleted});
  final bool deleted;

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final ledger = store.state;
    final accounts = deleted
        ? ledger.accounts.where((account) => account.deleted)
        : ledger.liveAccounts.where(
            (account) => !{GroupKind.cash, GroupKind.bank, GroupKind.card, GroupKind.debit}.contains(
              ledger.kindOf(account.id),
            ),
          );
    return ListView(
      children: [
        if (accounts.isEmpty) OrbitListRow(headline: deleted ? 'No deleted accounts' : 'No eligible accounts'),
        for (final account in accounts)
          if (deleted)
            OrbitListRow(
              headline: account.name,
              trailing: OrbitButton.secondary(
                label: 'Restore',
                onPressed: () => unawaited(store.saveAccount(account.copyWith(deleted: false))),
              ),
            )
          else
            OrbitListRow(
              headline: account.name,
              trailing: OrbitSwitch(
                checked: account.transferAsExpense,
                onChange: (value) => unawaited(store.saveAccount(account.copyWith(transferAsExpense: value))),
              ),
              onTap: () =>
                  unawaited(store.saveAccount(account.copyWith(transferAsExpense: !account.transferAsExpense))),
            ),
      ],
    );
  }
}
