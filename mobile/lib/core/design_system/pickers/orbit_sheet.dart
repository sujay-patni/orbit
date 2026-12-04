import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/motion.dart';
import 'package:orbit/core/design_system/pickers/orbit_picker_sheet.dart' show withoutFieldFocus;
import 'package:orbit/core/theme/theme.dart';

enum OrbitSheetHeight { content, half, full }

Future<T?> showOrbitSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  List<Widget> actions = const [],
  VoidCallback? onBack,
  OrbitSheetHeight height = OrbitSheetHeight.content,
}) => withoutFieldFocus(
  () => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(OrbitRadius.large)),
    ),
    clipBehavior: Clip.antiAlias,
    sheetAnimationStyle: OrbitMotion.animationsOff || MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            curve: OrbitMotion.land,
            reverseCurve: OrbitMotion.land,
            duration: Duration(milliseconds: 250),
            reverseDuration: Duration(milliseconds: 200),
          ),
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: FractionallySizedBox(
          heightFactor: switch (height) {
            OrbitSheetHeight.content => null,
            OrbitSheetHeight.half => 0.5,
            OrbitSheetHeight.full => 1,
          },
          child: OrbitSheet(
            title: title,
            actions: actions,
            onBack: onBack,
            onClose: () => Navigator.pop(context),
            child: builder(context),
          ),
        ),
      ),
    ),
  ),
);

class OrbitSheet extends StatelessWidget {
  const OrbitSheet({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.onBack,
    this.onClose,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      OrbitSheetHeader(title: title, actions: actions, onBack: onBack, onClose: onClose),
      Flexible(child: child),
    ],
  );
}

/// Sheet title and navigation shared by modal and inline content.
class OrbitSheetHeader extends StatelessWidget {
  const OrbitSheetHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.onBack,
    this.onClose,
  });

  final String title;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.s),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
      child: Row(
        children: [
          if (onBack != null) IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back), onPressed: onBack),
          const SizedBox(width: OrbitSpacing.s),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
              semanticsLabel: title,
            ),
          ),
          ...actions,
          if (onClose != null) IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: onClose),
        ],
      ),
    ),
  );
}
