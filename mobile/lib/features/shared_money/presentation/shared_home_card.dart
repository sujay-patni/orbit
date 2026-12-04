import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/home/home.dart'
    show
        HomeAmount,
        HomeAttention,
        HomeCardLoading,
        HomeCardNotSetUp,
        HomeCardReady,
        HomeCardSource,
        HomeCardState,
        HomeCardUnavailable,
        HomeLine,
        PushRoute;
import 'package:orbit/features/shared_money/data/sources/splitwise_sync.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';

/// F5 `people` Home card (PLAN §7.3, home-cards contract): To receive / To pay / Pending claims in the main currency
/// across Splitwise, Splitkaro, Borrow and the old People records. Same direction adds up; to-receive and to-pay are
/// never netted, and the per-app split stays in People (D8). No person names on Home.
abstract final class PeopleHomeCard {
  static const HomeCardSource source = HomeCardSource(
    id: 'people',
    title: 'People',
    open: PushRoute('people'),
    watch: PeopleCardModel.of,
  );

  /// Pure: the card for one coherent read. [syncedAt]: last Splitwise sync (epoch ms) or null.
  static HomeCardState from(SourcesLoadState state, LocalDate today, {int? syncedAt}) {
    if (state is SourcesLoading) return const HomeCardLoading();
    if (state is! SourcesUiReady) return const HomeCardUnavailable('Shared amounts need review');
    try {
      final s = state.snapshot, legacy = state.legacy;
      final hasAnything =
          state.accounts.isNotEmpty ||
          s.bindings.isNotEmpty ||
          s.counterparties.isNotEmpty ||
          legacy.items.isNotEmpty ||
          legacy.debts.isNotEmpty;
      if (!hasAnything) {
        return const HomeCardNotSetUp(prompt: 'Add a person or connect Splitwise', target: PushRoute('people'));
      }
      final main = state.ledger.currencies.where((c) => c.main).firstOrNull?.code;
      if (main == null) return const HomeCardUnavailable('Shared amounts need review');
      final receive = <String, int>{}, pay = <String, int>{};
      var pending = 0;
      void add(Map<String, int> m, String currency, int amount) => m[currency] = addExact(m[currency] ?? 0, amount);
      for (final b in state.balances) {
        if (b.amount > 0) add(receive, b.currency, b.amount);
        if (b.amount < 0) add(pay, b.currency, -b.amount);
      }
      for (final o in SharedEngine.outstanding(legacy, through: today.plusDays(1).startOfDayEpochMs - 1)) {
        add(o.direction == DebtDirection.receive ? receive : pay, o.currency, o.recoverable);
        if (o.currency == main) pending = addExact(pending, o.pending);
      }
      final others = {...receive.keys, ...pay.keys}.any((c) => c != main);
      final open = s.reviews.where((r) => r.state == ReviewState.open).length;
      String? freshness;
      if (s.accountOf(SourceKind.splitwise) != null && syncedAt != null) {
        final days = today.epochDay - LocalDate.fromEpochMs(syncedAt).epochDay;
        if (days > 0) freshness = days == 1 ? 'Splitwise synced yesterday' : 'Splitwise synced $days days ago';
      }
      return HomeCardReady(
        asOf: today,
        freshness: freshness,
        lines: [
          HomeLine(
            label: 'To receive',
            value: HomeAmount(minor: receive[main] ?? 0, currency: main),
          ),
          HomeLine(
            label: 'To pay',
            value: HomeAmount(minor: pay[main] ?? 0, currency: main),
          ),
          if (pending > 0)
            HomeLine(
              label: 'Pending claims',
              value: HomeAmount(minor: pending, currency: main),
            ),
        ],
        attention: [
          if (open > 0)
            HomeAttention(
              id: 'people.review',
              text: open == 1 ? '1 Splitwise change to review' : '$open Splitwise changes to review',
              severity: 1,
              target: const PushRoute('people/review'),
            ),
        ],
        coverage: others ? 'Other currencies in People' : null,
      );
    } catch (_) {
      return const HomeCardUnavailable('Shared amounts need review');
    }
  }
}

/// One lazy model per runtime: listens to People's own read adapter only while Home listens.
class PeopleCardModel extends ChangeNotifier implements ValueListenable<HomeCardState> {
  PeopleCardModel(this.runtime, {LocalDate Function()? today, this.sync})
    : _today = today ?? (() => LocalDate.fromDateTime(DateTime.now()));
  final OrbitRuntime runtime;
  final LocalDate Function() _today;

  /// Tests: fake Splitwise settings; null = the app's.
  final SplitwiseSync? sync;
  static final _instances = Expando<PeopleCardModel>();
  static PeopleCardModel of(OrbitRuntime runtime) => _instances[runtime] ??= PeopleCardModel(runtime);

  /// Tests: a fixed day and fake sync settings.
  static void install(OrbitRuntime runtime, PeopleCardModel model) => _instances[runtime] = model;

  ValueListenable<SourcesLoadState> get _source => SourcesUiAdapter.of(runtime).state;
  HomeCardState _value = const HomeCardLoading();
  int? _syncedAt;
  int _epoch = 0;

  @override
  HomeCardState get value => _value;

  @override
  void addListener(VoidCallback listener) {
    final start = !hasListeners;
    super.addListener(listener);
    if (start) {
      _source.addListener(_changed);
      _changed();
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _epoch++;
      _source.removeListener(_changed);
      _value = const HomeCardLoading();
    }
  }

  void _changed() {
    final epoch = ++_epoch;
    _publish();
    if (runtime.sampleMode) return;
    unawaited(() async {
      int? at;
      try {
        at = await (sync ?? SplitwiseSync.of(runtime)).keys.syncedAt();
      } on Object {
        at = null;
      }
      if (epoch != _epoch || !hasListeners) return;
      if (at != _syncedAt) {
        _syncedAt = at;
        _publish();
      }
    }());
  }

  void _publish() {
    _value = PeopleHomeCard.from(_source.value, _today(), syncedAt: _syncedAt);
    notifyListeners();
  }
}
