import 'package:flutter/material.dart';
import 'package:orbit/core/theme/theme.dart';

/// One plain-language error under a field: icon and text, announced when it appears.
///
/// Forms show errors on Save, then update them per field. Field errors never use snackbars.
class ValidationMessage extends StatelessWidget {
  const ValidationMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Semantics(
      liveRegion: true,
      container: true,
      label: message,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: OrbitSpacing.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, size: 16, color: color),
            const SizedBox(width: OrbitSpacing.xs),
            Expanded(
              child: Text(message, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color)),
            ),
          ],
        ),
      ),
    );
  }
}
