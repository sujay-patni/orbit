import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/blocks.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';

Widget _host(
  Widget child, {
  bool hidden = false,
  double scale = 1.0,
  double width = 360,
}) => MaterialApp(
  theme: orbitTheme(),
  home: AmountPrivacy(
    hidden: hidden,
    enabled: true,
    toggle: () {},
    child: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 800),
        textScaler: TextScaler.linear(scale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  ),
);

void main() {
  test('text roles use at least 12 sp and amounts use equal-width digits', () {
    expect(
      [
        OrbitText.screenTitle.fontSize,
        OrbitText.section.fontSize,
        OrbitText.row.fontSize,
        OrbitText.rowSecondary.fontSize,
        OrbitText.caption.fontSize,
        OrbitText.micro.fontSize,
      ],
      [18, 16, 14, 12, 12, 12],
    );
    expect(
      OrbitText.amount.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(
      OrbitText.amountLarge.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(
      [
        OrbitSpacing.xs,
        OrbitSpacing.s,
        OrbitSpacing.m,
        OrbitSpacing.l,
        OrbitSpacing.xl,
      ],
      [4, 8, 12, 16, 24],
    );
  });

  testWidgets(
    'AmountText masks amounts and percentages while hidden; tone colours it',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(
          Column(
            children: [
              AmountText.money(123450, 'INR', tone: OrbitTone.negative),
              AmountText.percent(12.5),
              const Text('3 entries'),
            ],
          ),
        ),
      );
      expect(find.text('₹1,234.50'), findsOneWidget);
      expect(find.text('12.5 %'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('₹1,234.50')).style!.color,
        MoneyColors.expense,
      );

      await tester.pumpWidget(
        _host(
          Column(
            children: [
              AmountText.money(123450, 'INR'),
              AmountText.percent(12.5),
              const Text('3 entries'),
            ],
          ),
          hidden: true,
        ),
      );
      expect(find.text(AmountPrivacy.placeholder), findsNWidgets(2));
      expect(
        find.text('3 entries'),
        findsOneWidget,
        reason: 'counts are never masked',
      );
      expect(find.bySemanticsLabel('Hidden amount'), findsNWidgets(2));
      semantics.dispose();
    },
  );

  testWidgets('states: full and compact, actions fire, errors are announced', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var actions = 0;
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            EmptyState(
              title: 'No expenses in November',
              message: 'Add one to see it here.',
              actionLabel: 'Add expense',
              onAction: () => actions++,
            ),
            ErrorState(
              message: 'Could not read the file',
              onRetry: () => actions++,
              compact: true,
            ),
            const LoadingState(compact: true),
            RefusedNotice(
              message: 'This entry is managed by Splitwise.',
              onDismiss: () => actions++,
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Add expense'));
    await tester.tap(find.text('Try again'));
    await tester.tap(find.byTooltip('Dismiss'));
    expect(actions, 3);
    final notice = tester.getSemantics(find.byType(RefusedNotice));
    expect(
      notice.getSemanticsData().hasAction(SemanticsAction.dismiss),
      isTrue,
    );
    expect(find.bySemanticsLabel('Loading…'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Not saved. This entry is managed by Splitwise.'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('LoadingState without a spinner is static, labelled and settles', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const Column(
          children: [
            LoadingState(label: 'Loading goals…', compact: true, spinner: false),
            LoadingState(label: 'Loading records…', spinner: false),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Loading goals…'), findsOneWidget);
    expect(find.text('Loading records…'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading goals…'), findsOneWidget);
    // The default stays a spinner (existing callers unchanged).
    await tester.pumpWidget(_host(const LoadingState(compact: true)));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Loading…'), findsNothing);
    semantics.dispose();
  });

  testWidgets(
    'SummaryCard: up to three lines, footer, practice variant, body replaces lines',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _host(
          Column(
            children: [
              SummaryCard(
                title: 'Budgets',
                lines: const [
                  SummaryLine(
                    label: 'Food',
                    amount: '₹4,000',
                    note: 'of ₹5,000',
                    tone: OrbitTone.warning,
                  ),
                  SummaryLine(label: 'Travel', amount: '₹900'),
                ],
                footer: const ['Updated today', '2 of 3 accounts'],
                onTap: () => taps++,
              ),
              const SummaryCard(
                title: 'Paper trading',
                practice: true,
                lines: [SummaryLine(label: 'P/L', amount: '₹120')],
              ),
              const SummaryCard(
                title: 'Goals',
                body: LoadingState(compact: true),
              ),
            ],
          ),
          hidden: true,
        ),
      );
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('₹4,000'), findsNothing);
      expect(find.text('of ₹5,000'), findsNothing);
      expect(find.text('Updated today · 2 of 3 accounts'), findsOneWidget);
      expect(find.text(SummaryCard.practiceLabel), findsOneWidget);
      await tester.tap(find.text('Budgets'));
      expect(taps, 1);
      await tester.pumpWidget(
        _host(
          SummaryCard(
            title: 'x',
            lines: List.filled(4, const SummaryLine(label: 'a', amount: 'b')),
          ),
        ),
      );
      expect(tester.takeException(), isA<AssertionError>());
    },
  );

  testWidgets(
    'rows: attention, view all, status chip, change text, label-amount, selectable, action bar',
    (tester) async {
      final log = <String>[];
      var selected = false;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                AttentionRow(
                  text: 'Food is over budget',
                  severity: OrbitTone.negative,
                  onTap: () => log.add('attention'),
                ),
                ViewAllRow(count: 7, onTap: () => log.add('all')),
                const StatusChip('near', tone: OrbitTone.warning),
                const ChangeText(percent: 12.4),
                const ChangeText(percent: -40, upIsGood: true),
                const ChangeText(percent: null),
                const LabelAmountRow(
                  label: 'Short term',
                  amount: '₹1,200',
                  note: 'held under a year',
                ),
                SelectableRow(
                  selected: selected,
                  onChanged: (v) => setState(() => selected = v),
                  child: const Text('Swiggy ₹250'),
                ),
                ActionBar(
                  primaryLabel: 'Approve 2',
                  onPrimary: () => log.add('approve'),
                  secondaryLabel: 'Skip',
                  onSecondary: () => log.add('skip'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('Food is over budget'));
      await tester.tap(find.text('View all (7)'));
      await tester.tap(find.text('Approve 2'));
      await tester.tap(find.text('Skip'));
      await tester.tap(find.text('Swiggy ₹250'));
      await tester.pump();
      expect(log, ['attention', 'all', 'approve', 'skip']);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      expect(find.text('Up 12 % vs last month'), findsOneWidget);
      expect(find.text('Down 40 % vs last month'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Up 12 % vs last month')).style!.color,
        MoneyColors.expense,
        reason: 'spending up is bad',
      );
      expect(
        tester.widget<Text>(find.text('Down 40 % vs last month')).style!.color,
        MoneyColors.expense,
        reason: 'income down is bad',
      );
      expect(find.text('No last month to compare'), findsOneWidget);
      expect(find.text('near'), findsOneWidget);
    },
  );

  testWidgets(
    'ReorderRow exposes Move up / Move down to accessibility; MonthSwitcher disables an end',
    (tester) async {
      final handle = tester.ensureSemantics();
      final moves = <int>[];
      var next = 0;
      await tester.pumpWidget(
        _host(
          Column(
            children: [
              ReorderRow(
                title: 'Budgets',
                shown: true,
                onShown: (_) {},
                onMove: moves.add,
              ),
              MonthSwitcher(
                label: 'October 2026',
                onPrevious: () {},
                onNext: () => next++,
              ),
              const MonthSwitcher(label: 'November 2026'),
            ],
          ),
        ),
      );
      final node = tester.getSemantics(find.byType(ReorderRow));
      final ids = node.getSemanticsData().customSemanticsActionIds!;
      final labels = ids.map((id) => CustomSemanticsAction.getAction(id)!.label).toList();
      expect(labels, containsAll(['Move up', 'Move down']));
      for (final id in ids) {
        tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
          node.id,
          SemanticsAction.customAction,
          id,
        );
      }
      expect(moves..sort(), [-1, 1]);
      await tester.tap(find.byTooltip('Next month').first);
      expect(next, 1);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.chevron_right).last,
            )
            .onPressed,
        isNull,
      );
      handle.dispose();
    },
  );

  testWidgets(
    'ProgressBar: over-limit turns red; today mark and reserved part draw',
    (tester) async {
      await tester.pumpWidget(
        _host(
          const Column(
            children: [
              ProgressBar(value: 1.4, today: 0.5),
              ProgressBar(value: 0.3, reserved: 0.2, tone: OrbitTone.positive),
            ],
          ),
        ),
      );
      final fills = tester.widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(ProgressBar).first,
          matching: find.byType(DecoratedBox),
        ),
      );
      expect(
        fills.map((d) => (d.decoration as BoxDecoration).color),
        contains(MoneyColors.expense),
      );
      expect(
        find.descendant(
          of: find.byType(ProgressBar).first,
          matching: find.byType(ColoredBox),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'blocks lay out at 200 % text on a narrow phone without overflow',
    (tester) async {
      await tester.pumpWidget(
        _host(
          Column(
            children: [
              const SummaryCard(
                title: 'Spending this month',
                lines: [
                  SummaryLine(
                    label: 'Food and dining out',
                    amount: '₹1,23,45,678.90',
                    note: 'of ₹2,00,00,000',
                  ),
                ],
                footer: ['Updated 3 minutes ago'],
              ),
              AttentionRow(
                text: 'Three entries from your bank SMS are waiting for review',
                onTap: () {},
              ),
              const LabelAmountRow(
                label: 'Long term capital gains',
                amount: '₹12,34,567.89',
              ),
              const EmptyState(
                title: 'No entries',
                message: 'Nothing matched this number.',
              ),
              ActionBar(
                primaryLabel: 'Approve all',
                onPrimary: () {},
                secondaryLabel: 'Skip all',
                onSecondary: () {},
              ),
              ReorderRow(
                title: 'Needs attention',
                shown: false,
                onShown: (_) {},
                onMove: (_) {},
              ),
            ],
          ),
          scale: 2.0,
          width: 320,
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
