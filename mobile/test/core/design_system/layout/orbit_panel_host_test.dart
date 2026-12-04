import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_controller.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_keypad.dart';
import 'package:orbit/core/design_system/layout/orbit_panel_host.dart';
import 'package:orbit/core/design_system/pickers/category_picker.dart';

import '../../../support/design_host.dart';

const _categories = [
  CategoryOption(id: 'food', name: 'Food'),
  CategoryOption(id: 'a', name: 'Groceries', groupId: 'food'),
  CategoryOption(id: 'b', name: 'Coffee', groupId: 'food'),
];

/// A phone-height entry form: type tabs and Date at the top, more fields below.
class _Form extends StatelessWidget {
  const _Form({required this.amount, required this.picked});

  final AmountController amount;
  final List<String?> picked;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: OrbitPanelHost(
      child: ListView(
        children: [
          const SizedBox(key: ValueKey('tabs'), height: 48, child: Text('Expense  Income  Transfer')),
          const SizedBox(key: ValueKey('date'), height: 56, child: Text('Date')),
          Builder(
            builder: (field) => SizedBox(
              key: const ValueKey('amount'),
              height: 56,
              child: TextButton(
                onPressed: () => OrbitPanelHost.of(field).show<void>(
                  (context, select, close) => AmountKeypad(
                    controller: amount,
                    currency: const CurrencyOption('EUR', '€'),
                    onClose: close,
                    onDone: close,
                  ),
                  anchor: field,
                ),
                child: const Text('Amount'),
              ),
            ),
          ),
          for (var i = 0; i < 8; i++) SizedBox(height: 56, child: Text('Field $i')),
          Builder(
            builder: (field) => SizedBox(
              key: const ValueKey('category'),
              height: 56,
              child: TextButton(
                onPressed: () async => picked.add(
                  await OrbitPanelHost.of(field).show<String>(
                    (context, select, close) =>
                        CategoryPickerBody(categories: _categories, onSelect: select, onClose: close),
                    anchor: field,
                  ),
                ),
                child: const Text('Category'),
              ),
            ),
          ),
          const OrbitPanelSpacer(),
        ],
      ),
    ),
  );
}

void main() {
  setUp(() {});

  Future<(AmountController, List<String?>)> pumpForm(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final amount = AmountController(initialMinor: 1250);
    addTearDown(amount.dispose);
    final picked = <String?>[];
    await tester.pumpWidget(designHost(_Form(amount: amount, picked: picked)));
    return (amount, picked);
  }

  testWidgets('a visible field: the panel overlays the form and nothing above it moves', (tester) async {
    final (amount, _) = await pumpForm(tester);
    final tabs = tester.getRect(find.byKey(const ValueKey('tabs')));
    final date = tester.getRect(find.byKey(const ValueKey('date')));
    final field = tester.getRect(find.byKey(const ValueKey('amount')));

    await tester.tap(find.text('Amount'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(tester.getRect(find.byKey(const ValueKey('tabs'))), tabs);
    expect(tester.getRect(find.byKey(const ValueKey('date'))), date);
    expect(tester.getRect(find.byKey(const ValueKey('amount'))), field, reason: 'not covered, so no scroll');

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsNothing);
    expect(amount.text, '12.50');
    expect(tester.getRect(find.byKey(const ValueKey('tabs'))), tabs);
    expect(tester.getRect(find.byKey(const ValueKey('date'))), date);
  });

  testWidgets('a covered field scrolls just above the panel; closing keeps the offset', (tester) async {
    final (_, picked) = await pumpForm(tester);
    await tester.tap(find.text('Category'));
    await tester.pumpAndSettle();
    final host = tester.state<OrbitPanelHostState>(find.byType(OrbitPanelHost));
    final panelTop = 720 - host.obscuredHeight.value;
    final field = tester.getRect(find.byKey(const ValueKey('category')));
    expect(field.bottom, moreOrLessEquals(panelTop - OrbitPanelHost.fieldGap));

    await tester.tap(find.text('Food'));
    await tester.pump();
    await tester.tap(find.text('Coffee'));
    await tester.pumpAndSettle();
    expect(picked, ['b']);
    expect(tester.getRect(find.byKey(const ValueKey('category'))), field, reason: 'closing does not jump');
    expect(host.spacerHeight.value, greaterThan(0));

    // Scrolling back releases the retained space.
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(host.spacerHeight.value, 0);
  });

  testWidgets('system Back closes the panel before leaving the page; a new panel replaces the old one', (
    tester,
  ) async {
    final (_, picked) = await pumpForm(tester);
    await tester.tap(find.text('Category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Amount'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(picked, [null], reason: 'the replaced picker completes without a selection');
    expect(find.text('Done'), findsOneWidget);

    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(find.text('Done'), findsNothing);
    expect(find.text('Amount'), findsOneWidget);
  });
}
