import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/onboarding/presentation/setup_screen.dart' show NumberFormatChoice;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Settings → Number format (F8 owns the value and this sheet; F6 places the Settings row).
Future<void> showNumberFormatSheet(BuildContext context) =>
    showOrbitSheet<void>(context, title: 'Number format', builder: (_) => const _NumberFormatBody());

class _NumberFormatBody extends StatelessWidget {
  const _NumberFormatBody();

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final s = store.state;
    final grouping = OrbitNumberFormat.resolveGrouping(s.settings.digitGrouping, s.mainCurrency);
    final value = grouping == OrbitDigitGrouping.indian ? Settings.groupingIndian : Settings.groupingThousands;
    return Padding(
      padding: const EdgeInsets.all(OrbitSpacing.gutter),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NumberFormatChoice(
            value: value,
            onChanged: (v) => store.updateSettings(s.settings.copyWith(digitGrouping: v)),
          ),
          const SizedBox(height: OrbitSpacing.l),
          Text(
            '${s.mainCurrency} ${OrbitNumberFormat(grouping: grouping).formatMinor(123456700)}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      ),
    );
  }
}
