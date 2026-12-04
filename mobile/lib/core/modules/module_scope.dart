import 'package:flutter/widgets.dart';
import 'package:orbit/core/modules/module_state.dart';

/// The person's module choices for the screens below (set once above the navigator by the app).
class ModuleScope extends InheritedWidget {
  const ModuleScope({super.key, required this.state, required super.child});
  final ModuleState state;

  /// Without a scope (a screen pumped alone in a test) every module counts as on, so nothing hides.
  static ModuleState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ModuleScope>()?.state ?? ModuleState.allOn;

  @override
  bool updateShouldNotify(ModuleScope oldWidget) => oldWidget.state != state;
}
