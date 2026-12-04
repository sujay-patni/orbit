import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/motion.dart';
import 'package:orbit/core/theme/theme.dart';

/// Runs [show] (a sheet or dialog) without a text field's focus around it (DESIGN-OVERHAUL §3.8).
///
/// Focus leaves any text field before the sheet opens, so closing the sheet does not hand focus back and pop
/// the keyboard up ("whenever I select something the keyboard opens for Title"). If focus still ends up
/// back in a text field when the sheet closes, it is dropped. The keyboard opens only when the user taps a
/// field.
Future<T?> withoutFieldFocus<T>(Future<T?> Function() show) async {
  FocusManager.instance.primaryFocus?.unfocus();
  try {
    return await show();
  } finally {
    final focus = FocusManager.instance.primaryFocus;
    if (focus?.context?.findAncestorStateOfType<EditableTextState>() != null) focus!.unfocus();
  }
}

/// Builds a picker body. [close] dismisses the surface the body is shown in (sheet or inline panel).
typedef OrbitPickerBuilder<T> = Widget Function(BuildContext context, ValueChanged<T> select, VoidCallback close);

/// Shows a picker body that draws its own [OrbitSheetHeader] in a modal bottom sheet.
///
/// The same body can be shown inline over a form by `OrbitPanelHost`, so modal and inline pickers look and
/// behave the same (the F1/F3 picker contract). Returns the selected value, or null when closed.
Future<T?> showOrbitPickerSheet<T>(BuildContext context, {required OrbitPickerBuilder<T> builder, bool tall = false}) =>
    withoutFieldFocus(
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
        builder: (sheet) => SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * (tall ? 0.9 : 0.7)),
            child: builder(sheet, (value) => Navigator.pop(sheet, value), () => Navigator.pop(sheet)),
          ),
        ),
      ),
    );
