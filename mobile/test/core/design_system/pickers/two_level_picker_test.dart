import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/design_system.dart';

import '../../../support/design_host.dart';
import '../../../support/orbit_guidelines.dart';

/// DESIGN-OVERHAUL §3.7 (DO-4 (a)) and §3.8: group chips, then that group's items; type to filter; no
/// autofocus; the keyboard never comes back on a text field after a picker closes.
const _accounts = [
  AccountOption(id: 'every', name: 'Everyday account', currency: 'EUR', group: 'Bank', balanceMinor: 190000),
  AccountOption(id: 'rainy', name: 'Rainy-day savings', currency: 'EUR', group: 'Bank', balanceMinor: 150000),
  AccountOption(id: 'wallet', name: 'Wallet', currency: 'EUR', group: 'Cash', balanceMinor: 4250),
  AccountOption(id: 'visa', name: 'Travel card', currency: 'EUR', group: 'Cards', balanceMinor: -12000),
  AccountOption(id: 'old', name: 'Old savings', currency: 'EUR', group: 'Bank', archived: true),
];

List<PickerGroup<String>> _many() => [
  for (final g in ['Bank', 'Cash', 'Cards', 'Wallets'])
    PickerGroup(
      label: g,
      items: [for (var i = 0; i < 5; i++) PickerItem(value: '$g$i', label: '$g item $i')],
    ),
];

