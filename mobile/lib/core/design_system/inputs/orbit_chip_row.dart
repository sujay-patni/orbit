import 'package:flutter/material.dart';
import 'package:orbit/core/theme/theme.dart';

/// One choice in an [OrbitChipRow].
@immutable
class OrbitChip<T> {
  const OrbitChip(this.value, this.label);

  final T value;
  final String label;
}

/// Filters or groups as small chips in one horizontally scrolling row (DESIGN-OVERHAUL §2.1 rule 9, §3.7).
///
/// Unselected chips sit on the fill with no border; the selected one takes the accent tint. Each chip is 32 dp
/// tall with a 48 dp touch target.
class OrbitChipRow<T> extends StatelessWidget {
  const OrbitChipRow({
    super.key,
    required this.chips,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
  });

  final List<OrbitChip<T>> chips;
  final T? selected;
  final ValueChanged<T> onSelected;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: [
          for (final (i, chip) in chips.indexed) ...[
            if (i > 0) const SizedBox(width: OrbitSpacing.s),
            ChoiceChip(
              label: Text(chip.label, maxLines: 1),
              selected: chip.value == selected,
              onSelected: (_) => onSelected(chip.value),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              labelStyle: OrbitText.row.copyWith(
                color: chip.value == selected ? scheme.onPrimaryContainer : scheme.onSurface,
                fontWeight: chip.value == selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
