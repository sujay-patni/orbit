import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/money_text.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/inputs/validation_message.dart';
import 'package:orbit/core/design_system/pickers/orbit_picker_sheet.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';
import 'package:orbit/core/design_system/pickers/orbit_two_level_picker.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/theme/theme.dart';

/// A form row, `Label … Value ›`, that opens a picker. Never a blank dropdown: with nothing to show it
/// reads [placeholder].
class SelectorField<T> extends StatelessWidget {
  const SelectorField({
    super.key,
    required this.label,
    required this.value,
    required this.display,
    required this.pick,
    this.onChanged,
    this.error,
    this.placeholder = 'Choose',
    this.enabled = true,
  });

  final String label;
  final T? value;
  final String Function(T value) display;

  /// Opens the picker; a null result leaves the value unchanged.
  final Future<T?> Function(BuildContext context) pick;
  final ValueChanged<T>? onChanged;
  final String? error;
  final String placeholder;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final shown = value == null ? placeholder : display(value as T);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          enabled: enabled,
          label: '$label, $shown',
          excludeSemantics: true,
          child: InkWell(
            onTap: !enabled
                ? null
                : () async {
                    final picked = await pick(context);
                    if (picked != null) onChanged?.call(picked);
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: OrbitDimensions.listRow),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: OrbitSpacing.gutter, end: OrbitSpacing.s),
                child: Row(
                  children: [
                    Expanded(child: Text(label, style: theme.textTheme.bodyLarge, maxLines: 2)),
                    const SizedBox(width: OrbitSpacing.s),
                    Flexible(
                      flex: 2,
                      child: Text(
                        shown,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: value == null ? scheme.onSurfaceVariant : scheme.onSurface,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
            child: ValidationMessage(error!),
          ),
      ],
    );
  }
}

/// What a picker shows when there is nothing to choose: "You need X first" and one action (F8).
@immutable
class PickerEmpty {
  const PickerEmpty({required this.title, this.message, this.actionLabel, this.onAction});

  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
}

@immutable
class AccountOption {
  const AccountOption({
    required this.id,
    required this.name,
    required this.currency,
    this.group,
    this.balanceMinor,
    this.archived = false,
  });

  final String id;
  final String name;
  final String currency;

  /// The account group heading ("Bank", "Cards"); null groups list first without a heading.
  final String? group;
  final int? balanceMinor;
  final bool archived;
}

Future<String?> showAccountSelector(
  BuildContext context, {
  required List<AccountOption> accounts,
  String? selectedId,
  String title = 'Account',
  PickerEmpty? empty,
}) => showOrbitPickerSheet<String>(
  context,
  tall: true,
  builder: (context, select, close) => OrbitTwoLevelPicker<String>(
    title: title,
    groups: accountPickerGroups(accounts, selectedId: selectedId, format: OrbitFormat.of(context).numbers),
    selected: selectedId,
    empty: empty ?? const PickerEmpty(title: 'No accounts yet'),
    onSelect: select,
    onClose: close,
  ),
);

/// Accounts as picker groups: account group → account, each with its balance (DESIGN-OVERHAUL §3.7).
/// Archived accounts are hidden except the current selection; accounts without a group go under "Other".
List<PickerGroup<String>> accountPickerGroups(
  List<AccountOption> accounts, {
  String? selectedId,
  required OrbitNumberFormat format,
}) {
  final groups = <String, List<PickerItem<String>>>{};
  for (final a in accounts) {
    if (a.archived && a.id != selectedId) continue;
    groups
        .putIfAbsent(a.group ?? 'Other', () => [])
        .add(
          PickerItem(
            value: a.id,
            label: a.name,
            trailing: a.balanceMinor == null ? null : MoneyText(a.balanceMinor!, currency: a.currency, format: format),
          ),
        );
  }
  return [for (final MapEntry(:key, :value) in groups.entries) PickerGroup(label: key, items: value)];
}

/// Accounts grouped under their group headings, each with its balance. Archived accounts are hidden
/// except the current selection.
class AccountSelectorBody extends StatelessWidget {
  const AccountSelectorBody({
    super.key,
    required this.accounts,
    required this.onSelect,
    required this.onClose,
    this.selectedId,
    this.title = 'Account',
    this.empty,
    this.format,
  });

