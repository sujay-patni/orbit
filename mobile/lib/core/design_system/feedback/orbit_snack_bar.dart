import 'package:flutter/material.dart';

/// The only way to show a snackbar with an action (F1 PLAN §14).
///
/// Flutter makes every `SnackBar` with an action persistent unless told otherwise, and then ignores its
/// duration, so a bar such as "Saved · Split this bill" stayed on screen indefinitely. Here the bar times
/// out after [actionDuration]. With TalkBack on it stays until the user acts or closes it, with a close
/// button, so a screen-reader user can still reach the action (D19).
abstract final class OrbitSnackBar {
  static const actionDuration = Duration(seconds: 4);

  /// Shows [content] with one action on [messenger].
  ///
  /// [messenger] rather than a page context, because callers may pop their page before the bar shows.
  /// With [replaceCurrent] the current bar is hidden first, so a newer undo replaces an older one.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showWithAction(
    ScaffoldMessengerState messenger, {
    required Widget content,
    required String actionLabel,
    required VoidCallback onAction,
    Duration duration = actionDuration,
    Color? actionColor,
    bool replaceCurrent = false,
  }) {
    final screenReader = MediaQuery.maybeAccessibleNavigationOf(messenger.context) ?? false;
    if (replaceCurrent) messenger.hideCurrentSnackBar();
    return messenger.showSnackBar(
      SnackBar(
        content: content,
        duration: duration,
        persist: screenReader,
        showCloseIcon: screenReader,
        action: SnackBarAction(label: actionLabel, textColor: actionColor, onPressed: onAction),
      ),
    );
  }
}
