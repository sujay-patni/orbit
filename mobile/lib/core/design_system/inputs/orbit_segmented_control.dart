import 'package:flutter/material.dart';
import 'package:orbit/core/theme/theme.dart';

class OrbitSegment<T> {
  const OrbitSegment(this.value, this.label, {this.enabled = true});

  final T value;
  final String label;
  final bool enabled;
}

/// Fixed-width Material choices for a single value.
class OrbitSegmentedControl<T> extends StatelessWidget {
  const OrbitSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<OrbitSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  static const _selectionDuration = Duration(milliseconds: 150);

  @override
  Widget build(BuildContext context) => SegmentedButton<T>(
    segments: [
      for (final segment in segments)
        ButtonSegment<T>(
          value: segment.value,
          enabled: segment.enabled,
          label: Text(segment.label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
    ],
    selected: {selected},
    onSelectionChanged: (values) => onChanged(values.single),
    showSelectedIcon: false,
    expandedInsets: EdgeInsets.zero,
    style: SegmentedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.xs),
      tapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      animationDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : _selectionDuration,
    ),
  );
}
