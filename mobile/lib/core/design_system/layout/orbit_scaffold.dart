import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';

enum OrbitLeading { auto, back, close, none }

class OrbitHeaderAction {
  const OrbitHeaderAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
}

/// Shared frame for screens with a fixed header and an optional bottom action area.
class OrbitScaffold extends StatelessWidget {
  const OrbitScaffold({
    super.key,
    required this.title,
    required this.body,
    this.titleContent,
    this.leading = OrbitLeading.auto,
    this.onLeading,
    this.actions = const [],
    this.showPrivacyToggle,
    this.bottomBar,
    this.floatingAction,
    this.resizeForKeyboard = false,
  });

  final String title;
  final Widget body;
  final Widget? titleContent;
  final OrbitLeading leading;
  final VoidCallback? onLeading;
  final List<OrbitHeaderAction> actions;
  final bool? showPrivacyToggle;
  final Widget? bottomBar;
  final Widget? floatingAction;
  final bool resizeForKeyboard;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: OrbitHeader(
      title: title,
      titleContent: titleContent,
      leading: leading,
      onLeading: onLeading,
      actions: actions,
      showPrivacyToggle: showPrivacyToggle,
      showSampleBanner: false,
    ),
    resizeToAvoidBottomInset: resizeForKeyboard,
    body: SafeArea(
      top: false,
      bottom: bottomBar == null,
      child: switch (OrbitShell.maybeOf(context)?.sampleBanner) {
        final banner? => Column(
          children: [
            banner,
            Expanded(child: body),
          ],
        ),
        null => body,
      },
    ),
    bottomNavigationBar: bottomBar == null ? null : SafeArea(top: false, child: bottomBar!),
    floatingActionButton: floatingAction,
  );
}

class OrbitHeader extends StatelessWidget implements PreferredSizeWidget {
  const OrbitHeader({
    super.key,
    required this.title,
    this.titleContent,
    this.leading = OrbitLeading.auto,
    this.onLeading,
    this.actions = const [],
    this.actionWidgets = const [],
    this.showPrivacyToggle,
    this.showSampleBanner = true,
  });

  static const _height = OrbitDimensions.headerHeight;
  static const _actionSize = OrbitDimensions.touchTarget;

  final String title;
  final Widget? titleContent;
  final OrbitLeading leading;
  final VoidCallback? onLeading;
  final List<OrbitHeaderAction> actions;

  /// Ready-made trailing controls (menus, toggles) that can't be described as an [OrbitHeaderAction]. They
  /// sit before [actions] in the trailing slot and may be any width.
  final List<Widget> actionWidgets;
  final bool? showPrivacyToggle;

  /// A standalone header can grow. OrbitScaffold supplies the banner in its body instead so the
  /// preferred toolbar height stays fixed.
  final bool showSampleBanner;

  @override
  Size get preferredSize => const Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final padding = MediaQuery.paddingOf(context);
    final sideInset = math.max(padding.left, padding.right);
    final resolvedLeading = leading == OrbitLeading.auto
        ? (Navigator.canPop(context) ? OrbitLeading.back : OrbitLeading.none)
        : leading;
    final privacy = context.dependOnInheritedWidgetOfExactType<AmountPrivacy>();
    final hasPrivacyAction = privacy != null && (showPrivacyToggle ?? resolvedLeading == OrbitLeading.none);
    final existingCount = actions.length + actionWidgets.length + (hasPrivacyAction ? 1 : 0);
    final help = existingCount >= 2 || actions.any((a) => a.icon == Icons.help_outline)
        ? null
        : OrbitShell.helpActionOf(context);
    final visibleActions = [
      if (hasPrivacyAction)
        OrbitHeaderAction(
          icon: privacy.hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          label: privacy.hidden ? 'Show amounts' : 'Hide amounts',
          onPressed: privacy.enabled ? privacy.toggle : null,
        ),
      ...actions,
      ?help,
    ];

    final header = Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        bottom: false,
        left: false,
        right: false,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: sideInset),
          child: SizedBox(
            height: _height,
            child: Builder(
              builder: (context) {
                // Header actions fill the slots the ready-made widgets leave; extra ones go to a menu.
                // Keep the privacy control directly reachable alongside the screen's own widgets.
                final minimumSlots = hasPrivacyAction && visibleActions.length > 1 ? 2 : 1;
                final headerSlots = math.max(2 - actionWidgets.length, minimumSlots);
                final inline = visibleActions.length > headerSlots
                    ? visibleActions.take(math.max(headerSlots - 1, 0)).toList()
                    : visibleActions;
                final overflow = visibleActions.length > headerSlots
                    ? visibleActions.skip(inline.length).toList()
                    : const <OrbitHeaderAction>[];
                final leadingButton = resolvedLeading == OrbitLeading.none
                    ? null
                    : SizedBox.square(
                        dimension: _actionSize,
                        child: IconButton(
                          tooltip: resolvedLeading == OrbitLeading.close ? 'Close' : 'Back',
                          icon: Icon(resolvedLeading == OrbitLeading.close ? Icons.close : Icons.arrow_back),
                          onPressed: onLeading ?? () => Navigator.maybePop(context),
                        ),
                      );
                final trailingRow = Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    ...actionWidgets,
                    for (final action in inline)
                      SizedBox.square(
                        dimension: _actionSize,
                        child: IconButton(icon: Icon(action.icon), tooltip: action.label, onPressed: action.onPressed),
                      ),
                    if (overflow.isNotEmpty)
                      SizedBox.square(
                        dimension: _actionSize,
                        child: PopupMenuButton<OrbitHeaderAction>(
                          tooltip: 'More actions',
                          onSelected: (action) => action.onPressed?.call(),
                          itemBuilder: (_) => [
                            for (final action in overflow)
                              PopupMenuItem(
                                value: action,
                                enabled: action.onPressed != null,
                                child: Text(action.label),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
                // One header for every screen (DESIGN-OVERHAUL §2.3). With icon actions only, the leading and
                // trailing slots mirror each other so the title is centred on the screen (it ellipsises if it
                // must). Ready-made widgets have no known width: the toolbar then centres the title when it fits
                // and otherwise places it between them.
                final slot = actionWidgets.isEmpty
                    ? math.max(
                        leadingButton == null ? 0.0 : _actionSize,
                        (inline.length + (overflow.isEmpty ? 0 : 1)) * _actionSize,
                      )
                    : null;
                return NavigationToolbar(
                  middleSpacing: OrbitSpacing.gutter,
                  leading: slot == null
                      ? leadingButton
                      : slot == 0
                      ? null
                      : SizedBox(
                          width: slot,
                          child: Align(alignment: AlignmentDirectional.centerStart, child: leadingButton),
                        ),
                  trailing: slot == null || slot == 0 ? trailingRow : SizedBox(width: slot, child: trailingRow),
                  middle:
                      titleContent ??
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrbitText.screenTitle.copyWith(
                          color: theme.colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                );
              },
            ),
          ),
        ),
      ),
    );
    final banner = showSampleBanner ? OrbitShell.maybeOf(context)?.sampleBanner : null;
    if (banner == null) return header;
    return Column(mainAxisSize: MainAxisSize.min, children: [header, banner]);
  }
}
