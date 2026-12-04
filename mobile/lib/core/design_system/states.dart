import 'package:flutter/material.dart';

import 'package:orbit/core/theme/theme.dart';

/// Empty, loading and error states (F9 A / C). Each comes full-screen (default) or [compact] for use
/// inside a card. Wording is the caller's; keep it short and say what to do next.

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
    this.icon,
    this.secondaryActionLabel,
    this.onSecondaryAction,
  });
  final String title;
  final String? message, actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  /// Drawn above the title in the full-screen form (DESIGN-STANDARDS §2: icon, one sentence, one action).
  final IconData? icon;

  /// A quieter second step, for example "Learn more".
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _StateBody(
      compact: compact,
      children: [
        if (icon != null && !compact) Icon(icon, size: 40, color: scheme.onSurfaceVariant),
        Text(
          title,
          style:
              (compact
                      ? OrbitText.on(context, OrbitText.row)
                      : OrbitText.on(context, OrbitText.section).copyWith(fontWeight: FontWeight.w500))
                  .copyWith(
                    color: scheme.onSurface,
                  ),
          textAlign: compact ? TextAlign.start : TextAlign.center,
        ),
        if (message != null)
          Text(
            message!,
            style: OrbitText.rowSecondary.copyWith(color: scheme.onSurfaceVariant),
            textAlign: compact ? TextAlign.start : TextAlign.center,
          ),
        if (actionLabel != null && onAction != null)
          _StateButton(
            label: actionLabel!,
            onPressed: onAction!,
            compact: compact,
          ),
        if (secondaryActionLabel != null && onSecondaryAction != null)
          TextButton(
            onPressed: onSecondaryAction,
            style: TextButton.styleFrom(minimumSize: const Size(64, OrbitDimensions.touchTarget)),
            child: Text(secondaryActionLabel!),
          ),
      ],
    );
  }
}

/// "Loading…". By default a spinner (compact: spinner only, label read out but not shown).
/// [spinner] false is static: the label as text and nothing animating, so `pumpAndSettle` settles in
/// screen tests and a card can say what it is waiting for ("Loading goals…").
class LoadingState extends StatelessWidget {
  const LoadingState({
    super.key,
    this.label = 'Loading…',
    this.compact = false,
    this.spinner = true,
  });
  final String label;
  final bool compact, spinner;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: label,
    child: ExcludeSemantics(
      child: _StateBody(
        compact: compact,
        children: [
          if (spinner)
            SizedBox.square(
              dimension: compact ? 16 : 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          if (!compact || !spinner) Text(label, style: OrbitText.dim(context, OrbitText.rowSecondary)),
        ],
      ),
    ),
  );
}

class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = 'Try again',
    this.compact = false,
  });
  final String message, retryLabel;
  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) => _StateBody(
    compact: compact,
    children: [
      Semantics(
        liveRegion: true,
        child: Row(
          mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 18, color: Theme.of(context).colorScheme.error),
            const SizedBox(width: OrbitSpacing.s),
            Flexible(child: Text(message, style: OrbitText.on(context, OrbitText.row))),
          ],
        ),
      ),
      if (onRetry != null) _StateButton(label: retryLabel, onPressed: onRetry!, compact: compact),
    ],
  );
}

/// The one "save was refused" notice (R1 ruling 16): shows the message the saving path returned,
/// inline above the form's actions. Nothing was saved; the form keeps what was typed.
class RefusedNotice extends StatelessWidget {
  const RefusedNotice({super.key, required this.message, this.onDismiss});
  final String message;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    label: 'Not saved. $message',
    onDismiss: onDismiss,
    child: ExcludeSemantics(
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: Theme.of(context).colorScheme.error, width: 2),
            bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant, width: 1),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.m,
          OrbitSpacing.s,
          OrbitSpacing.xs,
          OrbitSpacing.s,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Not saved',
                    style: OrbitText.rowSecondary.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                  Text(message, style: OrbitText.on(context, OrbitText.row)),
                ],
              ),
            ),
            if (onDismiss != null)
              IconButton(
                tooltip: 'Dismiss',
                onPressed: onDismiss,
                icon: Icon(Icons.close, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    ),
  );
}

class _StateBody extends StatelessWidget {
  const _StateBody({required this.compact, required this.children});
  final bool compact;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final gap = compact ? OrbitSpacing.xs : OrbitSpacing.s;
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: compact ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: gap),
          children[i],
        ],
      ],
    );
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OrbitSpacing.l,
          vertical: OrbitSpacing.m,
        ),
        child: SizedBox(width: double.infinity, child: column),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.xl * 1.5),
        child: column,
      ),
    );
  }
}

class _StateButton extends StatelessWidget {
  const _StateButton({
    required this.label,
    required this.onPressed,
    required this.compact,
  });
  final String label;
  final VoidCallback onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: compact ? 0 : OrbitSpacing.s),
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.primary,
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        minimumSize: const Size(64, OrbitDimensions.touchTarget),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(OrbitRadius.small)),
        ),
      ),
      child: Text(label),
    ),
  );
}
