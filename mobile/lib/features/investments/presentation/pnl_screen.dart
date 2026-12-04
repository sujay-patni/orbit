/// F8 "Profit and loss" screen over `InvestmentPnl.summary`, one Indian financial year (April–March)
/// at a time. Not registered as a route until R1 approves `pnl_routes.dart` (wave 36 proposal).
library;

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/data/report/investment_pnl.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/features/investments/presentation/pnl_widgets.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

const pnlRoute = 'investments/pnl';

/// `investments/pnl/sale/{id}` for [InvestmentPnlSale.saleId].
String pnlSaleRoute(String saleId) => 'investments/pnl/sale/${Uri.encodeComponent(saleId)}';

/// The financial year (1 Apr – 31 Mar) that contains [d], as its start year.
int financialYearOf(LocalDate d) => d.month >= 4 ? d.year : d.year - 1;

/// "FY 2026-27".
String financialYearLabel(int startYear) => 'FY $startYear-${((startYear + 1) % 100).toString().padLeft(2, '0')}';

class PnlScreen extends StatefulWidget {
  const PnlScreen({super.key, this.today});

  /// Test seam; defaults to the device date.
  final LocalDate? today;

  @override
  State<PnlScreen> createState() => _PnlScreenState();
}

class _PnlScreenState extends State<PnlScreen> {
  late int year = financialYearOf(widget.today ?? LocalDate.today());

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final s = LedgerScope.of(context).state;
      final names = {for (final i in view.snapshot.instruments) i.id: i.name};
      final pnl = view.ready
          ? InvestmentPnl.summary(
              view.snapshot,
              orbitData(s),
              LocalDate(year, 4, 1),
              LocalDate(year + 1, 3, 31),
            )
          : null;
      return InvestmentPage(
        route: pnlRoute,
        title: 'Profit and loss',
        child: InvestmentLoading(
          view: view,
          child: ListView(
            key: const PageStorageKey('investment-pnl'),
            children: [
              Center(
                child: PeriodBar(
                  label: financialYearLabel(year),
                  onPrev: () => setState(() => year--),
                  onNext: () => setState(() => year++),
                ),
              ),
              switch (pnl) {
                null => const LoadingState(compact: true),
                InvestmentPnlUnavailable(:final reason) => ErrorState(
                  message: reason,
                  compact: true,
                ),
                final InvestmentPnlReady r =>
                  r.sales.isEmpty && r.bookedCharges.isEmpty && r.adjustments.isEmpty
                      ? const EmptyState(
                          title: 'Nothing sold this year',
                          compact: true,
                        )
                      : PnlSummaryView(
                          r,
                          onSale: (sale) => navigate(context, pnlSaleRoute(sale.saleId)),
                          nameOf: (id) => names[id] ?? 'Investment',
                        ),
              },
            ],
          ),
        ),
      );
    },
  );
}

/// One sale, found by [InvestmentPnlSale.saleId] across all dates.
class PnlSaleScreen extends StatelessWidget {
  const PnlSaleScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final s = LedgerScope.of(context).state;
      final pnl = view.ready
          ? InvestmentPnl.summary(
              view.snapshot,
              orbitData(s),
              LocalDate(1900, 1, 1),
              LocalDate(9999, 12, 31),
            )
          : null;
      final sale = pnl is InvestmentPnlReady ? pnl.sales.where((x) => x.saleId == id).firstOrNull : null;
      final name = sale == null
          ? null
          : view.snapshot.instruments.where((i) => i.id == sale.instrumentId).firstOrNull?.name;
      return InvestmentPage(
        route: pnlSaleRoute(id),
        title: name ?? 'Sale',
        child: InvestmentLoading(
          view: view,
          child: ListView(
            key: const PageStorageKey('investment-pnl-sale'),
            children: [
              switch (pnl) {
                null => const LoadingState(compact: true),
                InvestmentPnlUnavailable(:final reason) => ErrorState(
                  message: reason,
                  compact: true,
                ),
                InvestmentPnlReady() when sale == null => const EmptyState(
                  title: 'This sale no longer exists',
                  compact: true,
                ),
                InvestmentPnlReady() => PnlSaleView(sale!),
              },
              if (sale?.tradeId case final t?)
                ListTile(
                  title: const Text('Open the trade'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => navigate(context, tradeRoute(t)),
                ),
            ],
          ),
        ),
      );
    },
  );
}
