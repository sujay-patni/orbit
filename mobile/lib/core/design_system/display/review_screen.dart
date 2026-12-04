import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/theme/theme.dart';

/// One read-only line on a [ReviewScreen]: a label and its value (text or, for amounts, a `MoneyText`).
class ReviewRow {
  const ReviewRow(this.label, {this.text, this.value}) : assert((text == null) != (value == null));

  final String label;
  final String? text;
  final Widget? value;
}

class ReviewSection {
  const ReviewSection(this.title, this.rows);

  final String? title;
  final List<ReviewRow> rows;
}

/// A read-only summary before a consequential save (trades, splits, bulk capture).
class ReviewScreen extends StatelessWidget {
  const ReviewScreen({
    super.key,
    required this.title,
    required this.sections,
    required this.primaryLabel,
    required this.onConfirm,
    this.secondaryLabel,
    this.onSecondary,
    this.note,
  });

  final String title;
  final List<ReviewSection> sections;

  /// A verb: "Save trade", "Add 12 entries".
  final String primaryLabel;
  final VoidCallback? onConfirm;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  /// One short sentence above the actions, for example what cannot be undone.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return OrbitScaffold(
      title: title,
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.s),
        children: [
          for (final section in sections)
            OrbitSection(
              title: section.title,
              children: [
                for (final row in section.rows)
                  MergeSemantics(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: OrbitDimensions.listRow),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                row.label,
                                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ),
                            const SizedBox(width: OrbitSpacing.m),
                            Flexible(
                              flex: 2,
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child:
                                    row.value ??
                                    Text(row.text!, textAlign: TextAlign.end, style: theme.textTheme.bodyLarge),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
              child: Text(note!, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
            ),
        ],
      ),
      bottomBar: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.gutter),
        child: Row(
          children: [
            if (secondaryLabel != null) ...[
              Expanded(
                child: OrbitButton.secondary(label: secondaryLabel!, onPressed: onSecondary),
              ),
              const SizedBox(width: OrbitSpacing.m),
            ],
            Expanded(
              child: OrbitButton.primary(label: primaryLabel, onPressed: onConfirm),
            ),
          ],
        ),
      ),
    );
  }
}
