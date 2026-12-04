import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/data/parse/capture_parser.dart';
import 'package:orbit/features/capture/data/sms_history_scan.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/shared/ledger/domain/money.dart' show newId;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// How far back "Find my bank's messages" reads (owner decision Q7).
const captureDiscoveryDays = 90;

/// "Find my bank's messages" (PLAN 4.1, route `capture/find-senders`): one in-memory read of the last 90
/// days of SMS lists sender codes that sent payment-looking messages. Only ticked codes are saved; the
/// messages are dropped when the screen closes.
class CaptureFindSendersScreen extends StatelessWidget {
  const CaptureFindSendersScreen({super.key, this.bridge});
  final CaptureBridge? bridge;

  @override
  Widget build(BuildContext context) {
    final scope = LedgerScope.read(context);
    final runtime = scope.runtime;
    final currencies = scope.state.currencies;
    final b = bridge ?? platformCaptureBridge();
    return PageFrame(
      route: 'capture/find-senders',
      child: ValueListenableBuilder<int>(
        valueListenable: runtime.datasetGeneration,
        builder: (context, generation, _) => CaptureFindSenders(
          key: ValueKey(generation),
          repository: CaptureRepository(runtime.db, runtime.boundary, runtime.datasetGeneration),
          bridge: b,
          discovery: b is CaptureDiscoveryBridge ? b as CaptureDiscoveryBridge : null,
          generation: generation,
          baseCurrency: currencies.where((c) => c.main).firstOrNull?.code,
          configuredCurrencies: {for (final c in currencies) c.code},
          onDone: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}

class CaptureFindSenders extends StatefulWidget {
  const CaptureFindSenders({
    super.key,
    required this.repository,
    required this.bridge,
    required this.discovery,
    required this.generation,
    this.baseCurrency,
    this.configuredCurrencies = const {},
    this.onDone,
    this.ids = newId,
    this.clock,
  });
  final CaptureRepository repository;
  final CaptureBridge bridge;
  final CaptureDiscoveryBridge? discovery;
  final int generation;
  final String? baseCurrency;
  final Set<String> configuredCurrencies;
  final VoidCallback? onDone;
  final String Function() ids;
  final int Function()? clock;

  @override
  State<CaptureFindSenders> createState() => _CaptureFindSendersState();
}

class _CaptureFindSendersState extends State<CaptureFindSenders> {
  List<SenderCandidate> found = const [];
  final ticked = <String>{};
  bool loaded = false, busy = false;
  String? error;

  int get _now => (widget.clock ?? () => DateTime.now().millisecondsSinceEpoch)();

  @override
  void initState() {
    super.initState();
    unawaited(scan());
  }

  Future<void> scan() async {
    final discovery = widget.discovery;
    setState(() {
      loaded = false;
      error = null;
    });
    if (discovery == null) {
      setState(() {
        loaded = true;
        error = 'This phone cannot read SMS.';
      });
      return;
    }
    try {
      if (!(await widget.bridge.status()).smsPermission) await widget.bridge.requestSmsPermission();
      final config = await widget.repository.config();
      final to = _now;
      var messages = await discovery.scanSmsAll(to - captureDiscoveryDays * 24 * 60 * 60 * 1000, to);
      final result = discoverSenders(
        messages,
        registry: widget.repository.registry,
        custom: config.customSources.values,
        baseCurrency: widget.baseCurrency,
        configuredCurrencies: widget.configuredCurrencies,
      );
      messages = const [];
      if (!mounted) return;
      setState(() {
        found = result;
        loaded = true;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loaded = true;
          error = 'Orbit could not read SMS. Allow SMS for Orbit, then try again.';
        });
      }
    }
  }

  Future<void> add(Set<String> codes) async {
    if (busy || codes.isEmpty) return;
    setState(() => busy = true);
    try {
      for (final code in codes.toList()..sort()) {
        await widget.repository.saveSource(
          CaptureSource(id: widget.ids(), kind: CaptureSourceKind.sms, code: code, label: code, createdAt: _now),
          expectedGeneration: widget.generation,
        );
      }
      await widget.repository.syncNativeSources(widget.bridge);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(codes.length == 1 ? 'Added 1 sender.' : 'Added ${codes.length} senders.')),
      );
      widget.onDone?.call();
    } on StateError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('The senders could not be added. Try again.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> addByHand() async {
    final code = await showDialog<String>(context: context, builder: (_) => const _SenderCodeDialog());
    if (code != null) await add({code});
  }

  @override
  Widget build(BuildContext context) => OrbitScaffold(
    title: "Find my bank's messages",
    leading: OrbitLeading.back,
    body: _body(),
    bottomBar: Padding(
      padding: const EdgeInsets.all(OrbitSpacing.gutter),
      child: Row(
        children: [
          Expanded(
            child: OrbitButton.secondary(
              key: const ValueKey('capture.find.manual'),
              label: 'Add by code',
              onPressed: busy ? null : addByHand,
            ),
          ),
          const SizedBox(width: OrbitSpacing.m),
          Expanded(
            child: OrbitButton.primary(
              key: const ValueKey('capture.find.add'),
              label: ticked.isEmpty ? 'Add senders' : 'Add ${ticked.length}',
              onPressed: busy || ticked.isEmpty ? null : () => add({...ticked}),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _body() {
    if (!loaded) return const LoadingState(label: 'Reading the last 90 days of SMS…');
    if (error != null) return ErrorState(message: error!, onRetry: scan);
    if (found.isEmpty) {
      return const EmptyState(
        icon: Icons.sms_outlined,
        title: 'No new payment senders found',
        message: 'Add a sender code by hand if you know it.',
      );
    }
    return ListView(
      children: [
        OrbitSection(
          title: 'Senders with payment messages',
          children: [
            for (final c in found)
              OrbitListRow(
                key: ValueKey('capture.find.${c.code}'),
                headline: c.code,
                supporting: [
                  c.payments == 1 ? '1 payment message' : '${c.payments} payment messages',
                  if (c.paid > 0) '${c.paid} paid',
                  if (c.received > 0) '${c.received} received',
                ].join(' · '),
                selected: ticked.contains(c.code),
                onTap: busy
                    ? null
                    : () => setState(() => ticked.contains(c.code) ? ticked.remove(c.code) : ticked.add(c.code)),
              ),
          ],
        ),
      ],
    );
  }
}

class _SenderCodeDialog extends StatefulWidget {
  const _SenderCodeDialog();
  @override
  State<_SenderCodeDialog> createState() => _SenderCodeDialogState();
}

class _SenderCodeDialogState extends State<_SenderCodeDialog> {
  final controller = TextEditingController();
  String? get code {
    final value = senderCode(controller.text.trim());
    return RegExp(r'^[A-Z0-9+]{2,20}$').hasMatch(value) ? value : null;
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add sender code'),
    content: TextField(
      key: const ValueKey('capture.find.code'),
      controller: controller,
      autofocus: true,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(hintText: 'For example XYZBNK'),
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      TextButton(
        key: const ValueKey('capture.find.code.add'),
        onPressed: code == null ? null : () => Navigator.of(context).pop(code),
        child: const Text('Add sender'),
      ),
    ],
  );
}

/// "Add an app" (PLAN 4.1, route `capture/add-app`): pick one installed app whose notifications Orbit may
/// read. Apps whose names look like banks or payment apps come first. Nothing is read from other apps.
class CaptureAddAppScreen extends StatelessWidget {
  const CaptureAddAppScreen({super.key, this.bridge});
  final CaptureBridge? bridge;

  @override
  Widget build(BuildContext context) {
    final runtime = LedgerScope.read(context).runtime;
    final b = bridge ?? platformCaptureBridge();
    return PageFrame(
      route: 'capture/add-app',
      child: ValueListenableBuilder<int>(
        valueListenable: runtime.datasetGeneration,
        builder: (context, generation, _) => CaptureAddApp(
          key: ValueKey(generation),
          repository: CaptureRepository(runtime.db, runtime.boundary, runtime.datasetGeneration),
          bridge: b,
          discovery: b is CaptureDiscoveryBridge ? b as CaptureDiscoveryBridge : null,
          generation: generation,
          onDone: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}

/// Launchable apps for "Add an app": built-in provider apps and already added apps left out, payment-looking
/// names first, then alphabetical.
List<LaunchableCaptureApp> rankCaptureApps(
  List<LaunchableCaptureApp> apps, {
  Iterable<CaptureProvider> providers = const [],
  Iterable<CaptureSource> custom = const [],
}) {
  final skip = {
    for (final p in providers) ...p.packages,
    for (final c in custom)
      if (c.kind == CaptureSourceKind.notification) c.code,
  };
  final money = RegExp(r'bank|pay|card|upi|wallet|money|finance', caseSensitive: false);
  bool looks(LaunchableCaptureApp a) => money.hasMatch(a.label) || money.hasMatch(a.package);
  return [
    for (final a in apps)
      if (!skip.contains(a.package)) a,
  ]..sort((a, b) {
    final rank = (looks(a) ? 0 : 1).compareTo(looks(b) ? 0 : 1);
    return rank != 0 ? rank : a.label.toLowerCase().compareTo(b.label.toLowerCase());
  });
}

class CaptureAddApp extends StatefulWidget {
  const CaptureAddApp({
    super.key,
    required this.repository,
    required this.bridge,
    required this.discovery,
    required this.generation,
    this.onDone,
    this.ids = newId,
    this.clock,
  });
  final CaptureRepository repository;
  final CaptureBridge bridge;
  final CaptureDiscoveryBridge? discovery;
  final int generation;
  final VoidCallback? onDone;
  final String Function() ids;
  final int Function()? clock;

  @override
  State<CaptureAddApp> createState() => _CaptureAddAppState();
}

class _CaptureAddAppState extends State<CaptureAddApp> {
  List<LaunchableCaptureApp> apps = const [];
  bool loaded = false, busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    final discovery = widget.discovery;
    if (discovery == null) {
      setState(() {
        loaded = true;
        error = 'This phone cannot list apps.';
      });
      return;
    }
    try {
      final config = await widget.repository.config();
      final ranked = rankCaptureApps(
        await discovery.launchableApps(),
        providers: widget.repository.registry.providers,
        custom: config.customSources.values,
      );
      if (!mounted) return;
      setState(() {
        apps = ranked;
        loaded = true;
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loaded = true;
          error = 'Apps could not be listed.';
        });
      }
    }
  }

  Future<void> add(LaunchableCaptureApp app) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final label = app.label.trim().isEmpty ? app.package : app.label.trim();
      await widget.repository.saveSource(
        CaptureSource(
          id: widget.ids(),
          kind: CaptureSourceKind.notification,
          code: app.package,
          label: label.length > 80 ? label.substring(0, 80) : label,
          createdAt: (widget.clock ?? () => DateTime.now().millisecondsSinceEpoch)(),
        ),
        expectedGeneration: widget.generation,
      );
      await widget.repository.syncNativeSources(widget.bridge);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Orbit will read payment notifications from $label.')));
      widget.onDone?.call();
    } on StateError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('The app could not be added. Try again.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OrbitScaffold(
    title: 'Add an app',
    leading: OrbitLeading.back,
    body: !loaded
        ? const LoadingState()
        : error != null
        ? ErrorState(message: error!, onRetry: load)
        : apps.isEmpty
        ? const EmptyState(icon: Icons.apps_outlined, title: 'No other apps to add')
        : ListView(
            children: [
              OrbitSection(
                title: 'Tap the app that sends your payment alerts',
                children: [
                  for (final a in apps)
                    OrbitListRow(
                      key: ValueKey('capture.app.${a.package}'),
                      headline: a.label,
                      supporting: a.package,
                      onTap: busy ? null : () => add(a),
                    ),
                ],
              ),
            ],
          ),
  );
}
