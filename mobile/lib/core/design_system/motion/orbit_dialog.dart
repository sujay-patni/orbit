import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/motion.dart';

/// Shows a dialog without moving the page beneath it.
Future<T?> showOrbitDialog<T>(BuildContext context, {required WidgetBuilder builder}) {
  final still = OrbitMotion.animationsOff || MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<T>(
    context: context,
    barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.54),
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: still ? Duration.zero : const Duration(milliseconds: 150),
    pageBuilder: (context, _, _) => SafeArea(child: builder(context)),
    transitionBuilder: (context, animation, _, child) {
      final progress = animation.drive(CurveTween(curve: OrbitMotion.land));
      return FadeTransition(
        opacity: progress,
        child: ScaleTransition(scale: Tween(begin: 0.95, end: 1.0).animate(progress), child: child),
      );
    },
  );
}