  final List<AccountOption> accounts;
  final ValueChanged<String> onSelect;
  final VoidCallback onClose;
  final String? selectedId;
  final String title;
  final PickerEmpty? empty;
  final OrbitNumberFormat? format;

  @override
  Widget build(BuildContext context) {
    final numbers = format ?? OrbitFormat.of(context).numbers;
    final visible = [
      for (final a in accounts)
        if (!a.archived || a.id == selectedId) a,
    ];
    final groups = <String?, List<AccountOption>>{};
    for (final a in visible) {
      groups.putIfAbsent(a.group, () => []).add(a);
    }
    return _PickerFrame(
      title: title,
      onClose: onClose,
      empty: visible.isEmpty ? (empty ?? const PickerEmpty(title: 'No accounts yet')) : null,
      children: [
        for (final MapEntry(key: group, value: list) in groups.entries) ...[
          if (group != null) _GroupHeading(group),
          for (final a in list)
            OrbitListRow(
              headline: a.name,
              selected: a.id == selectedId,
              trailing: a.balanceMinor == null
                  ? null
                  : MoneyText(a.balanceMinor!, currency: a.currency, format: numbers),
              onTap: () => onSelect(a.id),
            ),
        ],
      ],
    );
  }
}

enum PartyKind { person, group }

@immutable
class PartyOption {
  const PartyOption({required this.id, required this.name, required this.kind, this.detail});

  final String id;
  final String name;
  final PartyKind kind;

  /// A short second line, for example "3 people". F4 supplies it.
  final String? detail;
}

Future<String?> showPartySelector(
  BuildContext context, {
  required List<PartyOption> parties,
  String? selectedId,
  String title = 'With',
  PickerEmpty? empty,
}) => showOrbitPickerSheet<String>(
  context,
  tall: true,
  builder: (context, select, close) => PartySelectorBody(
    parties: parties,
    selectedId: selectedId,
    title: title,
    empty: empty,
    onSelect: select,
    onClose: close,
  ),
);

/// People, then groups. Plain data only: shared-money rules stay in F4.
class PartySelectorBody extends StatelessWidget {
  const PartySelectorBody({
    super.key,
    required this.parties,
    required this.onSelect,
    required this.onClose,
    this.selectedId,
    this.title = 'With',
    this.empty,
  });

  final List<PartyOption> parties;
  final ValueChanged<String> onSelect;
  final VoidCallback onClose;
  final String? selectedId;
  final String title;
  final PickerEmpty? empty;

  @override
  Widget build(BuildContext context) {
    Iterable<Widget> rows(PartyKind kind) => [
      for (final p in parties)
        if (p.kind == kind)
          OrbitListRow(
            leading: Icon(kind == PartyKind.person ? Icons.person_outline : Icons.group_outlined),
            headline: p.name,
            supporting: p.detail,
            selected: p.id == selectedId,
            onTap: () => onSelect(p.id),
          ),
    ];
    final people = rows(PartyKind.person).toList();
    final groups = rows(PartyKind.group).toList();
    return _PickerFrame(
      title: title,
      onClose: onClose,
      empty: parties.isEmpty ? (empty ?? const PickerEmpty(title: 'No people yet')) : null,
      children: [
        if (people.isNotEmpty) ...[const _GroupHeading('People'), ...people],
        if (groups.isNotEmpty) ...[const _GroupHeading('Groups'), ...groups],
      ],
    );
  }
}

class _PickerFrame extends StatelessWidget {
  const _PickerFrame({required this.title, required this.onClose, required this.children, this.empty});

  final String title;
  final VoidCallback onClose;
  final List<Widget> children;
  final PickerEmpty? empty;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OrbitSheetHeader(title: title, onClose: onClose),
      Flexible(
        child: empty != null
            ? SingleChildScrollView(
                child: EmptyState(
                  compact: true,
                  title: empty!.title,
                  message: empty!.message,
                  actionLabel: empty!.actionLabel,
                  onAction: empty!.onAction,
                ),
              )
            : ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: children),
      ),
    ],
  );
}

class _GroupHeading extends StatelessWidget {
  const _GroupHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.m, OrbitSpacing.gutter, OrbitSpacing.xs),
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ),
    );
  }
}
