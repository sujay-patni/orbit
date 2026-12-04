import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:orbit/core/design_system/feedback/orbit_snack_bar.dart';
import 'package:orbit/core/design_system/motion.dart';

/// Confirms a save without moving the layout (D8, DESIGN-STANDARDS §6).
abstract final class SaveFeedback {
  static const tickDuration = Duration(milliseconds: 600);

  /// Shows a brief tick over the screen and completes when the form may close.
  ///
  /// With [onUndo], shows a snackbar with Undo instead and completes at once. With "Remove animations"
  /// the tick is skipped; TalkBack still hears [message].
  static Future<void> show(BuildContext context, {String message = 'Saved', VoidCallback? onUndo}) async {
    final view = View.of(context);
    unawaited(SemanticsService.sendAnnouncement(view, message, Directionality.of(context)));
    if (onUndo != null) {
      OrbitSnackBar.showWithAction(
        ScaffoldMessenger.of(context),
        content: Text(message),
        actionLabel: 'Undo',
        onAction: onUndo,
      );
      return;
    }
    if (OrbitMotion.animationsOff || MediaQuery.disableAnimationsOf(context)) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final entry = OverlayEntry(builder: (_) => const _Tick());
    overlay.insert(entry);
    await Future<void>.delayed(tickDuration);
    entry.remove();
    entry.dispose();
  }
}

class _Tick extends StatelessWidget {
  const _Tick();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1),
          duration: const Duration(milliseconds: 200),
          curve: OrbitMotion.land,
          builder: (context, value, child) => Opacity(
            opacity: ((value - 0.6) / 0.4).clamp(0, 1),
            child: Transform.scale(scale: value, child: child),
          ),
          child: ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Icon(Icons.check, size: 40, color: scheme.onPrimary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
