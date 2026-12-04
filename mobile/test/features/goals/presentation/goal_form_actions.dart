import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/inputs/amount/money_field.dart';
import 'package:orbit/core/design_system/pickers/selectors.dart';

const _dateLabels = {
  'Target date (optional)': 'By',
  'Next monthly contribution date': 'Monthly from',
  'Suggest from (optional)': 'Suggest from',
  'Suggest through (optional)': 'Suggest through',
  'Refill by (optional)': 'Refill by',
};

const _kindLabels = {'Savings goal', 'Recurring cost', 'One-off purchase', 'Emergency fund'};

Finder goalFormControl(String label) {
  if (_dateLabels[label] case final dateLabel?) return find.widgetWithText(OrbitListRow, dateLabel);
  if (label.startsWith('Target amount') || label.startsWith('Reserve from')) {
    return find.descendant(
      of: find.byWidgetPredicate((w) => w is MoneyField && w.label == label),
      matching: find.byType(TextField),
    );
  }
  return find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == label);
}

Finder goalSelector(String label) => find.byWidgetPredicate((w) => w is SelectorField<String> && w.label == label);

String? goalSelected(WidgetTester tester, String label) =>
    tester.widget<SelectorField<String>>(goalSelector(label)).value;

Future<void> tapGoalControl(WidgetTester tester, String label) async {
  final String? selector = switch (label) {
    final kind when _kindLabels.contains(kind) => 'Type',
    'INR' || 'USD' => 'Currency',
    _ => null,
  };
  if (selector != null && goalSelector(selector).evaluate().isNotEmpty) {
    await tester.ensureVisible(goalSelector(selector));
    await tester.pumpAndSettle();
    await tester.tap(goalSelector(selector));
    await tester.pumpAndSettle();
  } else if (const {'Edit', 'Archive', 'Reopen', 'Report'}.contains(label)) {
    final menu = find.byType(PopupMenuButton<OrbitRowAction>);
    if (menu.evaluate().isNotEmpty) {
      await tester.ensureVisible(menu.first);
      await tester.pumpAndSettle();
      await tester.tap(menu.first);
      await tester.pumpAndSettle();
    }
  }
  final labels = find.text(label);
  if (labels.evaluate().isEmpty && find.byType(Scrollable).evaluate().isNotEmpty) {
    final scroll = find.byType(Scrollable).first;
    await tester.drag(scroll, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(labels, 150, scrollable: scroll);
  }
  final choice = labels.last;
  await Scrollable.ensureVisible(tester.element(choice), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(choice);
}

Future<void> enterGoalField(WidgetTester tester, String label, String text) async {
  final control = goalFormControl(label);
  await tester.ensureVisible(control);
  await tester.pumpAndSettle();
  if (!_dateLabels.containsKey(label)) {
    await tester.enterText(control, text);
    await tester.pumpAndSettle();
    return;
  }
  if (text.isEmpty) {
    final menu = find.descendant(of: control, matching: find.byType(PopupMenuButton<OrbitRowAction>));
    if (menu.evaluate().isEmpty) return;
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear date'));
    await tester.pumpAndSettle();
    return;
  }
  await tester.tap(find.descendant(of: control, matching: find.text(_dateLabels[label]!)));
  await tester.pumpAndSettle();
  final dialog = find.byType(DatePickerDialog);
  final tooltip = MaterialLocalizations.of(tester.element(dialog)).inputDateModeButtonLabel;
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
  final input = find.descendant(of: dialog, matching: find.byType(TextField));
  final segments = text.split('-');
  final value = segments.length == 3 ? '${segments[1]}/${segments[2]}/${segments[0]}' : text;
  await tester.enterText(input, value);
  await tester.tap(find.descendant(of: dialog, matching: find.text('OK')));
  await tester.pumpAndSettle();
  if (DateTime.tryParse(text) == null || text == '2030-02-30') {
    expect(dialog, findsOneWidget);
    await tester.tap(find.descendant(of: dialog, matching: find.text('Cancel')));
    await tester.pumpAndSettle();
  } else {
    expect(dialog, findsNothing);
  }
}

void expectGoalDate(WidgetTester tester, String label, DateTime? date) {
  final row = goalFormControl(label);
  final context = tester.element(row);
  expect(
    tester.widget<Text>(find.descendant(of: row, matching: find.byType(Text)).last).data,
    date == null ? 'Optional' : MaterialLocalizations.of(context).formatMediumDate(date),
  );
}
