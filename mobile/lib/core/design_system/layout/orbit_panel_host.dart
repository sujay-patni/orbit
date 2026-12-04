import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/motion.dart';
import 'package:orbit/core/design_system/pickers/orbit_picker_sheet.dart';
import 'package:orbit/core/theme/theme.dart';

/// Shows inline pickers and the keypad over the bottom of a form without resizing or moving the form.
///
/// Contract with F3 (PLAN §13, pending F3 agreement):
/// - Wrap the form body (below the header) in [OrbitPanelHost]. The panel is drawn over the bottom of
///   this area; nothing above it is resized, re-laid-out or scrolled when it opens (ORB-007).
/// - Put one [OrbitPanelSpacer] at the end of the form's scrollable content. It grows by the height the
///   panel covers, so the last fields can still be scrolled above the panel.
/// - [OrbitPanelHostState.show] takes the same body builder as [showOrbitPickerSheet]; pass the active
///   field's context as `anchor`. The host scrolls only when that field would be covered, leaving an
///   8 dp gap above the panel.
/// - On close the spacer keeps just enough height to hold the current scroll offset, then shrinks as the
///   user scrolls back, so closing never makes the form jump.
/// - System Back closes an open panel before it leaves the page.
class OrbitPanelHost extends StatefulWidget {
  const OrbitPanelHost({super.key, required this.child});

  final Widget child;

  /// Gap kept between an active field and the panel's top edge.
  static const fieldGap = OrbitSpacing.s;

  static OrbitPanelHostState of(BuildContext context) {
    final state = maybeOf(context);
    assert(state != null, 'No OrbitPanelHost above this widget.');
    return state!;
  }

  static OrbitPanelHostState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PanelScope>()?.state;

  @override
  State<OrbitPanelHost> createState() => OrbitPanelHostState();
}

