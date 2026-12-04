import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/design_system/blocks.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/trading/data/trading_repository.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

TradingRepository trading(BuildContext context) => TradingRepository(LedgerScope.read(context));
void tradingNavigate(BuildContext context, String route) => OrbitShell.of(context).nav.push<void>(route);
String setupLabel(TradingScreenData data, TradingSetup setup) =>
    data.ledger.accounts.where((a) => a.id == setup.walletAccountId).firstOrNull?.name ?? 'Unavailable wallet';
String tradingOutcome(AtomicResult result) => switch (result) {
  Refused(:final message) || Failed(:final message) => message,
  _ => 'This fill was already recorded. Reload Trading.',
};

class TradingPage extends StatelessWidget {
  const TradingPage({
    super.key,
    required this.route,
    required this.title,
    required this.child,
    this.actions = const [],
    this.bar = true,
  });
  final String route, title;
  final Widget child;
  final List<Widget> actions;
  final bool bar;
  @override
  Widget build(BuildContext context) => PageFrame(
    route: route,
    ownsBar: bar,
    child: Column(
      children: [
        OrbitTopBar(title: title, back: true, actions: actions),
        Expanded(child: child),
      ],
    ),
  );
}

/// Own screens have one coherent query per refresh, with obsolete completions discarded.
class TradingData extends StatefulWidget {
  const TradingData({super.key, required this.builder});
  final Widget Function(BuildContext, TradingScreenData) builder;
  @override
  State<TradingData> createState() => _TradingDataState();
}

class _TradingDataState extends State<TradingData> {
  LedgerStore? store;
  TradingScreenData? data;
  StreamSubscription<Object?>? rows;
  int epoch = 0;
  String? error;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = LedgerScope.of(context);
    if (identical(next, store)) return;
    _detach();
    store = next;
    next.addListener(_refresh);
    next.runtime.datasetGeneration.addListener(_refresh);
    next.runtime.startup.addListener(_refresh);
    rows = next.runtime.db
        .select(next.runtime.db.tradingRecords)
        .watch()
        .listen((_) => _refresh(), onError: (_) => _unavailable());
    _refresh();
  }

  void _unavailable() {
    epoch++;
    if (mounted) {
      setState(() {
        data = null;
        error = 'Trading records are unavailable. Retry after reviewing your data.';
      });
    }
  }

  Future<void> _refresh() async {
    final token = ++epoch;
    if (mounted) {
      setState(() {
        data = null;
        error = null;
      });
    }
    try {
      final value = await TradingRepository(store!).readScreen();
      if (mounted && token == epoch) {
        if (store!.runtime.startup.value is! StartupReady ||
            value.generation != store!.runtime.datasetGeneration.value) {
          _unavailable();
        } else {
          setState(() => data = value);
        }
      }
    } catch (_) {
      if (mounted && token == epoch) _unavailable();
    }
  }

  void _detach() {
    rows?.cancel();
    store?.removeListener(_refresh);
    store?.runtime.datasetGeneration.removeListener(_refresh);
    store?.runtime.startup.removeListener(_refresh);
  }

  @override
  void dispose() {
    epoch++;
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => error != null
      ? ErrorState(message: error!, onRetry: _refresh)
      : data == null
      ? const LoadingState(label: 'Loading trading records…')
      : widget.builder(context, data!);
}
