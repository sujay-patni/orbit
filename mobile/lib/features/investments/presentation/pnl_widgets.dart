/// F8 read-only views over the investment P/L read models (sell preview, period summary).
/// No tax and no holding-term wording: those stay off until the owner signs off the examples.
library;

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/amount_text.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/sections.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/data/report/investment_pnl.dart';
import 'package:orbit/features/investments/domain/report/realised_report.dart';
import 'package:orbit/features/investments/domain/report/sell_preview.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "10 Jun 2025".
String pnlDate(LocalDate d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

String _days(int n) => n == 1 ? '1 day' : '$n days';

/// The lots a sale would use, oldest first, with the totals. Shown under the sell form's preview.
class SellLotTable extends StatelessWidget {
  const SellLotTable(this.preview, {super.key});
  final SellPreview preview;

  @override
  Widget build(BuildContext context) {
    final m = AmountPrivacy.of(context).show;
    return switch (preview) {
      SellPreviewLoading() => const SizedBox.shrink(),
      SellPreviewUnavailable(:final reason, :final availableQuantity) => Text(
        availableQuantity == null ? reason : '$reason (${decimal(availableQuantity)} held on that date)',
        style: OrbitText.dim(context, OrbitText.rowSecondary),
      ),
      final SellPreviewReady r => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Lots sold (oldest first)', style: OrbitText.on(context, OrbitText.row)),
          for (final lot in r.lots) PnlLotRow(lot),
          LabelAmountRow(
            label: 'Profit or loss before charges',
            amount: money(r.grossPaise),
            tone: OrbitTone.bySign(r.grossPaise),
          ),
          LabelAmountRow(
            label: 'Charges',
            note: 'Buying ${m(money(r.buyChargesPaise))} · selling ${m(money(r.sellChargesPaise))}',
            amount: money(-(r.buyChargesPaise + r.sellChargesPaise)),
          ),
          LabelAmountRow(
            label: 'After charges',
            amount: money(r.netPaise),
            tone: OrbitTone.bySign(r.netPaise),
          ),
        ],
      ),
    };
  }
}

class PnlLotRow extends StatelessWidget {
  const PnlLotRow(this.lot, {super.key});
  final RealisedLot lot;

  @override
  Widget build(BuildContext context) => LabelAmountRow(
    label: '${decimal(lot.quantity)} bought ${pnlDate(lot.boughtOn)}',
    note: 'Cost ${AmountPrivacy.of(context).show(money(lot.costPaise))} · held ${_days(lot.daysHeld)}',
    amount: money(lot.grossPaise),
    tone: OrbitTone.bySign(lot.grossPaise),
  );
}

/// The period summary: what was sold, charges paid, and the separate adjustments. Nulls from F8's
/// model stay "Not known"; nothing is filled with zero.
class PnlSummaryView extends StatelessWidget {
  const PnlSummaryView(this.pnl, {super.key, this.onSale, this.nameOf});
  final InvestmentPnlReady pnl;

  /// Investment name for a sale's instrument id; the id's own text is never shown.
  final String Function(String instrumentId)? nameOf;
  final void Function(InvestmentPnlSale sale)? onSale;

  static const unknown = 'Not known';

  String _maybe(int? v) => v == null ? unknown : money(v);
  OrbitTone _tone(int? v) => v == null ? OrbitTone.dim : OrbitTone.bySign(v);