Future<void> _open(WidgetTester tester, Future<Object?> Function(BuildContext) sheet, {Brightness? brightness}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    designHost(
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(onPressed: () => sheet(context), child: const Text('Open')),
          ),
        ),
      ),
      brightness: brightness ?? Brightness.dark,
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the account sheet opens on the current group and a chip switches the list', (tester) async {
    String? picked;
    await _open(
      tester,
      (context) async => picked = await showAccountSelector(context, accounts: _accounts, selectedId: 'wallet'),
    );
    // Level 1: group chips (short list, so "All" is offered); level 2: only Cash.
    for (final chip in ['All', 'Bank', 'Cash', 'Cards']) {
      expect(find.widgetWithText(ChoiceChip, chip), findsOneWidget);
    }
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Cash')).selected, isTrue);
    expect(find.text('Wallet'), findsOneWidget);
    expect(find.text('Everyday account'), findsNothing);
    expect(find.text('Old savings'), findsNothing, reason: 'archived accounts stay hidden');

    await tester.tap(find.widgetWithText(ChoiceChip, 'Bank'));
    await tester.pumpAndSettle();
    expect(find.text('Everyday account'), findsOneWidget);
    expect(find.text('Wallet'), findsNothing);
    await tester.tap(find.text('Rainy-day savings'));
    await tester.pumpAndSettle();
    expect(picked, 'rainy');
  });

  testWidgets('typing filters across all groups and bolds the match; the field is not autofocused', (tester) async {
    await _open(
      tester,
      (context) => showOrbitPickerSheet<String>(
        context,
        tall: true,
        builder: (context, select, close) =>
            OrbitTwoLevelPicker<String>(title: 'Account', groups: _many(), onSelect: select, onClose: close),
      ),
    );
    expect(tester.testTextInput.isVisible, isFalse, reason: 'the keyboard does not open by itself');
    expect(find.widgetWithText(ChoiceChip, 'All'), findsNothing, reason: '20 items: no "All" chip');
    expect(find.text('Bank item 0'), findsOneWidget);
    expect(find.text('Cash item 0'), findsNothing);

    await tester.enterText(find.byType(TextField), 'item 3');
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    final matches = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().endsWith('item 3'));
    expect(matches, findsNWidgets(4), reason: 'one match from each group');
    final span = tester.widget<RichText>(matches.first).text as TextSpan;
    expect(
      span.toPlainText(),
      'Bank item 3',
    );
    expect(
      [
        for (final s in (span.children!.single as TextSpan).children!.cast<TextSpan>())
          if (s.style?.fontWeight == FontWeight.w700) s.text,
      ],
      ['item 3'],
    );
    expect(find.text('Bank'), findsOneWidget, reason: 'search results name their group');
  });

  testWidgets('the item list is at most 60 % of the screen and rows and chips meet the guidelines', (tester) async {
    for (final brightness in Brightness.values) {
      await _open(
        tester,
        brightness: brightness,
        (context) => showOrbitPickerSheet<String>(
          context,
          tall: true,
          builder: (context, select, close) => OrbitTwoLevelPicker<String>(
            title: 'Account',
            groups: [
              PickerGroup(
                label: 'Bank',
                items: [for (var i = 0; i < 30; i++) PickerItem(value: 'b$i', label: 'Bank account $i')],
              ),
              const PickerGroup(
                label: 'Cash',
                items: [PickerItem(value: 'c', label: 'Wallet')],
              ),
            ],
            onSelect: select,
            onClose: close,
          ),
        ),
      );
      final list = tester.getSize(find.byType(ListView));
      expect(list.height, lessThanOrEqualTo(800 * 0.6));
      expect(tester.getSize(find.text('Bank account 0').first).height, lessThan(OrbitDimensions.listRow));
      await expectMeetsOrbitGuidelines(tester);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a group named All selects its own items and search stays above the keyboard', (tester) async {
    await _open(
      tester,
      (context) => showOrbitPickerSheet<String>(
        context,
        tall: true,
        builder: (context, select, close) => OrbitTwoLevelPicker<String>(
          title: 'Account',
          groups: [
            const PickerGroup(
              label: 'All',
              items: [PickerItem(value: 'a', label: 'My account')],
            ),
            PickerGroup(
              label: 'Bank',
              items: [for (var i = 0; i < 10; i++) PickerItem(value: 'b$i', label: 'Bank account $i')],
            ),
          ],
          onSelect: select,
          onClose: close,
        ),
      ),
    );
    expect(find.widgetWithText(ChoiceChip, 'All groups'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    expect(find.text('My account'), findsOneWidget);
    expect(find.text('Bank account 0'), findsNothing);

    await tester.enterText(find.byType(TextField), 'account');
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getBottomLeft(find.byType(ListView)).dy, lessThanOrEqualTo(480));
    expect(find.text('Bank account 0', findRichText: true), findsOneWidget);
  });

  testWidgets('six or fewer items in one group stay a plain titled list', (tester) async {
    await _open(
      tester,
      (context) => showOrbitPickerSheet<String>(
        context,
        builder: (context, select, close) => OrbitTwoLevelPicker<String>(
          title: 'Repeat',
          groups: const [
            PickerGroup(
              label: 'All',
              items: [
                PickerItem(value: 'd', label: 'Daily'),
                PickerItem(value: 'w', label: 'Weekly'),
              ],
            ),
          ],
          onSelect: select,
          onClose: close,
        ),
      ),
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('Repeat'), findsOneWidget);
    expect(find.text('Weekly'), findsOneWidget);
  });

  testWidgets('the category sheet offers Recent first and each group as a chip', (tester) async {
    const categories = [
      CategoryOption(id: 'food', name: 'Food'),
      CategoryOption(id: 'groceries', name: 'Groceries', groupId: 'food'),
      CategoryOption(id: 'coffee', name: 'Coffee', groupId: 'food'),
      CategoryOption(id: 'gifts', name: 'Gifts'),
      CategoryOption(id: 'travel', name: 'Travel'),
      CategoryOption(id: 'train', name: 'Train', groupId: 'travel'),
    ];
    String? picked;
    await _open(
      tester,
      (context) async =>
          picked = await showCategoryPicker(context, categories: categories, recentIds: const ['coffee']),
    );
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Recent')).selected, isTrue);
    expect(find.text('Coffee'), findsOneWidget);
    expect(find.text('Food'), findsWidgets, reason: 'Recent rows show their group');
    final giftsGroup = find.widgetWithText(ChoiceChip, 'Gifts');
    await tester.ensureVisible(giftsGroup);
    await tester.tap(giftsGroup);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OrbitListRow, 'Gifts'));
    await tester.pumpAndSettle();
    expect(picked, 'gifts', reason: 'a group with no categories is its own only item');
  });

  for (final (name, open) in <(String, Future<Object?> Function(BuildContext))>[
    ('picker sheet', (c) => showAccountSelector(c, accounts: _accounts)),
    (
      'category sheet',
      (c) => showCategoryPicker(
        c,
        categories: const [CategoryOption(id: 'a', name: 'A')],
      ),
    ),
    ('Orbit sheet', (c) => showOrbitSheet<void>(c, title: 'Date', builder: (_) => const Text('Body'))),
  ]) {
    testWidgets('closing the $name does not reopen the keyboard on a focused field (§3.8)', (tester) async {
      late BuildContext page;
      await tester.pumpWidget(
        designHost(
          Builder(
            builder: (context) {
              page = context;
              return const Scaffold(
                body: Center(child: TextField(key: ValueKey('title'))),
              );
            },
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('title')));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);

      final result = open(page);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse, reason: 'focus leaves the field before the sheet opens');
      Navigator.of(page).pop();
      await tester.pumpAndSettle();
      await result;
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      final focus = FocusManager.instance.primaryFocus;
      expect(focus?.context?.findAncestorStateOfType<EditableTextState>(), isNull);
    });
  }
}
