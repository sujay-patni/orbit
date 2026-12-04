import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/pickers/category_picker.dart';

import '../../../support/design_host.dart';
import '../../../support/orbit_guidelines.dart';

const _categories = [
  CategoryOption(id: 'food', name: 'Food'),
  CategoryOption(id: 'groceries', name: 'Groceries', groupId: 'food'),
  CategoryOption(id: 'coffee', name: 'Coffee', groupId: 'food'),
  CategoryOption(id: 'old', name: 'Old', groupId: 'food', archived: true),
  CategoryOption(id: 'car', name: 'Car'),
  CategoryOption(id: 'fuel', name: 'Fuel', groupId: 'car'),
  CategoryOption(id: 'gifts', name: 'Gifts'),
  CategoryOption(id: 'r1', name: 'R1', groupId: 'car'),
  CategoryOption(id: 'r2', name: 'R2', groupId: 'gifts', archived: true),
];

Future<List<String>> _pump(
  WidgetTester tester, {
  String? selectedId,
  List<String> recents = const [],
  bool grouped = true,
  List<CategoryOption> categories = _categories,
}) async {
  final picks = <String>[];
  await tester.pumpWidget(
    designHost(
      Scaffold(
        body: CategoryPickerBody(
          categories: categories,
          recentIds: recents,
          selectedId: selectedId,
          grouped: grouped,
          onSelect: picks.add,
          onClose: () => picks.add('closed'),
        ),
      ),
    ),
  );
  return picks;
}

void main() {
  test('categoryPath joins group and category', () {
    expect(categoryPath(_categories, 'groceries'), 'Food › Groceries');
    expect(categoryPath(_categories, 'gifts'), 'Gifts');
    expect(categoryPath(_categories, 'missing'), '');
  });

  testWidgets('group with several categories opens step 2; Back returns to groups', (tester) async {
    final picks = await _pump(tester);
    await tester.tap(find.text('Food'));
    await tester.pump();
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Old'), findsNothing, reason: 'archived categories are hidden');
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    expect(find.text('Car'), findsOneWidget);
    await tester.tap(find.text('Food'));
    await tester.pump();
    await tester.tap(find.text('Coffee'));
    expect(picks, ['coffee']);
  });

  testWidgets('a group with no visible categories, or one, is picked in one tap', (tester) async {
    final picks = await _pump(tester);
    await tester.tap(find.text('Gifts'));
    await tester.pump();
    expect(picks, ['gifts']);
    final single = await _pump(
      tester,
      categories: const [
        CategoryOption(id: 'home', name: 'Home'),
        CategoryOption(id: 'rent', name: 'Rent', groupId: 'home'),
      ],
    );
    await tester.tap(find.text('Home'));
    expect(single, ['rent']);
  });

  testWidgets('opening with a selection starts at its group and keeps an archived selection visible', (
    tester,
  ) async {
    await _pump(tester, selectedId: 'old');
    expect(find.text('Old'), findsOneWidget);
    expect(find.text('Food'), findsOneWidget, reason: 'the header shows the group');
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  testWidgets('recents: up to six, newest first, with the group dimmed', (tester) async {
    final picks = await _pump(tester, recents: const ['fuel', 'coffee', 'missing', 'old', 'gifts']);
    expect(find.text('Recent'), findsOneWidget);
    expect(find.byType(ActionChip), findsNWidgets(3));
    await tester.tap(find.byType(ActionChip).first);
    expect(picks, ['fuel']);
    await _pump(tester);
    expect(find.text('Recent'), findsNothing);
  });

  testWidgets('flat grid when subcategories are off', (tester) async {
    final picks = await _pump(tester, grouped: false);
    expect(find.text('Groceries'), findsNothing);
    await tester.tap(find.text('Car'));
    expect(picks, ['car']);
  });

  testWidgets('modal sheet returns the pick and meets guidelines in both themes at 200% text', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final brightness in Brightness.values) {
      String? picked;
      await tester.pumpWidget(
        designHost(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => picked = await showCategoryPicker(
                  context,
                  categories: _categories,
                  recentIds: const ['fuel'],
                  onEditCategories: () {},
                ),
                child: const Text('Open'),
              ),
            ),
          ),
          brightness: brightness,
          textScale: 2,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectMeetsOrbitGuidelines(tester);
      final carGroup = find.widgetWithText(ChoiceChip, 'Car');
      await tester.ensureVisible(carGroup);
      await tester.tap(carGroup);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fuel'));
      await tester.pumpAndSettle();
      expect(picked, 'fuel');
    }
  });
}
