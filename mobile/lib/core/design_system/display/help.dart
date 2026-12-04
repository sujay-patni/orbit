import 'package:flutter/material.dart';
import 'package:orbit/core/theme/theme.dart';

/// One short sentence of help under a title. Longer help belongs in the Help centre behind a [HelpLink].
class InlineHelp extends StatelessWidget {
  const InlineHelp(this.text, {super.key}) : assert(text.length <= maxLength, 'Inline help is one short sentence.');

  /// DESIGN-STANDARDS §3: at most one short sentence.
  static const maxLength = 120;

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.xs),
      child: Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    );
  }
}

/// A "Learn more" link to a Help centre topic. F8 owns the Help centre and supplies [onOpen].
class HelpLink extends StatelessWidget {
  const HelpLink({
    super.key,
    required this.topic,
    required this.onOpen,
    this.label = 'Learn more',
    this.iconOnly = false,
  });

  /// The help topic's name, read out by TalkBack ("Learn more about budgets").
  final String topic;
  final VoidCallback onOpen;
  final String label;

  /// A `?` icon button, for headers and tight rows.
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final description = '$label about $topic';
    if (iconOnly) {
      return IconButton(tooltip: description, icon: const Icon(Icons.help_outline), onPressed: onOpen);
    }
    return Semantics(
      link: true,
      label: description,
      excludeSemantics: true,
      child: TextButton.icon(
        onPressed: onOpen,
        style: TextButton.styleFrom(minimumSize: const Size(OrbitDimensions.touchTarget, OrbitDimensions.touchTarget)),
        icon: const Icon(Icons.help_outline, size: 18),
        label: Text(label),
      ),
    );
  }
}
