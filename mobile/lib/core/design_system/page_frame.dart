import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/help.dart';
import 'package:orbit/core/design_system/feedback/orbit_snack_bar.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/modules/module_scope.dart';
import 'package:orbit/core/modules/module_state.dart' show moduleForRoute;
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';

/// Hide-amounts state for the private tree.
class AmountPrivacy extends InheritedWidget {
  const AmountPrivacy({
    super.key,
    required this.hidden,
    required this.enabled,
    required this.toggle,
    required super.child,
  });
  final bool hidden;

  /// The eye toggle works only while private content is allowed.
  final bool enabled;
  final VoidCallback toggle;

  static const placeholder = '••••';

  static AmountPrivacy of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AmountPrivacy>()!;

  /// The amount text, or the placeholder while hidden.
  String show(String amount) => hidden ? placeholder : amount;

  /// Messages that contain amounts become "Saved" while hidden.
  String feedback(String message) => hidden ? 'Saved' : message;

  @override
  bool updateShouldNotify(AmountPrivacy old) => old.hidden != hidden || old.enabled != enabled;
}

/// Explicit editing reveals amounts locally; read-only ancestors keep their masking policy.
class AmountEditorReveal extends StatelessWidget {
  const AmountEditorReveal({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final privacy = AmountPrivacy.of(context);
    final editor = AmountPrivacy(hidden: false, enabled: privacy.enabled, toggle: privacy.toggle, child: child);
    if (!privacy.hidden) return editor;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  'Amounts are visible while editing.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
          Expanded(
            child: MediaQuery.removePadding(context: context, removeTop: true, child: editor),
          ),
        ],
      ),
    );
  }
}

/// Returns the bundled Help article ID for a route, when one is available.
typedef HelpTopicResolver = String? Function(String route);

/// Shell services every page can reach: navigation, the undo snackbar and the backup banner.
class OrbitShell extends InheritedWidget {
  const OrbitShell({
    super.key,
    required this.nav,
    required this.backupStatus,
    required this.openBackup,
    required this.hideBackupBanner,
    required this.leaveApp,
    this.sampleBanner,
    this.helpTopicForRoute,
    required super.child,
  });
  final VoidCallback leaveApp;
  final Widget? sampleBanner;
  final HelpTopicResolver? helpTopicForRoute;
  final OrbitNavigator nav;
  final ValueListenable<AutoBackupStatus> backupStatus;
  final VoidCallback openBackup;
  final VoidCallback hideBackupBanner;

  static OrbitShell? maybeOf(BuildContext c) => c.dependOnInheritedWidgetOfExactType<OrbitShell>();

  static OrbitShell of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<OrbitShell>()!;

  static OrbitHeaderAction? helpActionOf(BuildContext context) {
    final shell = maybeOf(context);
    final route = ModalRoute.settingsOf(context)?.name;
    if (shell == null || route == null) return null;
    final topic = shell.helpTopicForRoute?.call(route);
    if (moduleForRoute(route) case final module? when !ModuleScope.of(context).isOn(module)) return null;
    if (topic == null) return null;
    return OrbitHeaderAction(
      label: 'Help',
      icon: Icons.help_outline,
      onPressed: () => unawaited(shell.nav.push<void>('help/$topic')),
    );
  }

  /// "Entry deleted" + Undo, Short duration; a newer undo replaces the older one.
  static void showUndo(BuildContext context, String message, VoidCallback onUndo) {
    OrbitSnackBar.showWithAction(
      ScaffoldMessenger.of(context),
      content: Text(AmountPrivacy.of(context).feedback(message)),
      actionLabel: 'Undo',
      onAction: onUndo,
      replaceCurrent: true,
    );
  }

  static void showMessage(BuildContext context, String message) {
    final m = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    m.showSnackBar(SnackBar(content: Text(message), duration: const Duration(milliseconds: 4000)));
  }

  @override
  bool updateShouldNotify(OrbitShell old) => old.helpTopicForRoute != helpTopicForRoute;
}

/// In-body top bar for pages with legacy toolbar controls such as the period selector.
/// Plain titles and Back use the same header as [OrbitScaffold].
/// A body "Learn more" link to the current route's Help article (F9 r4 D-r4-1), for toolbars whose
/// direct slots are all primary controls. Draws nothing when [OrbitShell.helpActionOf] has no article.
class RouteHelpLink extends StatelessWidget {
  const RouteHelpLink({super.key, required this.topic});

  /// The topic TalkBack reads after "Learn more about".
  final String topic;

  @override
  Widget build(BuildContext context) {
    final help = OrbitShell.helpActionOf(context);
    if (help == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter - OrbitSpacing.s),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: HelpLink(topic: topic, onOpen: help.onPressed!),
      ),
    );
  }
}

class OrbitTopBar extends StatelessWidget {
  const OrbitTopBar({
    super.key,
    required this.title,
    this.back = false,
    this.actions = const [],
    this.onBack,
    this.titleContent,
  });
  final String title;
  final Widget? titleContent;
  final bool back;
  final List<Widget> actions;

  /// Toolbar Back only; system Back remains under the page/navigation policy.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    // One header for every screen (DESIGN-OVERHAUL §1.5, §2.3). The screen's own actions all stay visible;
    // which ones a screen offers is that screen's ticket's call, not the header's.
    return OrbitHeader(
      title: title,
      titleContent: titleContent,
      leading: back ? OrbitLeading.back : OrbitLeading.none,
      onLeading: onBack,
      actionWidgets: actions,
    );
  }
}

