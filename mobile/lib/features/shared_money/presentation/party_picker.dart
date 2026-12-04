import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';

/// The label of the chip that holds groups in the party picker.
const partyGroupsLabel = 'Groups';

/// The label of the chip that holds people in the party picker.
const partyPeopleLabel = 'People';

/// People and groups as two-level picker groups (DESIGN-OVERHAUL §3.7, PLAN §18.3 E): a "Groups" chip first
/// (when [groups] is on) holding the groups of shared account [account], then a "People" chip with every person
/// (people are global). Archived people and groups are left out except the current selection. Plain data only:
/// who may be chosen stays with the caller.
List<PickerGroup<String>> partyPickerGroups(
  SourcesSnapshot s, {
  SourceKind? account,
  bool groups = false,
  String? selectedId,
  bool Function(Counterparty c)? where,
}) {
  bool shown(Counterparty c) => (!c.archived || c.id == selectedId) && (where?.call(c) ?? true);
  int byName(Counterparty a, Counterparty b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
  return [
    if (groups)
      PickerGroup(
        label: partyGroupsLabel,
        items: [
          for (final c in [...s.counterparties.where((c) => c.group && c.source == account && shown(c))]..sort(byName))
            PickerItem(value: c.id, label: c.name, supporting: _people(s.membersOf(c.id).length)),
        ],
      ),
    PickerGroup(
      label: partyPeopleLabel,
      items: [
        for (final c in [...s.counterparties.where((c) => !c.group && shown(c))]..sort(byName))
          PickerItem(value: c.id, label: c.name),
      ],
    ),
  ];
}

String _people(int n) => n == 1 ? '1 person' : '$n people';

/// Shows [groups] in F1's two-level picker sheet. Returns the chosen id, or null when closed.
Future<String?> showPartyPicker(
  BuildContext context, {
  required List<PickerGroup<String>> groups,
  String title = 'With',
  String? selectedId,
  PickerEmpty? empty,
}) => showOrbitPickerSheet<String>(
  context,
  tall: true,
  builder: (context, select, close) => OrbitTwoLevelPicker<String>(
    title: title,
    groups: groups,
    selected: selectedId,
    searchHint: 'Search people',
    empty: empty ?? const PickerEmpty(title: 'No people yet'),
    onSelect: select,
    onClose: close,
  ),
);
