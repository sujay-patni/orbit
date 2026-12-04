import 'package:flutter/material.dart';

import 'package:orbit/core/routing/navigation.dart';

/// M3's explicit rememberSaveable fields within the shell's retained route bucket.
/// Controllers stay widget-owned; only their text is stored. Busy/errors stay transient.
mixin InvestmentSavedUi<T extends StatefulWidget> on State<T> {
  OrbitRouteUiState? _routeUi;
  String get uiPrefix;
  Map<String, Object?> get savedFields;
  Map<String, TextEditingController> get draftControllers => const {};
  void restoreFields();

  V readUi<V>(String field, V initial) {
    final key = '$uiPrefix.$field';
    return _routeUi!.contains(key) ? _routeUi!.read<V>(key) as V : initial;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeUi != null) return;
    _routeUi = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    restoreFields();
    for (final entry in draftControllers.entries) {
      final key = '$uiPrefix.${entry.key}', controller = entry.value;
      controller.text = readUi(entry.key, controller.text);
      _routeUi!.write(key, controller.text);
      controller.addListener(() => _routeUi!.write(key, controller.text));
    }
    saveFields();
  }

  void saveFields() {
    for (final entry in savedFields.entries) {
      _routeUi!.write('$uiPrefix.${entry.key}', entry.value);
    }
  }

  void changeUi(VoidCallback change) {
    setState(change);
    saveFields();
  }

  void forgetUi(String prefix, Iterable<String> fields) {
    for (final field in fields) {
      _routeUi!.remove('$prefix.$field');
    }
  }
}
