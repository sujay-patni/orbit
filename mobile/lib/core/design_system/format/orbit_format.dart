import 'package:flutter/widgets.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';

/// The user's base currency and number format, set once above the navigator.
///
/// Components never default to a currency: they take one from the caller or from this scope.
/// Grouping comes from F8's `Settings.digitGrouping` (see [OrbitNumberFormat.resolveGrouping]).
class OrbitFormat extends InheritedWidget {
  const OrbitFormat({
    super.key,
    required this.baseCurrency,
    required this.numbers,
    required super.child,
  });

  /// A scope whose grouping is derived from [baseCurrency] (INR → Indian, others → thousands).
  OrbitFormat.forCurrency({super.key, required this.baseCurrency, OrbitDigitGrouping? grouping, required super.child})
    : numbers = OrbitNumberFormat(grouping: grouping ?? OrbitNumberFormat.defaultGroupingFor(baseCurrency));

  final String baseCurrency;
  final OrbitNumberFormat numbers;

  static OrbitFormat? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<OrbitFormat>();

  static OrbitFormat of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'No OrbitFormat above this widget. Pass a currency and format explicitly.');
    return scope!;
  }

  @override
  bool updateShouldNotify(OrbitFormat oldWidget) =>
      baseCurrency != oldWidget.baseCurrency || numbers != oldWidget.numbers;
}