class OrbitPanelHostState extends State<OrbitPanelHost> with SingleTickerProviderStateMixin {
  final _hostKey = GlobalKey();
  final _panelKey = GlobalKey();
  final ValueNotifier<double> _obscured = ValueNotifier(0);
  final ValueNotifier<double> _spacer = ValueNotifier(0);
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
    reverseDuration: const Duration(milliseconds: 200),
  );

  Widget? _panel;
  double? _panelHeightLimit;
  Completer<Object?>? _result;
  ScrollPosition? _position;

  /// The scroll extent without the spacer, fixed when the panel closes.
  double _extentWithoutSpacer = 0;
  int _generation = 0;

  /// The height of the host area the open panel covers; 0 while closed.
  ValueListenable<double> get obscuredHeight => _obscured;

  /// The bottom spacer height [OrbitPanelSpacer] applies to the scroll content.
  ValueListenable<double> get spacerHeight => _spacer;

  bool get isOpen => _panel != null;

  bool get _still => OrbitMotion.animationsOff || MediaQuery.disableAnimationsOf(context);

  @override
  void dispose() {
    _position?.removeListener(_shrinkRetainedSpacer);
    _complete(null);
    _motion.dispose();
    _obscured.dispose();
    _spacer.dispose();
    super.dispose();
  }

  /// Opens [builder]'s body as the panel, replacing any open panel (which completes with null).
  ///
  /// To preserve an anchor's position, pass [maxHeight] from [availableHeightBelow]
  /// and omit [anchor]. The body can scroll within the available space.
  /// Completes with the selected value, or null when the panel is closed without a selection.
  Future<T?> show<T>(OrbitPickerBuilder<T> builder, {BuildContext? anchor, double? maxHeight}) {
    _complete(null);
    final result = Completer<T?>();
    _result = Completer<Object?>()..future.then((value) => result.complete(value as T?));
    final generation = ++_generation;
    _position?.removeListener(_shrinkRetainedSpacer);
    setState(() {
      _panelHeightLimit = maxHeight;
      _panel = Builder(
        builder: (context) => builder(
          context,
          (value) {
            if (generation == _generation) _close(value);
          },
          () {
            if (generation == _generation) _close(null);
          },
        ),
      );
    });
    if (_still) {
      _motion.value = 1;
    } else {
      _motion.forward(from: _motion.value == 1 ? 1 : 0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) return;
      _measure();
      if (anchor != null) {
        // The spacer grows in the next frame; scroll once it is laid out.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && generation == _generation && anchor.mounted) ensureVisible(anchor);
        });
      }
    });
    return result.future;
  }

  /// Closes the open panel without a selection.
  void close() => _close(null);

  void _complete(Object? value) {
    final pending = _result;
    _result = null;
    if (pending != null && !pending.isCompleted) pending.complete(value);
  }

  Future<void> _close(Object? value) async {
    if (_panel == null) return;
    final generation = ++_generation;
    _complete(value);
    _retainSpacerForOffset();
    _obscured.value = 0;
    if (!_still) await _motion.reverse();
    if (!mounted || generation != _generation) return;
    setState(() => _panel = null);
  }

  void _measure() {
    final panel = _panelKey.currentContext?.findRenderObject() as RenderBox?;
    if (panel == null || !panel.hasSize) return;
    final height = panel.size.height;
    _obscured.value = height;
    _spacer.value = height + OrbitPanelHost.fieldGap;
  }

  /// The height of the host's bottom covered by the system keyboard (the scaffold does not resize).
  double _keyboardCover(RenderBox host) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (inset == 0) return 0;
    final screen = MediaQuery.sizeOf(context).height;
    final hostBottom = host.localToGlobal(Offset(0, host.size.height)).dy;
    return math.max(0, hostBottom - (screen - inset));
  }

  /// The panel height that leaves [field] fully visible without scrolling the form.
  /// Returns zero when the anchor is outside the usable viewport.
  double availableHeightBelow(BuildContext? field) {
    final host = _hostKey.currentContext?.findRenderObject();
    final anchor = field?.findRenderObject();
    if (host is! RenderBox || !host.hasSize || anchor is! RenderBox || !anchor.hasSize) return 0;
    final hostTop = host.localToGlobal(Offset.zero).dy;
    final fieldTop = anchor.localToGlobal(Offset.zero).dy;
    final fieldBottom = anchor.localToGlobal(Offset(0, anchor.size.height)).dy;
    if (fieldTop < hostTop) return 0;
    return math.max(
      0,
      math.min(
        _maxPanelHeight,
        hostTop + host.size.height - _keyboardCover(host) - fieldBottom - OrbitPanelHost.fieldGap,
      ),
    );
  }

  double get _maxPanelHeight => MediaQuery.sizeOf(context).height * 0.6;

  /// Scrolls the nearest scrollable of [field] only when the open panel or the keyboard covers it.
  ///
  /// The form calls this itself when a text field gains focus; [show] calls it for its `anchor`.
  void ensureVisible(BuildContext field) {
    final host = _hostKey.currentContext?.findRenderObject() as RenderBox?;
    final box = field.findRenderObject() as RenderBox?;
    final scrollable = Scrollable.maybeOf(field);
    if (host == null || box == null || scrollable == null || !box.attached) return;
    _attach(scrollable.position);
    final panelTop = host.size.height - math.max(_obscured.value, _keyboardCover(host));
    final fieldBottom = box.localToGlobal(Offset(0, box.size.height), ancestor: host).dy;
    final overlap = fieldBottom + OrbitPanelHost.fieldGap - panelTop;
    if (overlap <= 0) return;
    final position = scrollable.position;
    final target = math.min(position.pixels + overlap, position.maxScrollExtent);
    if (_still) {
      position.jumpTo(target);
    } else {
      unawaited(position.animateTo(target, duration: const Duration(milliseconds: 200), curve: OrbitMotion.land));
    }
  }

  void _attach(ScrollPosition position) {
    if (identical(_position, position)) return;
    _position?.removeListener(_shrinkRetainedSpacer);
    _position = position;
  }

  /// Keeps only the spacer height the current offset needs, so closing does not clamp the scroll.
  void _retainSpacerForOffset() {
    final position = _position;
    if (position == null || !position.hasContentDimensions) {
      _spacer.value = 0;
      return;
    }
    // Negative when the content alone is shorter than the viewport.
    _extentWithoutSpacer = position.maxScrollExtent - _spacer.value;
    _spacer.value = _retained(position);
    if (_spacer.value > 0) position.addListener(_shrinkRetainedSpacer);
  }

  /// At offset 0 there is nothing to hold, so the spacer is released completely.
  double _retained(ScrollPosition position) =>
      position.pixels <= 0 ? 0 : math.max(0.0, math.min(_spacer.value, position.pixels - _extentWithoutSpacer));

  void _shrinkRetainedSpacer() {
    final position = _position;
    if (position == null || isOpen) return;
    final next = _retained(position);
    if (next < _spacer.value) _spacer.value = next;
    if (_spacer.value == 0) position.removeListener(_shrinkRetainedSpacer);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !isOpen,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) close();
    },
    child: _PanelScope(
      state: this,
      child: Stack(
        key: _hostKey,
        children: [
          Positioned.fill(
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                final context = notification.context;
                if (notification.depth == 0 && context != null) {
                  final scrollable = Scrollable.maybeOf(context);
                  if (scrollable != null) _attach(scrollable.position);
                }
                return false;
              },
              child: widget.child,
            ),
          ),
          if (_panel != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SlideTransition(
                position: _motion.drive(
                  Tween(begin: const Offset(0, 1), end: Offset.zero).chain(CurveTween(curve: OrbitMotion.land)),
                ),
                child: Material(
                  key: _panelKey,
                  elevation: 3,
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: _panelHeightLimit ?? _maxPanelHeight),
                    child: _panel,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _PanelScope extends InheritedWidget {
  const _PanelScope({required this.state, required super.child});

  final OrbitPanelHostState state;

  @override
  bool updateShouldNotify(_PanelScope oldWidget) => !identical(state, oldWidget.state);
}

/// Bottom space for the form's scroll content while a panel covers it. Place it last in the scroll view.
class OrbitPanelSpacer extends StatelessWidget {
  const OrbitPanelSpacer({super.key});

  @override
  Widget build(BuildContext context) {
    final host = OrbitPanelHost.maybeOf(context);
    if (host == null) return const SizedBox.shrink();
    // The keyboard overlays the form too (OrbitScaffold does not resize), so leave room for it.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return ValueListenableBuilder<double>(
      valueListenable: host.spacerHeight,
      builder: (context, height, _) =>
          SizedBox(height: math.max(height, keyboard == 0 ? 0 : keyboard + OrbitPanelHost.fieldGap)),
    );
  }
}
