import 'package:flutter/foundation.dart';

import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/home/presentation/home_card.dart';

/// Home's card and attention list share one subscription to each owner's source. No cached finance
/// data: [value] always reads the owner. The last Home listener detaches the underlying subscription.
/// Retry can therefore really re-subscribe even while both the card and attention list are visible.
class HomeCardObservation extends ChangeNotifier implements ValueListenable<HomeCardState> {
  HomeCardObservation._(this._source);
  final ValueListenable<HomeCardState> _source;

  static final _instances = Expando<Map<HomeCardSource, HomeCardObservation>>();
  static HomeCardObservation of(OrbitRuntime runtime, HomeCardSource source) {
    final sources = _instances[runtime] ??= {};
    return sources.putIfAbsent(
      source,
      () => HomeCardObservation._(source.watch(runtime)),
    );
  }

  @override
  HomeCardState get value => _source.value;

  void _changed() => notifyListeners();

  @override
  void addListener(VoidCallback listener) {
    final start = !hasListeners;
    super.addListener(listener);
    if (start) _source.addListener(_changed);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _source.removeListener(_changed);
  }

  void retry() {
    if (!hasListeners) return;
    _source.removeListener(_changed);
    _source.addListener(_changed);
    notifyListeners();
  }
}
