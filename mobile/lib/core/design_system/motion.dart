import 'package:flutter/material.dart';

/// Page and tab transition timing.
///
/// - Drill-in pages slide in from the right in [pushMs] and leave in [popMs]; the page underneath shifts
///   by a quarter width; both pages stay opaque (no fade).
/// - The add-entry form (`edit/new…`) slides **up** over the page in [sheetPushMs] and back down in
///   [sheetPopMs]; the page underneath stays still.
/// - Entrances keep a steady pace and land softly ([land]); exits start gently and speed up (the same
///   curve run backwards).
/// - Tabs and the Money switch never animate; nothing animates while Android's "Remove animations" is on.
abstract final class OrbitMotion {
  static const pushMs = 400, popMs = 250;
  static const sheetPushMs = 450, sheetPopMs = 250;

  /// Steady start (initial slope 2), flat landing.
  static const land = Cubic(0.2, 0.4, 0.2, 1);

  /// The add-entry form slides up like a sheet; everything else slides in from the right.
  static bool slidesUp(String? route) {
    final path = (route ?? '').split('?').first;
    return path == 'edit/new';
  }

  /// Android "Remove animations" (animator duration scale 0) as Flutter reports it.
  static bool get animationsOff => WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;

  /// Tab and Money-switch taps make every transition in the next 400 ms instant.
  static int _instantUntil = 0;
  static void switchNow() => _instantUntil = DateTime.now().millisecondsSinceEpoch + 400;
  static bool get inInstantWindow => DateTime.now().millisecondsSinceEpoch < _instantUntil;
}

class OrbitPageRoute<T> extends PageRoute<T> {
  OrbitPageRoute({required this.builder, required RouteSettings super.settings, this.instant = false});

  final WidgetBuilder builder;

  /// Root-to-root changes (tabs, Money switch) never animate.
  final bool instant;

  late final bool _up = OrbitMotion.slidesUp(settings.name);

  bool get _now => instant || OrbitMotion.inInstantWindow || OrbitMotion.animationsOff;

  @override
  Duration get transitionDuration =>
      _now ? Duration.zero : Duration(milliseconds: _up ? OrbitMotion.sheetPushMs : OrbitMotion.pushMs);
  @override
  Duration get reverseTransitionDuration =>
      _now ? Duration.zero : Duration(milliseconds: _up ? OrbitMotion.sheetPopMs : OrbitMotion.popMs);
  @override
  bool get opaque => true;
  @override
  bool get maintainState => true;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;

  /// Only full pages move this one (dialogs and popups never do, as in [PageRoute]); a sheet-like
  /// page covers it without pushing it aside.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      super.canTransitionTo(nextRoute) && !(nextRoute is OrbitPageRoute && nextRoute._up);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Forward runs the entrance with a soft landing; reverse runs the same curve backwards, so the
    // exit starts gently and accelerates.
    final enter = CurvedAnimation(parent: animation, curve: OrbitMotion.land, reverseCurve: OrbitMotion.land);
    if (_up) {
      return SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(enter),
        child: child,
      );
    }
    final under = CurvedAnimation(parent: secondaryAnimation, curve: OrbitMotion.land, reverseCurve: OrbitMotion.land);
    return SlideTransition(
      position: Tween(begin: const Offset(-0.25, 0), end: Offset.zero).animate(ReverseAnimation(under)),
      child: SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(enter),
        child: child,
      ),
    );
  }
}
