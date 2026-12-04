import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/data/report/investment_pnl.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/report/sell_preview.dart';
import 'package:orbit/features/investments/presentation/pnl_screen.dart';
import 'package:orbit/features/investments/presentation/pnl_widgets.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

import '../domain/report/realised_report_test.dart' as units;
import '../fixture.dart';

int day(String s) => LocalDate.parse(s).startOfDayEpochMs;

Widget host(Widget child, {bool hidden = false}) => MaterialApp(
  home: AmountPrivacy(
    hidden: hidden,
    enabled: true,
    toggle: () {},
    child: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

// Made-up data: two buys, one sale of 15 across both lots.
Book book() => Fixture().run([
  Fixture.units(TradeSide.buy, day('2025-06-10'), '10', '1000', fee: 2000),
  Fixture.units(TradeSide.buy, day('2026-01-15'), '10', '1200', fee: 2400),
  Fixture.units(TradeSide.sell, day('2026-08-20'), '15', '1500', fee: 3000),
]);

void main() {
  test('financial year of a date and its label', () {
    expect(financialYearOf(LocalDate(2026, 3, 31)), 2025);
    expect(financialYearOf(LocalDate(2026, 4, 1)), 2026);
    expect(financialYearLabel(2026), 'FY 2026-27');
    expect(financialYearLabel(2099), 'FY 2099-00');
  });

  testWidgets(
    'sell lot table lists lots oldest first with totals, masks note amounts',
    (tester) async {
      final b = Fixture().run([
        Fixture.units(
          TradeSide.buy,
          day('2025-06-10'),
          '10',
          '1000',
          fee: 2000,
        ),
        Fixture.units(
          TradeSide.buy,
          day('2026-01-15'),
          '10',
          '1200',
          fee: 2400,
        ),
      ]);
      final preview = SellPreview.of(
        b.$1,
        b.$2,
        b.$1.trades.first.instrumentId,
        soldOn: LocalDate(2026, 8, 20),
        quantity: ExactDecimal.parse('15'),
        saleValuePaise: 2250000,
        sellChargesPaise: 3000,
      ) as SellPreviewReady;
      await tester.pumpWidget(host(SellLotTable(preview)));
      expect(find.text('10 bought 10 Jun 2025'), findsOneWidget);
      expect(find.text('5 bought 15 Jan 2026'), findsOneWidget);
      expect(
        find.text('Cost ${money(1000000)} · held 436 days'),
        findsOneWidget,
      );
      expect(find.text(money(preview.grossPaise)), findsOneWidget);
      expect(find.text(money(preview.netPaise)), findsOneWidget);
      expect(preview.grossPaise, 650000);
      expect(find.textContaining('term'), findsNothing);
      expect(find.textContaining('tax'), findsNothing);

      await tester.pumpWidget(host(SellLotTable(preview), hidden: true));
      expect(find.text(money(preview.netPaise)), findsNothing);
      expect(
        find.text('Cost ${AmountPrivacy.placeholder} · held 436 days'),
        findsOneWidget,
      );
    },
  );

  testWidgets('sell lot table explains a quantity above what is held', (
    tester,
  ) async {
    final b = book();
    final preview = SellPreview.of(
      b.$1,
      b.$2,
      b.$1.trades.first.instrumentId,
      soldOn: LocalDate(2026, 9, 1),
      quantity: ExactDecimal.parse('9'),
      saleValuePaise: 100,
    );
    expect(preview, isA<SellPreviewUnavailable>());
    await tester.pumpWidget(host(SellLotTable(preview)));
    expect(find.textContaining('5 held on that date'), findsOneWidget);
  });

  testWidgets(
    'summary shows booked and sale-allocated charges apart, sale rows by name',
    (tester) async {
      final r = InvestmentPnl.summary(
        book().$1,
        book().$2,
        LocalDate(2026, 4, 1),
        LocalDate(2027, 3, 31),
      ) as InvestmentPnlReady;
      InvestmentPnlSale? tapped;
      await tester.pumpWidget(
        host(
          PnlSummaryView(
            r,
            nameOf: (_) => 'Stock A',
            onSale: (s) => tapped = s,
          ),
        ),
      );
      expect(find.text('Booked in this period'), findsOneWidget);
      expect(find.text(money(r.periodLedgerNetPaise!)), findsOneWidget);
      expect(find.text('Charges belonging to these sales'), findsOneWidget);
      expect(find.text(money(-r.saleAllocatedChargesPaise)), findsOneWidget);
      // FY 2026-27 pays only the sale charge, but the sale carries both lots' buy-charge shares.
      expect(r.chargesBookedPaise, 3000);
      expect(r.saleAllocatedChargesPaise, 2000 + 1200 + 3000);
      expect(find.text('Sales (1)'), findsOneWidget);
      await tester.tap(find.text('Stock A'));
      expect(tapped, same(r.sales.single));
      expect(find.text('Other investment entries'), findsNothing);
      expect(find.textContaining('term'), findsNothing);
    },
  );

  testWidgets('missing recorded result shows Not known, never zero', (
    tester,
  ) async {
    final b = units.converted(linked: false);
    final r = InvestmentPnl.summary(
      b.$1,
      b.$2,
      LocalDate(2025, 2, 1),
      LocalDate(2025, 2, 1),
    ) as InvestmentPnlReady;
    expect(r.recordedGrossPaise, isNull);
    await tester.pumpWidget(host(PnlSummaryView(r)));
    expect(
      find.text(PnlSummaryView.unknown),
      findsNWidgets(3),
    ); // gross, booked net, the sale row
    expect(find.text('1 sale(s) have no recorded result'), findsOneWidget);
    // Known zero charges stay zero; only the unknown sale result is 'Not known'.
    expect(find.text(money(0)), findsNWidgets(2));
  });
}
