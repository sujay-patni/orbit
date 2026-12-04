@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/design_system.dart';

import '../support/design_host.dart';

/// Image goldens for the shared components in both themes (D10, D12 (c)). Synthetic data only.
///
/// Generated and compared on CI Linux with the bundled Roboto (see THIRD_PARTY_NOTICES.md) and the
/// Material icon font provided by Flutter.
Future<void> _loadFonts() async {
  final roboto = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('test/goldens/fonts/Roboto-$weight.ttf').readAsBytesSync();
    roboto.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await roboto.load();

  final icons = FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

const _categories = [
  CategoryOption(id: 'food', name: 'Food'),
  CategoryOption(id: 'groceries', name: 'Groceries', groupId: 'food'),
  CategoryOption(id: 'coffee', name: 'Coffee', groupId: 'food'),
  CategoryOption(id: 'gifts', name: 'Gifts'),
];

Map<String, Widget Function()> _cases() => {
  'scaffold_section_rows': () => OrbitScaffold(
    title: 'Accounts',
    leading: OrbitLeading.back,
    actions: [OrbitHeaderAction(icon: Icons.add, label: 'Add account', onPressed: () {})],
    body: ListView(
      children: [
        const OrbitSection(
          title: 'Bank',
          children: [
            OrbitListRow(headline: 'Example bank', supporting: 'Savings', trailing: _Money(123456789)),
            OrbitListRow(
              headline: 'Cash',
              trailing: _Money(-4250, tone: MoneyTextTone.expense),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.all(OrbitSpacing.gutter),
          child: OrbitSegmentedControl<int>(
            segments: const [OrbitSegment(0, 'Expense'), OrbitSegment(1, 'Income'), OrbitSegment(2, 'Transfer')],
            selected: 0,
            onChanged: (_) {},
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(OrbitSpacing.gutter),
          child: Row(
            children: [
              Expanded(
                child: OrbitButton.secondary(label: 'Cancel', onPressed: () {}),
              ),
              const SizedBox(width: OrbitSpacing.m),
              Expanded(
                child: OrbitButton.primary(label: 'Save', onPressed: () {}),
              ),
            ],
          ),
        ),
      ],
    ),
  ),
  'amount_keypad_pristine': () => Scaffold(
    body: Align(
      alignment: Alignment.bottomCenter,
      child: AmountKeypad(
        controller: AmountController(initialMinor: 125000),
        currency: const CurrencyOption('EUR', '€'),
        currencies: const [CurrencyOption('EUR', '€'), CurrencyOption('USD', r'$')],
        onCurrency: (_) {},
        onClose: () {},
        onDone: () {},
      ),
    ),
  ),
  'money_field_error': () => Scaffold(
    body: Column(
      children: [
        MoneyField(
          controller: AmountController(),
          label: 'Opening balance',
          currency: const CurrencyOption('EUR', '€'),
          error: 'Enter an amount',
        ),
        MoneyField(
          controller: AmountController(initialMinor: 99900),
          label: 'Fee',
          currency: const CurrencyOption('EUR', '€'),
          keypad: true,
        ),
      ],
    ),
  ),
  'category_picker_groups': () => Scaffold(
    body: CategoryPickerBody(
      categories: _categories,
      recentIds: const ['coffee'],
      selectedId: 'gifts',
      onSelect: (_) {},
      onClose: () {},
    ),
  ),
  'empty_state': () => Scaffold(
    body: EmptyState(
      icon: Icons.account_balance_outlined,
      title: 'No accounts yet',
      message: 'Add an account to start tracking.',
      actionLabel: 'Add account',
      onAction: () {},
    ),
  ),
};

class _Money extends StatelessWidget {
  const _Money(this.minor, {this.tone = MoneyTextTone.neutral});

  final int minor;
  final MoneyTextTone tone;

  @override
  Widget build(BuildContext context) =>
      MoneyText(minor, currency: 'EUR', currencySymbol: '€', format: OrbitFormat.of(context).numbers, tone: tone);
}

void main() {
  setUpAll(_loadFonts);

  for (final MapEntry(key: name, value: build) in _cases().entries) {
    for (final brightness in Brightness.values) {
      testWidgets('$name ${brightness.name}', (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(designHost(build(), brightness: brightness));
        await tester.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('design_system/${name}_${brightness.name}.png'));
      });
    }
  }
}
