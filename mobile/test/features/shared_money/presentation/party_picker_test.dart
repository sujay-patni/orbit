import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/party_picker.dart';

import '../../../support/design_host.dart';

/// DESIGN-OVERHAUL §3.7 for F4: the party picker is F1's two-level picker: the shared account's Groups, then
/// People (global, PLAN §18.3 E).
const _snapshot = SourcesSnapshot(
  counterparties: [
    Counterparty(id: 'a', name: 'Friend A'),
    Counterparty(id: 'b', name: 'Friend B'),
    Counterparty(id: 'gone', name: 'Old friend', archived: true),
    Counterparty(id: 'k1', name: 'Flatmate K'),
    Counterparty(id: 'k2', name: 'Friend K'),
    Counterparty(id: 'trip', source: SourceKind.splitkaro, name: 'Trip', group: true),
    Counterparty(id: 'flat', source: SourceKind.borrow, name: 'Other account group', group: true),
  ],
  members: [
    GroupMember(groupId: 'trip', counterpartyId: 'a'),
    GroupMember(groupId: 'trip', counterpartyId: 'b'),
  ],
);

Future<void> _open(WidgetTester t, Future<Object?> Function(BuildContext) sheet) async {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    designHost(
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(onPressed: () => sheet(context), child: const Text('Open')),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Open'));
  await t.pumpAndSettle();
}

void main() {
  test('the account\'s groups first, then every person; archived and other accounts\' groups left out', () {
    final groups = partyPickerGroups(_snapshot, account: SourceKind.splitkaro, groups: true);
    expect([for (final g in groups) g.label], [partyGroupsLabel, partyPeopleLabel]);
    expect([for (final i in groups[0].items) (i.label, i.supporting)], [('Trip', '2 people')]);
    expect([for (final i in groups[1].items) i.label], ['Flatmate K', 'Friend A', 'Friend B', 'Friend K']);
    // The current selection stays even when archived.
    final kept = partyPickerGroups(_snapshot, account: SourceKind.splitkaro, selectedId: 'gone');
    expect([for (final i in kept.single.items) i.value], ['k1', 'a', 'b', 'k2', 'gone']);
    expect(kept.any((g) => g.label == partyGroupsLabel), isFalse, reason: 'no Groups chip unless asked');
  });

  testWidgets('the sheet shows Groups and People chips, opens on the current person and searches across both', (
    t,
  ) async {
    String? picked;
    await _open(
      t,
      (context) async => picked = await showPartyPicker(
        context,
        selectedId: 'k1',
        groups: partyPickerGroups(_snapshot, account: SourceKind.splitkaro, groups: true, selectedId: 'k1'),
      ),
    );
    expect(t.testTextInput.isVisible, isFalse, reason: 'the search field is not autofocused');
    for (final chip in ['All', partyGroupsLabel, partyPeopleLabel]) {
      expect(find.widgetWithText(ChoiceChip, chip), findsOneWidget, reason: chip);
    }
    expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, partyPeopleLabel)).selected, isTrue);
    expect(find.text('Flatmate K'), findsOneWidget);
    expect(find.text('Trip'), findsNothing);

    await t.tap(find.widgetWithText(ChoiceChip, partyGroupsLabel));
    await t.pumpAndSettle();
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('2 people'), findsOneWidget);
    expect(find.text('Other account group'), findsNothing);
    expect(find.text('Flatmate K'), findsNothing);

    await t.enterText(find.byType(TextField), 'friend');
    await t.pumpAndSettle();
    final matches = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().startsWith('Friend '));
    expect(matches, findsNWidgets(3), reason: 'Friend A, B and K');
    await t.tap(find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == 'Friend K'));
    await t.pumpAndSettle();
    expect(picked, 'k2');
  });
}
