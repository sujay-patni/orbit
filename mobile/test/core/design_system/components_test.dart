import 'package:flutter/material.dart' hide Flow;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

void main() {
  test('chart scale, shares and axis labels match reference values', () {
    final s = chartScale([120000, -30000]);
    expect((s.min, s.max, s.step), (-50000.0, 150000.0, 50000.0));
    expect(chartScale([]).step, 0.5); // raw = 1/3 → unit 0.1 → 5 × 0.1
    expect(chartShares([300, -100, 100]), [0.75, 0.0, 0.25]);
    expect([axisLabel(150000000), axisLabel(250000), axisLabel(5000), axisLabel(-0.0)], ['1.5m', '2.5k', '50', '0']);
    expect(s.barRange(0), (0.75, 0.75));
  });

  test('repeat summary: date order, distinct names, signed per-currency totals, transfers not counted', () {
    final r = repeatSummary([
      RepeatItem('Rent', LocalDate(2026, 11, 9), TxType.expense, 1000, 'INR'),
      RepeatItem('Salary', LocalDate(2026, 11, 1), TxType.income, 5000, 'INR'),
      RepeatItem('Netflix', LocalDate(2026, 11, 9), TxType.expense, 999, 'USD'),
      RepeatItem('Save', LocalDate(2026, 11, 2), TxType.transfer, 700, 'INR'),
    ])!;
    expect(r.names, ['Salary', 'Save', 'Rent', 'Netflix']);
    expect(r.dates, [LocalDate(2026, 11, 1), LocalDate(2026, 11, 2), LocalDate(2026, 11, 9)]);
    expect(r.totals, [('INR', 4000), ('USD', -999)]);
    expect(repeatSummary([]), isNull);
  });

  testWidgets('OrbitTabStrip in a loose-height Column supports scaling, weights and selection', (tester) async {
    var picked = -1;
    for (final scale in [1.0, 3.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: SizedBox(
                width: 320,
                child: Column(
                  children: [
                    OrbitTabStrip(
                      labels: const ['Holdings', 'Transactions', 'SIP', 'IPO', 'Summary'],
                      selected: 1,
                      weights: const [2, 2, 1, 1, 2],
                      onSelect: (i) => picked = i,
                    ),
                    const Expanded(child: Text('Content')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final targets = find.descendant(of: find.byType(OrbitTabStrip), matching: find.byType(InkWell));
      for (final target in targets.evaluate()) {
        expect(tester.getSize(find.byWidget(target.widget)).height, greaterThanOrEqualTo(48));
      }
      final first = tester.getSize(targets.at(0));
      final third = tester.getSize(targets.at(2));
      expect(first.width, third.width * 2);
      await tester.tap(find.text('IPO'));
      await tester.pump();
      expect(picked, 3);
      expect(tester.takeException(), isNull);
    }
  });

  for (final keyboard in [false, true]) {
    testWidgets('name dialog validation keeps invalid input open (${keyboard ? 'keyboard' : 'OK'})', (tester) async {
      String? result = 'pending';
      final checked = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showNameDialog(
                    c,
                    title: 'Amount',
                    accept: (value) {
                      checked.add(value);
                      return parseMoney(value) != null;
                    },
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(checked, isEmpty);
      expect(find.byType(Dialog), findsOneWidget);
      Future<void> submit() async {
        if (keyboard) {
          await tester.testTextInput.receiveAction(TextInputAction.done);
        } else {
          await tester.tap(find.text('OK'));
        }
        await tester.pumpAndSettle();
      }

      for (final invalid in ['bad', '0', '-1']) {
        await tester.enterText(find.byType(TextField), invalid);
        await tester.pump();
        await submit();
        expect(find.byType(Dialog), findsOneWidget);
        expect(result, 'pending');
      }
      await tester.enterText(find.byType(TextField), ' 12.50 ');
      await tester.pump();
      await submit();
      expect(result, '12.50');
      expect(checked, ['bad', '0', '-1', '12.50']);
      expect(find.byType(Dialog), findsNothing);
    });
  }
  testWidgets('name dialog default still trims names and supports cancel', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showNameDialog(c, title: 'Name');
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' Cash ');
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(result, 'Cash');
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('period picker keeps natural width inside an unconstrained Row', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              PeriodBar(label: 'Nov 2026', onPrev: () {}, onNext: () {}),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(PeriodBar)).width, lessThan(800));
    expect(tester.getSize(find.bySemanticsLabel('Previous')).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(find.bySemanticsLabel('Next')).width, greaterThanOrEqualTo(48));
  });

  testWidgets('TxRow: category/sub, note + account line, tags, amount; hidden amounts mask', (tester) async {
    final s = LedgerView(
      accounts: const [Account(id: 'a', name: 'Cash', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0)],
      categories: const [
        Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false),
        Category(id: 'cafe', name: 'Café', type: TxType.expense, parentId: 'food', sortOrder: 1, archived: false),
      ],
      tags: const [Tag(id: 'trip', name: 'Trip', sortOrder: 0)],
      loaded: true,
    );
    const t = Tx(
      id: 't',
      type: TxType.expense,
      date: 0,
      accountId: 'a',
      amount: 1205,
      categoryId: 'cafe',
      note: 'Coffee',
      tags: 'trip',
      createdAt: 0,
      updatedAt: 0,
    );
    Widget host(bool hidden) => MaterialApp(
      home: AmountPrivacy(
        hidden: hidden,
        enabled: true,
        toggle: () {},
        child: Scaffold(
          body: TxRow(t: t, s: s, onClick: () {}),
        ),
      ),
    );
    await tester.pumpWidget(host(false));
    for (final text in ['Food', 'Café', 'Coffee', 'Cash · #Trip']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.textContaining('12.05'), findsOneWidget);
    await tester.pumpWidget(host(true));
    expect(find.text('••••'), findsOneWidget);
    expect(find.textContaining('12.05'), findsNothing);
  });

  testWidgets('DayHeader fits 360dp at 1x and 3x text, with and without the memo action', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final scale in [1.0, 3.0]) {
      for (final memo in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: const Size(360, 640), textScaler: TextScaler.linear(scale)),
              child: AmountPrivacy(
                hidden: false,
                enabled: true,
                toggle: () {},
                child: Scaffold(
                  body: ListView(
                    children: [
                      // Saturday (badge), two-digit day, wide amounts.
                      DayHeader(
                        day: LocalDate(2026, 11, 28),
                        income: 123456789,
                        expense: 987654321,
                        onMemo: memo ? () {} : null,
                        onClick: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: 'scale $scale memo $memo');
        expect(find.text('28'), findsOneWidget);
        expect(find.text('11.2026'), findsOneWidget);
        if (memo) expect(find.bySemanticsLabel('Add note'), findsOneWidget);
      }
    }
  });
}
