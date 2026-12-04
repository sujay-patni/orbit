// F3 (ORB-006, PLAN §14 F-1): the Amount and Fees rows in the 0.5 style — 14 sp in the entry type's colour — but
// always on one line and grouped (shrinking to 80 %, then keeping the last digits), with the 0.5 "+ Fees" chip in
// a fixed slot at the row's right edge. The amount yields width to the chip, never the other way round.
import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/theme/theme.dart' show OrbitText;
import 'package:orbit/features/transactions/presentation/entry/entry_controller.dart';
import 'package:orbit/features/transactions/presentation/entry/entry_validation.dart' show EntryMessages;
import 'package:orbit/features/transactions/presentation/entry/form/entry_field_row.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show TxType;
import 'package:orbit/shared/ledger/domain/money.dart' show symbol;

/// The 0.5 type colours: income and expense from the money tokens, transfers in the normal text colour.
MoneyTextTone entryTone(String type) => switch (type) {
  TxType.income => MoneyTextTone.income,
  TxType.expense => MoneyTextTone.expense,
  _ => MoneyTextTone.neutral,
};

Color entryTypeColor(BuildContext context, String type) {
  final tokens = OrbitTokens.of(context);
  return switch (type) {
    TxType.income => tokens.income,
    TxType.expense => tokens.expense,
    _ => Theme.of(context).colorScheme.onSurface,
  };
}

String entryRateLabel(double rate) {
  var t = rate.toStringAsFixed(4);
  if (t.contains('.')) t = t.replaceFirst(RegExp(r'\.?0+$'), '');
  return t;
}

/// The expression being typed, grouped for display, on one line.
class _LiveExpression extends StatelessWidget {
  const _LiveExpression({required this.symbol, required this.expression, required this.format, required this.color});

  final String symbol, expression;
  final OrbitNumberFormat format;
  final Color color;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Text(
      expression.isEmpty ? '' : '$symbol ${format.formatExpression(expression)}',
      key: const ValueKey('entry-live-expression'),
      maxLines: 1,
      softWrap: false,
      style: OrbitText.amount.copyWith(color: color),
    ),
  );
}

class EntryAmountRow extends StatelessWidget {
  const EntryAmountRow({super.key, required this.c, required this.format, required this.accent, this.error});

  final EntryController c;
  final OrbitNumberFormat format;
  final Color accent;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final d = c.d, acct = c.accountCurrency, currency = d.currency ?? acct, minor = c.amountMinor;
    final active = c.panel == EntryPanel.amount;
    final Widget value;
    if (active || (minor == null && d.expr.isNotEmpty)) {
      value = _LiveExpression(
        symbol: symbol(currency),
        expression: d.expr,
        format: format,
        color: entryTypeColor(context, d.type),
      );
    } else if (minor != null) {
      value = MoneyText(
        minor,
        currency: currency,
        currencySymbol: '${symbol(currency)} ',
        format: format,
        tone: entryTone(d.type),
        alignment: AlignmentDirectional.centerStart,
      );
    } else {
      value = const SizedBox.shrink();
    }
    final fees = c.feesAllowed && d.feeExpr == null;
    return EntryFieldRow(
      label: 'Amount',
      semanticValue: minor == null
          ? (d.expr.isEmpty ? 'Not entered' : d.expr)
          : '$currency ${format.formatMinor(minor)}',
      value: value,
      active: active,
      accent: accent,
      error: error,
      onTap: () => c.openPanel(EntryPanel.amount),
      trailing: fees
          ? Padding(
              padding: const EdgeInsetsDirectional.only(start: OrbitSpacing.s),
              child: ActionChip(
                key: const ValueKey('entry-fees-button'),
                // A 32 dp chip with a 48 dp target (D-F3-12).
                materialTapTargetSize: MaterialTapTargetSize.padded,
                avatar: const Icon(Icons.add, size: 14),
                label: const Text('Fees', maxLines: 1, softWrap: false, style: OrbitText.row),
                onPressed: () => c.openPanel(EntryPanel.fee),
              ),
            )
          : null,
    );
  }
}

/// The 0.5 "Exchange rate" line under the amount; it also carries the converted amount (F-1), so the Amount row
/// has room for "+ Fees".
class EntryExchangeLine extends StatelessWidget {
  const EntryExchangeLine({super.key, required this.c, required this.format});

  final EntryController c;
  final OrbitNumberFormat format;

  @override
  Widget build(BuildContext context) {
    final d = c.d, acct = c.accountCurrency, minor = c.amountMinor;
    final rate = 'Exchange rate: ${entryRateLabel(c.s.rate(d.currency!, acct))}';
    final converted = minor == null
        ? null
        : '≈ ${symbol(acct)} ${format.formatMinor(c.s.convert(minor, d.currency!, acct))}';
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: EntryFieldRow.valueStart(context),
        top: OrbitSpacing.xs,
        bottom: OrbitSpacing.xs,
      ),
      child: Text(
        converted == null ? rate : '$converted · $rate',
        key: const ValueKey('entry-exchange-line'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: OrbitText.caption.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}

class EntryFeeRow extends StatelessWidget {
  const EntryFeeRow({super.key, required this.c, required this.format, required this.accent, this.error});

  final EntryController c;
  final OrbitNumberFormat format;
  final Color accent;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = c.d, acct = c.accountCurrency;
    final active = c.panel == EntryPanel.fee;
    final stale = c.staleFee;
    final minor = c.feeMinor;
    final Widget value;
    if (active) {
      value = _LiveExpression(symbol: symbol(acct), expression: c.fee.text, format: format, color: scheme.onSurface);
    } else if (stale) {
      value = _LiveExpression(
        symbol: symbol(d.feeCurrency!),
        expression: d.feeExpr!,
        format: format,
        color: scheme.error,
      );
    } else if (minor != null && minor != 0) {
      value = MoneyText(
        minor,
        currency: acct,
        currencySymbol: '${symbol(acct)} ',
        format: format,
        alignment: AlignmentDirectional.centerStart,
      );
    } else {
      value = const SizedBox.shrink();
    }
    return EntryFieldRow(
      label: 'Fees',
      semanticValue: stale
          ? '${d.feeCurrency} ${d.feeExpr}'
          : minor == null || minor == 0
          ? 'Not entered'
          : '$acct ${format.formatMinor(minor)}',
      value: value,
      active: active,
      accent: accent,
      error: error ?? (stale ? EntryMessages.fee(acct) : null),
      onTap: () => c.openPanel(EntryPanel.fee),
      trailing: IconButton(
        tooltip: 'Remove fees',
        iconSize: 18,
        color: scheme.onSurfaceVariant,
        icon: const Icon(Icons.close),
        onPressed: c.removeFee,
      ),
    );
  }
}
