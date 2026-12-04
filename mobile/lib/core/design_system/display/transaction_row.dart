import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/money_text.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/theme/theme.dart';

/// One entry in a list: category mark, title (`Group › Category` or the note), a secondary line
/// (account · time · tags) and the amount on the right.
///
/// [minor] is signed: expenses are negative, so the sign carries the meaning as well as the colour.
class TransactionRow extends StatelessWidget {
  const TransactionRow({
    super.key,
    required this.title,
    required this.minor,
    required this.currency,
    this.subtitle,
    this.tone,
    this.icon = Icons.receipt_long_outlined,
    this.iconColor,
    this.currencySymbol,
    this.onTap,
    this.format,
  });

  final String title;
  final String? subtitle;
  final int minor;
  final String currency;
  final String? currencySymbol;

  /// Defaults to income for positive and expense for negative amounts.
  final MoneyTextTone? tone;
  final IconData icon;

  /// The category colour behind the icon; the theme's container colour when null.
  final Color? iconColor;
  final VoidCallback? onTap;
  final OrbitNumberFormat? format;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final numbers = format ?? OrbitFormat.of(context).numbers;
    final resolvedTone =
        tone ?? (minor < 0 ? MoneyTextTone.expense : (minor > 0 ? MoneyTextTone.income : MoneyTextTone.neutral));
    return OrbitListRow(
      headline: title,
      supporting: subtitle,
      onTap: onTap,
      leading: CircleAvatar(
        radius: OrbitDimensions.rowAvatar / 2,
        backgroundColor: iconColor ?? scheme.secondaryContainer,
        foregroundColor: iconColor == null ? scheme.onSecondaryContainer : _on(iconColor!),
        child: Icon(icon, size: 18),
      ),
      trailing: MoneyText(
        minor,
        currency: currency,
        currencySymbol: currencySymbol,
        format: numbers,
        tone: resolvedTone,
      ),
    );
  }

  static Color _on(Color background) =>
      ThemeData.estimateBrightnessForColor(background) == Brightness.dark ? Colors.white : Colors.black;
}