/// Each page draws its own bar (the hotfix's "tab-bar per page"): which pages show it follows
/// [OrbitRoutes.showsBar]; [ownsBar] lets a page force it on or off (e.g. selection mode).
class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.route,
    required this.child,
    this.ownsBar,
    this.onBack,
    this.leaveApp,
    this.resizeForKeyboard = true,
  });
  final String route;
  final Widget child;
  final bool? ownsBar;

  /// Replaces Back on this page, e.g. Accounts and Stats return to Transactions.
  final VoidCallback? onBack;

  /// Back while locked leaves the app without finishing it (set by the shell).
  final VoidCallback? leaveApp;

  /// False when the page lets the keyboard overlay its body, as forms in `OrbitPanelHost` do (F1 §13.2).
  final bool resizeForKeyboard;

  @override
  Widget build(BuildContext context) {
    final shell = OrbitShell.of(context);
    final showBar = ownsBar ?? OrbitRoutes.showsBar(route);
    final allowed = AmountPrivacy.of(context).enabled;
    return PopScope(
      canPop: allowed && onBack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (!allowed) {
          (leaveApp ?? shell.leaveApp)();
        } else {
          onBack?.call();
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: resizeForKeyboard,
        body: SafeArea(top: false, left: false, right: false, bottom: !showBar, child: child),
        bottomNavigationBar: showBar ? _TabBar(route: route, nav: shell.nav, shell: shell) : null,
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.route, required this.nav, required this.shell});
  final String route;
  final OrbitNavigator nav;
  final OrbitShell shell;

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: nav, builder: (context, _) => _bar(context));

  Widget _bar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeTab = OrbitRoutes.tabOf(nav.activeRoot);
    // Bottom bar (DESIGN-OVERHAUL §2.3): the surface one step above the page with a top hairline; outline
    // icons and 12 sp labels, the selected tab in the accent, no pill.
    return Material(
      color: scheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
            if (OrbitRoutes.isMoney(route)) _MoneySwitch(route: route, nav: nav),
            SizedBox(
              height: 54,
              child: Row(
                children: [
                  for (final t in visibleTabs(ModuleScope.of(context)))
                    Expanded(
                      child: InkWell(
                        onTap: () => nav.openTab(t.route),
                        child: Semantics(
                          selected: t.route == activeTab,
                          button: true,
                          label: t.label,
                          child: ExcludeSemantics(
                            child: Column(
                              children: [
                                const SizedBox(height: 7),
                                Icon(
                                  t.icon,
                                  size: 22,
                                  color: t.route == activeTab ? scheme.primary : scheme.onSurfaceVariant,
                                ),
                                const SizedBox(height: 2),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.topCenter,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 4),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          t.label,
                                          maxLines: 1,
                                          softWrap: false,
                                          style: theme.textTheme.labelMedium?.copyWith(
                                            color: t.route == activeTab ? scheme.primary : scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoneySwitch extends StatelessWidget {
  const _MoneySwitch({required this.route, required this.nav});
  final String route;
  final OrbitNavigator nav;
  static const _labels = {
    OrbitRoutes.txs: 'Transactions',
    OrbitRoutes.accounts: 'Accounts',
    OrbitRoutes.stats: 'Stats',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (final r in OrbitRoutes.moneyRoutes)
                Expanded(
                  child: Semantics(
                    selected: r == route,
                    button: true,
                    child: InkWell(
                      onTap: r == route ? null : () => nav.openMoney(r),
                      child: SizedBox(
                        height: OrbitDimensions.touchTarget,
                        child: Center(
                          child: Container(
                            height: 32,
                            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.m),
                            decoration: BoxDecoration(
                              color: r == route ? scheme.primaryContainer : null,
                              borderRadius: BorderRadius.circular(OrbitRadius.pill),
                            ),
                            alignment: Alignment.center,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _labels[r]!,
                                maxLines: 1,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: r == route ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Divider(height: 0.5, thickness: 0.5, color: scheme.outlineVariant),
        ],
      ),
    );
  }
}

/// The backup reminder as a dismissible row at the top of Transactions (F9 L6, decision 9 A): it used to be a third
/// bar above the Money switch and the tabs.
class BackupReminderRow extends StatelessWidget {
  const BackupReminderRow({super.key});
  @override
  Widget build(BuildContext context) {
    final shell = OrbitShell.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (shell.sampleBanner != null) return const SizedBox.shrink();
    return ValueListenableBuilder<AutoBackupStatus>(
      valueListenable: shell.backupStatus,
      builder: (context, status, _) {
        // The ledger screens decide "has data" in P5; the shell shows the reminder whenever one applies.
        final text = status.banner(true);
        if (text == null) return const SizedBox.shrink();
        return Material(
          color: scheme.surfaceContainerHigh,
          child: InkWell(
            onTap: shell.openBackup,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
              child: Row(
                children: [
                  Icon(Icons.backup_outlined, size: 18, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  // Keep the reminder compact above navigation even at enlarged text sizes.
                  // Text semantics retains the complete message when the visual label ellipsizes.
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Hide',
                    icon: Icon(Icons.close, size: 18, color: scheme.onSurfaceVariant),
                    onPressed: shell.hideBackupBanner,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
