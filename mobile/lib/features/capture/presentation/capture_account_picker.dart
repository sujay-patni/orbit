import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/pickers/orbit_picker_sheet.dart';
import 'package:orbit/core/design_system/pickers/orbit_two_level_picker.dart';
import 'package:orbit/core/design_system/pickers/selectors.dart' show PickerEmpty;
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show Account, AccountGroup, GroupKind;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

typedef _AccountChoice = ({String? accountId});

/// The first group of the Capture account picker: accounts that fit the message's hint.
const suggestedGroupLabel = 'Suggested';

/// Account group → account for a Capture mapping (DESIGN-OVERHAUL §3.7, F1's two-level picker): a
/// "Suggested" group first, then every account group. Deleted accounts are left out; hidden ones too, except
/// the current mapping.
List<PickerGroup<String>> captureAccountPickerGroups(
  AccountHint hint, {
  required List<Account> accounts,
  List<AccountGroup> groups = const [],
  String? currentId,
}) {
  final groupById = {for (final g in groups) g.id: g};
  int groupOrder(Account a) => groupById[a.groupId]?.sortOrder ?? 1 << 30;
  final visible =
      [
        for (final a in accounts)
          if (!a.deleted && (!a.hidden || a.id == currentId)) a,
      ]..sort(
        (a, b) => groupOrder(a) != groupOrder(b)
            ? groupOrder(a).compareTo(groupOrder(b))
            : a.sortOrder.compareTo(b.sortOrder),
      );
  final kinds = switch (hint.kind) {
    AccountKind.card => const {GroupKind.card, GroupKind.debit},
    AccountKind.bank || AccountKind.upi => const {GroupKind.bank, GroupKind.savings, GroupKind.debit},
    AccountKind.wallet => const {GroupKind.wallet},
  };
  final digits = hint.last4;
  bool fits(Account a) =>
      kinds.contains(groupById[a.groupId]?.kind) ||
      (digits != null && (a.name.contains(digits) || (a.note?.contains(digits) ?? false)));
  PickerItem<String> item(Account a) => PickerItem(value: a.id, label: a.name);
  final suggested = [
    for (final a in visible)
      if (fits(a)) item(a),
  ];
  final byGroup = <String, List<PickerItem<String>>>{};
  for (final a in visible) {
    byGroup.putIfAbsent(groupById[a.groupId]?.name ?? 'Other', () => []).add(item(a));
  }
  return [
    if (suggested.isNotEmpty && suggested.length < visible.length)
      PickerGroup(label: suggestedGroupLabel, items: suggested),
    for (final MapEntry(:key, :value) in byGroup.entries) PickerGroup(label: key, items: value),
  ];
}

/// Maps [hint] to an account, or clears it, through F1's two-level picker. [groups] defaults to the ledger's.
Future<void> editCaptureAccountMapping(
  BuildContext context, {
  required AccountHint hint,
  required AccountMapping? current,
  required List<Account> accounts,
  required CaptureRepository repository,
  required int generation,
  List<AccountGroup>? groups,
}) async {
  final custom = (await repository.config()).customSources;
  if (!context.mounted) return;
  // Group names and order come from the ledger when the screen has one (tests may pass accounts only).
  final accountGroups =
      groups ?? context.getInheritedWidgetOfExactType<LedgerScope>()?.notifier?.state.groups ?? const <AccountGroup>[];
  final picked = await showOrbitPickerSheet<_AccountChoice>(
    context,
    tall: true,
    builder: (context, select, close) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, 0, OrbitSpacing.gutter, OrbitSpacing.xs),
          child: Text(
            'For ${describeHint(hint, custom: custom)}',
            key: const ValueKey('capture.mapping.hint'),
            style: OrbitText.dim(context, OrbitText.caption),
          ),
        ),
        Flexible(
          child: OrbitTwoLevelPicker<String>(
            title: 'Account',
            searchHint: 'Search accounts',
            groups: captureAccountPickerGroups(
              hint,
              accounts: accounts,
              groups: accountGroups,
              currentId: current?.accountId,
            ),
            selected: current?.accountId,
            initialGroup: suggestedGroupLabel,
            empty: const PickerEmpty(title: 'No accounts yet'),
            actions: [
              if (current != null)
                IconButton(
                  tooltip: 'Clear mapping',
                  icon: const Icon(Icons.link_off),
                  onPressed: () => select((accountId: null)),
                ),
            ],
            onSelect: (id) => select((accountId: id)),
            onClose: close,
          ),
        ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return;
  final accountId = picked.accountId;
  if (accountId == null) {
    await repository.unmapAccount(hint, expectedGeneration: generation);
  } else {
    await repository.mapAccount(hint, accountId, expectedGeneration: generation);
  }
}

/// "HSBC card ending 4321". A hint from the person's own source uses that source's label.
String describeHint(AccountHint hint, {Map<String, CaptureSource> custom = const {}}) {
  final issuer = hint.issuer.startsWith('custom.')
      ? custom[hint.issuer.substring('custom.'.length)]?.label ?? 'Your source'
      : hint.issuer.toUpperCase();
  final what = switch (hint.kind) {
    AccountKind.card => 'card',
    AccountKind.bank => 'account',
    AccountKind.wallet => 'wallet',
    AccountKind.upi => 'UPI payments',
  };
  return hint.last4 == null ? '$issuer $what' : '$issuer $what ending ${hint.last4}';
}
