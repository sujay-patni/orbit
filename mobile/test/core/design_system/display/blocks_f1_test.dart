import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/display/help.dart';
import 'package:orbit/core/design_system/display/money_text.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/display/review_screen.dart';
import 'package:orbit/core/design_system/display/transaction_row.dart';
import 'package:orbit/core/design_system/feedback/orbit_snack_bar.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/motion/save_feedback.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/theme/theme.dart';

import '../../../support/design_host.dart';
import '../../../support/orbit_guidelines.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('sections, rows, buttons and help meet guidelines at 360 dp and 200% text ($brightness)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        designHost(
          Scaffold(
            body: ListView(
              children: [
                OrbitSection(
                  title: 'Accounts',
                  trailing: HelpLink(topic: 'accounts', iconOnly: true, onOpen: () {}),
                  children: [
                    const OrbitListRow(headline: 'One line', leading: Icon(Icons.wallet)),
                    OrbitListRow(headline: 'Two lines', supporting: 'Supporting', chevron: true, onTap: () {}),
                    OrbitListRow(
                      headline: 'With menu',
                      supporting: 'Long supporting text that wraps onto a second line on a narrow phone',
                      supportingLines: 2,
                      actions: [OrbitRowAction(label: 'Archive', onSelected: () {}, destructive: true)],
                    ),
                    TransactionRow(
                      title: 'Food › Groceries',
                      subtitle: 'Cash',
                      minor: -2350,
                      currency: 'EUR',
                      onTap: () {},
                    ),
                  ],
                ),
                const InlineHelp('One short sentence of help.'),
                OrbitButton.primary(label: 'Add account', onPressed: () {}),
                OrbitButton.secondary(label: 'Cancel', onPressed: () {}, icon: Icons.close),
                OrbitButton.destructive(label: 'Delete', onPressed: () {}),
                HelpLink(topic: 'accounts', onOpen: () {}),
                EmptyState(
                  icon: Icons.inbox_outlined,
                  title: 'No accounts yet',
                  message: 'Add one to start.',
                  actionLabel: 'Add account',
                  onAction: () {},
                  secondaryActionLabel: 'Learn more',
                  onSecondaryAction: () {},
                ),
              ],
            ),
          ),
          brightness: brightness,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      await expectMeetsOrbitGuidelines(tester);
    });
  }

  testWidgets('list rows use the Material minimum heights for one, two and three lines', (tester) async {
    await tester.pumpWidget(
      designHost(
        const Scaffold(
          body: Column(
            children: [
              OrbitListRow(key: ValueKey(1), headline: 'A'),
              OrbitListRow(key: ValueKey(2), headline: 'A', supporting: 'B'),
              OrbitListRow(key: ValueKey(3), headline: 'A', supporting: 'B', supportingLines: 2),
            ],
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(const ValueKey(1))).height, OrbitDimensions.listRow);
    expect(tester.getSize(find.byKey(const ValueKey(2))).height, OrbitDimensions.listRowSupporting);
    expect(tester.getSize(find.byKey(const ValueKey(3))).height, OrbitDimensions.listRowMultiline);
  });

  testWidgets('destructive buttons are never filled with the accent', (tester) async {
    await tester.pumpWidget(
      designHost(
        Scaffold(
          body: OrbitButton.destructive(label: 'Delete', onPressed: () {}),
        ),
      ),
    );
    expect(find.byType(FilledButton), findsNothing);
    final button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
    final scheme = orbitTheme().colorScheme;
    expect(button.style!.foregroundColor!.resolve({}), scheme.error);
  });

  test('inline help is limited to one short sentence', () {
    expect(() => InlineHelp('x' * (InlineHelp.maxLength + 1)), throwsAssertionError);
  });

  testWidgets('transaction row signs and colours amounts by direction and reads the full value', (tester) async {
    await tester.pumpWidget(
      designHost(
        const Scaffold(
          body: TransactionRow(title: 'Coffee', minor: -350, currency: 'EUR'),
        ),
      ),
    );
    final money = tester.widget<MoneyText>(find.byType(MoneyText));
    expect(money.tone, MoneyTextTone.expense);
    expect(find.bySemanticsLabel(RegExp('EUR −3.50')), findsOneWidget);
  });

  testWidgets('review screen lists sections and confirms with one primary action', (tester) async {
    var confirmed = 0;
    await tester.pumpWidget(
      designHost(
        ReviewScreen(
          title: 'Review trade',
          sections: const [
            ReviewSection('Order', [ReviewRow('Units', text: '12')]),
          ],
          primaryLabel: 'Save trade',
          onConfirm: () => confirmed++,
          secondaryLabel: 'Back',
          onSecondary: () {},
        ),
      ),
    );
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.text('Save trade'));
    expect(confirmed, 1);
    await expectMeetsOrbitGuidelines(tester);
  });

  testWidgets('save feedback: tick overlay, snackbar with Undo, and no delay without animations', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      designHost(
        Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    var finished = false;
    unawaited(SaveFeedback.show(context).then((_) => finished = true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(finished, isFalse);
    await tester.pump(SaveFeedback.tickDuration);
    expect(finished, isTrue);
    expect(find.byIcon(Icons.check), findsNothing);

    var undone = 0;
    await SaveFeedback.show(context, message: 'Entry saved', onUndo: () => undone++);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    expect(undone, 1);
    await tester.pumpAndSettle();

    // F1 PLAN §14: without a tap the Undo bar times out.
    await SaveFeedback.show(context, message: 'Entry saved', onUndo: () => undone++);
    await tester.pumpAndSettle();
    expect(find.text('Entry saved'), findsOneWidget);
    await tester.pump(OrbitSnackBar.actionDuration);
    await tester.pumpAndSettle();
    expect(find.text('Entry saved'), findsNothing);
    expect(undone, 1);

    await tester.pumpWidget(
      designHost(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    await SaveFeedback.show(context);
    await tester.pump();
    expect(find.byIcon(Icons.check), findsNothing);
  });

  test('format scope derives grouping from the base currency', () {
    expect(OrbitNumberFormat.defaultGroupingFor('INR'), OrbitDigitGrouping.indian);
    expect(OrbitNumberFormat.defaultGroupingFor('EUR'), OrbitDigitGrouping.thousands);
    final scope = OrbitFormat.forCurrency(baseCurrency: 'USD', child: const SizedBox());
    expect(scope.numbers, const OrbitNumberFormat(grouping: OrbitDigitGrouping.thousands));
    expect(
      scope.updateShouldNotify(OrbitFormat.forCurrency(baseCurrency: 'INR', child: const SizedBox())),
      isTrue,
    );
  });

  test('system bar icons contrast with each theme', () {
    expect(orbitSystemBarsFor(Brightness.dark).statusBarIconBrightness, Brightness.light);
    expect(orbitSystemBarsFor(Brightness.light).statusBarIconBrightness, Brightness.dark);
    expect(orbitSystemBarsFor(Brightness.light), isA<SystemUiOverlayStyle>());
  });

  test('design system sources have no currency default', () {
    final literal = RegExp(r'''['"]INR['"]''');
    final offenders = [
      for (final file in Directory('lib/core/design_system').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.endsWith('charts.dart') && !file.path.endsWith('components.dart'))
          if (literal.hasMatch(file.readAsStringSync())) file.path,
    ];
    expect(offenders, isEmpty, reason: 'legacy charts.dart and components.dart are tracked in inr_baseline.tsv');
  });
}
