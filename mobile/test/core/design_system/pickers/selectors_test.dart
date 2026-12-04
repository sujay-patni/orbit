import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/pickers/selectors.dart';

import '../../../support/design_host.dart';
import '../../../support/orbit_guidelines.dart';

const _accounts = [
  AccountOption(id: 'cash', name: 'Cash', currency: 'EUR', group: 'Cash', balanceMinor: 4250),
  AccountOption(id: 'bank', name: 'Bank', currency: 'EUR', group: 'Bank', balanceMinor: 123456789),
  AccountOption(id: 'closed', name: 'Closed', currency: 'EUR', group: 'Bank', archived: true),
];

void main() {
  testWidgets('selector field shows a placeholder, opens the account sheet and reports the pick', (tester) async {
    String? value;
    await tester.pumpWidget(
      designHost(
        StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: SelectorField<String>(
              label: 'Account',
              value: value,
              display: (id) => _accounts.firstWhere((a) => a.id == id).name,
              pick: (context) => showAccountSelector(context, accounts: _accounts, selectedId: value),
              onChanged: (id) => setState(() => value = id),
              error: value == null ? 'Choose an account' : null,
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Account, Choose'), findsOneWidget);
    expect(find.bySemanticsLabel('Choose an account'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Account, Choose'));
    await tester.pumpAndSettle();
    expect(find.text('Closed'), findsNothing, reason: 'archived accounts are hidden');
    expect(find.text('EUR 1,234,567.89'), findsOneWidget);
    await tester.tap(find.text('Bank').last);
    await tester.pumpAndSettle();
    expect(value, 'bank');
    expect(find.bySemanticsLabel('Account, Bank'), findsOneWidget);
    expect(find.bySemanticsLabel('Choose an account'), findsNothing);
  });

  testWidgets('pickers show the prerequisite empty state instead of a blank list', (tester) async {
    var created = 0;
    await tester.pumpWidget(
      designHost(
        Scaffold(
          body: AccountSelectorBody(
            accounts: const [],
            onSelect: (_) {},
            onClose: () {},
            empty: PickerEmpty(
              title: 'You need a broker account first',
              actionLabel: 'Add account',
              onAction: () => created++,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Add account'));
    expect(created, 1);
  });

  testWidgets('party selector lists people then groups and meets guidelines in both themes', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final brightness in Brightness.values) {
      final picks = <String>[];
      await tester.pumpWidget(
        designHost(
          Scaffold(
            body: PartySelectorBody(
              parties: const [
                PartyOption(id: 'trip', name: 'Trip', kind: PartyKind.group, detail: '3 people'),
                PartyOption(id: 'alex', name: 'Alex', kind: PartyKind.person),
              ],
              selectedId: 'alex',
              onSelect: picks.add,
              onClose: () {},
            ),
          ),
          brightness: brightness,
          textScale: 2,
        ),
      );
      expect(tester.getTopLeft(find.text('People')).dy, lessThan(tester.getTopLeft(find.text('Groups')).dy));
      await expectMeetsOrbitGuidelines(tester);
      await tester.tap(find.text('Trip'));
      expect(picks, ['trip']);
    }
  });
}
