import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/theme/theme.dart' show OrbitText;
import 'package:orbit/features/shared_money/presentation/shared_money_ui.dart';
import 'package:orbit/features/transactions/transactions.dart' show AmountPad;

/// The amount panel Record expense uses (F3's `AmountPad`: one "Amount" header, keypad, calculator), in a plain
/// sheet so the title is not repeated. `AmountPad` re-arms the pristine amount on open (ORB-009). Shared by Record
/// shared money and Assign (0.6 F4 PLAN §18.13) so both type amounts the same way.
Future<void> openSharedAmountPad(
  BuildContext context,
  AmountController controller, {
  required String? currency,
  required String symbol,
}) => withoutFieldFocus(
  () => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(OrbitRadius.large)),
    ),
    builder: (sheet) => SafeArea(
      top: false,
      child: AmountPad(
        controller: controller,
        currencies: [(currency ?? '', symbol)],
        selected: currency ?? '',
        allowNegative: false,
        onDone: () => Navigator.pop(sheet),
        onClose: () => Navigator.pop(sheet),
      ),
    ),
  ),
);

/// The screen's hero (DESIGN-OVERHAUL §3.4): the amount, centred at 28 sp; a tap opens the keypad. [error] sits
/// right under it.
class SharedAmountHero extends StatelessWidget {
  const SharedAmountHero({
    super.key,
    required this.controller,
    required this.currency,
    required this.symbol,
    required this.onTap,
    this.error,
  });

  final AmountController controller;
  final String? currency;
  final String symbol;
  final VoidCallback? onTap;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final minor = controller.valueMinor;
    final prefix = symbol.length > 1 ? '$symbol ' : symbol;
    final shown = minor == null ? '${prefix}0' : '$prefix${sharedNumbers(context, currency ?? '').formatMinor(minor)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.m, OrbitSpacing.gutter, 0),
          child: Semantics(
            button: true,
            label: 'Amount, ${minor == null ? 'empty' : shown}',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey('amount-hero'),
              borderRadius: BorderRadius.circular(OrbitRadius.small),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: OrbitDimensions.listRow),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      shown,
                      maxLines: 1,
                      style: OrbitText.displayFigure.copyWith(
                        color: minor == null ? scheme.onSurfaceVariant : scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (error case final error?)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
              child: ValidationMessage(error),
            ),
          ),
      ],
    );
  }
}