  @override
  Widget build(BuildContext context) {
    final p = pnl;
    final m = AmountPrivacy.of(context).show;
    final charges = p.chargesBookedPaise;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: 'Profit and loss',
          child: Column(
            children: [
              LabelAmountRow(
                label: 'From sales',
                note: p.missingRecordedSaleCount == 0
                    ? null
                    : '${p.missingRecordedSaleCount} sale(s) have no recorded result',
                amount: _maybe(p.recordedGrossPaise),
                tone: _tone(p.recordedGrossPaise),
              ),
              LabelAmountRow(
                label: 'Charges paid in the period',
                note: 'Buying ${m(money(p.buyChargesBookedPaise))} · selling ${m(money(p.sellChargesBookedPaise))}',
                amount: money(-charges),
              ),
              LabelAmountRow(
                label: 'Booked in this period',
                amount: _maybe(p.periodLedgerNetPaise),
                tone: _tone(p.periodLedgerNetPaise),
              ),
              LabelAmountRow(
                label: 'Charges belonging to these sales',
                note: 'For comparison; not taken off above',
                amount: money(-p.saleAllocatedChargesPaise),
                tone: OrbitTone.dim,
              ),
              if (p.differencePaise case final d? when d != 0)
                LabelAmountRow(
                  label: "Orbit's recalculation differs by",
                  amount: money(d),
                  tone: OrbitTone.warning,
                ),
            ],
          ),
        ),
        if (p.contributionPaise != 0 || p.writeOffPaise != 0 || p.ipoDifferencePaise != 0)
          SectionCard(
            title: 'Other investment entries',
            child: Column(
              children: [
                if (p.contributionPaise != 0)
                  LabelAmountRow(
                    label: 'Contributions',
                    amount: money(p.contributionPaise),
                    tone: OrbitTone.bySign(p.contributionPaise),
                  ),
                if (p.writeOffPaise != 0)
                  LabelAmountRow(
                    label: 'Write-offs',
                    amount: money(p.writeOffPaise),
                    tone: OrbitTone.bySign(p.writeOffPaise),
                  ),
                if (p.ipoDifferencePaise != 0)
                  LabelAmountRow(
                    label: 'IPO adjustments',
                    amount: money(p.ipoDifferencePaise),
                    tone: OrbitTone.bySign(p.ipoDifferencePaise),
                  ),
              ],
            ),
          ),
        SectionHeader('Sales (${p.sales.length})'),
        for (final s in p.sales)
          LabelAmountRow(
            label: nameOf?.call(s.instrumentId) ?? 'Sale',
            note:
                '${pnlDate(s.soldOn)} · ${s.unitSale != null
                    ? '${decimal(s.unitSale!.quantity)} units'
                    : s.ipoSale != null
                    ? 'IPO'
                    : 'Redemption'}',
            amount: _maybe(s.recordedGrossPaise),
            tone: _tone(s.recordedGrossPaise),
            onTap: onSale == null ? null : () => onSale!(s),
          ),
      ],
    );
  }
}

/// One sale in full: result, charges and, for units, the lots it used. Never recalculates saved figures.
class PnlSaleView extends StatelessWidget {
  const PnlSaleView(this.sale, {super.key});
  final InvestmentPnlSale sale;

  static const unknown = PnlSummaryView.unknown;
  String _maybe(int? v) => v == null ? unknown : money(v);
  OrbitTone _tone(int? v) => v == null ? OrbitTone.dim : OrbitTone.bySign(v);

  @override
  Widget build(BuildContext context) {
    final s = sale;
    final m = AmountPrivacy.of(context).show;
    final unit = s.unitSale, redemption = s.redemption, ipo = s.ipoSale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: 'Sold ${pnlDate(s.soldOn)}',
          child: Column(
            children: [
              if (unit != null)
                LabelAmountRow(
                  label: 'Quantity',
                  amount: decimal(unit.quantity),
                ),
              if (ipo != null) ...[
                LabelAmountRow(
                  label: 'Quantity',
                  amount: decimal(ipo.quantity),
                ),
                LabelAmountRow(
                  label: 'Sale value',
                  amount: money(ipo.saleValuePaise),
                ),
                LabelAmountRow(
                  label: 'Cost',
                  amount: money(ipo.recordedCostPaise),
                ),
              ],
              if (redemption != null)
                LabelAmountRow(
                  label: 'Sale value',
                  amount: money(redemption.saleValuePaise),
                ),
              LabelAmountRow(
                label: 'Recorded result',
                amount: _maybe(s.recordedGrossPaise),
                tone: _tone(s.recordedGrossPaise),
              ),
              if (unit != null) ...[
                LabelAmountRow(
                  label: "Orbit's recalculation (oldest lots first)",
                  amount: money(unit.recalculatedGrossPaise),
                  tone: OrbitTone.bySign(unit.recalculatedGrossPaise),
                ),
                if (unit.differencePaise case final d? when d != 0)
                  LabelAmountRow(
                    label: 'Difference',
                    amount: money(d),
                    tone: OrbitTone.warning,
                  ),
                LabelAmountRow(
                  label: 'Charges belonging to this sale',
                  note: 'Buying ${m(money(unit.buyChargesPaise))} · selling ${m(money(unit.sellChargesPaise))}',
                  amount: money(
                    -(unit.buyChargesPaise + unit.sellChargesPaise),
                  ),
                ),
                LabelAmountRow(
                  label: 'After charges',
                  amount: _maybe(unit.recordedSaleNetPaise),
                  tone: _tone(unit.recordedSaleNetPaise),
                ),
              ],
              if (redemption != null)
                LabelAmountRow(
                  label: 'Sale charges',
                  amount: money(-redemption.chargesPaise),
                ),
            ],
          ),
        ),
        if (unit != null) ...[
          SectionHeader('Lots used (${unit.lots.length})'),
          for (final lot in unit.lots) PnlLotRow(lot),
        ],
      ],
    );
  }
}
