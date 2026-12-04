import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/data/parse/capture_parser.dart';
import 'package:orbit/features/capture/data/sms_history_scan.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart' show CaptureSourceKind;
import 'package:orbit/features/capture/presentation/capture_account_picker.dart';
import 'package:orbit/features/rules/rules.dart' show CategorisationRule;
import 'package:orbit/shared/ledger/domain/models.dart' show Account;
import 'package:orbit/shared/ledger/domain/money.dart' show moneyAbs;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Capture → Set up and Health (F1 phase A, route `capture/setup`). Explains what is read, sends the person to
/// Android's Notification access screen, lets them tick sources, and shows health counts. Never message text.
class CaptureSetupScreen extends StatelessWidget {
  const CaptureSetupScreen({super.key, this.bridge});
  final CaptureBridge? bridge;

  @override
  Widget build(BuildContext context) {
    final runtime = LedgerScope.read(context).runtime;
    // PageFrame gives the page its Scaffold / Material (device wave: without it every ListTile failed).
    return PageFrame(
      route: 'capture/setup',
      child: ValueListenableBuilder<int>(
        valueListenable: runtime.datasetGeneration,
        builder: (_, generation, _) => CaptureSetup(
          key: ValueKey(generation),
          repository: CaptureRepository(runtime.db, runtime.boundary, runtime.datasetGeneration),
          bridge: bridge ?? platformCaptureBridge(),
          generation: generation,
          accounts: () => LedgerScope.read(context).state.accounts,
          onOpenSmsScan: () => OrbitShell.of(context).nav.push<void>('capture/sms-scan'),
          onFindSenders: () => OrbitShell.of(context).nav.push<void>('capture/find-senders'),
          onAddApp: () => OrbitShell.of(context).nav.push<void>('capture/add-app'),
        ),
      ),
    );
  }
}

/// Packages the listener should store, from the chosen provider ids and the person's own apps.
Set<String> listenedPackages(CaptureSettings s, {Iterable<CaptureSource> custom = const []}) =>
    notificationPackages(s, custom: custom);

class CaptureSetup extends StatefulWidget {
  const CaptureSetup({
    super.key,
    required this.repository,
    required this.bridge,
    required this.generation,
    this.onOpenSmsScan,
    this.accounts,
    this.onFindSenders,
    this.onAddApp,
  });
  final CaptureRepository repository;
  final CaptureBridge bridge;
  final int generation;
  final List<Account> Function()? accounts;

  /// Opens the historic SMS scan (phase B). Null: not offered.
  final VoidCallback? onOpenSmsScan;

  /// PLAN 4.1: "Find my bank's messages" and "Add an app". Each returns when that screen closes.
  final Future<void> Function()? onFindSenders, onAddApp;
  @override
  State<CaptureSetup> createState() => _CaptureSetupState();
}

class _CaptureSetupState extends State<CaptureSetup> with WidgetsBindingObserver {
  CaptureSettings settings = const CaptureSettings();
  Map<String, TrustedRule> trusted = const {};
  List<AccountMapping> mappings = const [];
  List<CaptureSource> custom = const [];
  Map<String, int> formats = const {};
  List<CategorisationRule> rules = const [];
  CaptureStatus status = const CaptureStatus();
  Set<String> installed = const {};
  ({int open, int unread, int hidden, int notPayments, int? lastReceivedAt})? health;
  bool loaded = false, busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Android's access screen: re-read the grant.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(load());
  }

  Future<void> load() async {
    try {
      final c = await widget.repository.config();
      final r = await widget.repository.captureRules();
      final s = await widget.bridge.status();
      final i = await widget.bridge.installedSources({for (final p in CaptureProviders.active) ...p.packages});
      final h = await widget.repository.health();
      if (!mounted) return;
      setState(() {
        settings = c.settings;
        trusted = c.trusted;
        mappings = c.mappings.values.toList()..sort((a, b) => a.hint.code.compareTo(b.hint.code));
        custom = c.customSources.values.toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        formats = {for (final source in custom) source.id: c.patternsFor(source.id).length};
        rules = r;
        status = s;
        installed = i;
        health = h;
        loaded = true;
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loaded = true;
          error = 'Capture settings could not be loaded. Retry to refresh.';
        });
      }
    }
  }

  Future<void> save(CaptureSettings next) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.repository.saveSettings(next, expectedGeneration: widget.generation);
      await widget.repository.syncNativeSources(widget.bridge);
      if (mounted) setState(() => settings = next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('The setting could not be saved. Try again.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Account> get accounts => widget.accounts?.call() ?? const [];

  Future<void> _open(Future<void> Function()? open) async {
    if (open == null || busy) return;
    await open();
    if (mounted) await load();
  }

  Future<void> removeSource(CaptureSource source, {required bool formatsOnly}) async {
    if (busy) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(formatsOnly ? 'Delete taught formats for ${source.label}?' : 'Remove ${source.label}?'),
        content: Text(
          formatsOnly
              ? 'Messages from this source will be read by the general reader again.'
              : 'Orbit stops reading this source. Payments already captured stay.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(
            key: const ValueKey('capture.source.confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(formatsOnly ? 'Delete formats' : 'Remove source'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => busy = true);
    try {
      if (formatsOnly) {
        final c = await widget.repository.config();
        for (final p in c.patternsFor(source.id)) {
          await widget.repository.deletePattern(p.id, expectedGeneration: widget.generation);
        }
      } else {
        await widget.repository.removeSource(source.id, expectedGeneration: widget.generation);
        await widget.repository.syncNativeSources(widget.bridge);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('The source could not be changed. Try again.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
      await load();
    }
  }

  Future<void> editMapping(AccountMapping mapping) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await editCaptureAccountMapping(
        context,
        hint: mapping.hint,
        current: mapping,
        accounts: accounts,
        repository: widget.repository,
        generation: widget.generation,
      );
      if (mounted) await load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('The account mapping could not be saved. Try again.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Trust one revision of [rule] (asks first), or switch trust off.
  Future<void> setTrust(CategorisationRule rule, bool on) async {
    if (busy) return;
    final cap = settings.autoSaveCap;
    final currency = LedgerScope.read(context).state.mainCurrency;
    if (on) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Trust "${rule.name}"?'),
          content: Text(
            'Matching expenses and income up to ${moneyAbs(cap, currency)} will be saved without review and listed '
            'under "Saved automatically" with Undo. Transfers, card repayments, refunds and anything that needs a '
            'look still wait for you. Editing the rule switches trust off.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
            TextButton(
              key: const ValueKey('capture.trust.yes'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Trust'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    setState(() => busy = true);
    try {
      if (on) {
        await widget.repository.trust(TrustedRule(rule.id, rule.revision, cap), expectedGeneration: widget.generation);
      } else {
        await widget.repository.untrust(rule.id, expectedGeneration: widget.generation);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('The rule changed. Reload and try again.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
      await load();
    }
  }

  String _when(int? ms) {
    if (ms == null) return 'never';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final dim = OrbitText.dim(context, OrbitText.rowSecondary);
    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(title, style: OrbitText.dim(context, OrbitText.rowSecondary).copyWith(fontWeight: FontWeight.w600)),
    );
    final List<Widget> children;
    if (!loaded) {
      children = const [
        Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    } else if (error != null) {
      children = [
        EmptyNote(error!),
        Center(
          child: TextButton(onPressed: load, child: const Text('Retry')),
        ),
      ];
    } else {
      final names = {for (final account in accounts.where((a) => !a.deleted)) account.id: account.name};
      children = [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text(
            'Orbit reads payment notifications from the apps you tick, on this phone only. Nothing is sent anywhere. '
            'Messages are read when Orbit is open; each payment waits in Capture for you to review.',
            style: dim,
          ),
        ),
        SwitchListTile(
          title: const Text('Automatic capture'),
          value: settings.enabled,
          onChanged: busy ? null : (v) => save(settings.copyWith(enabled: v)),
        ),
        ListTile(
          title: const Text('Notification access'),
          subtitle: Text(
            status.listenerAccess ? 'Allowed' : 'Not allowed. Android asks you to allow it in Settings.',
            style: dim,
          ),
          trailing: TextButton(
            onPressed: () => widget.bridge.openAccessSettings(),
            child: Text(status.listenerAccess ? 'Settings' : 'Allow'),
          ),
        ),
        section('Sources'),
        for (final p in CaptureProviders.active)
          CheckboxListTile(
            title: Text(p.label),
            subtitle: Text(p.packages.any(installed.contains) ? 'Installed' : 'Not found on this phone', style: dim),
            value: settings.sources.contains(p.id),
            onChanged: busy || !settings.enabled
                ? null
                : (v) => save(
                    settings.copyWith(
                      sources: v == true ? {...settings.sources, p.id} : ({...settings.sources}..remove(p.id)),
                    ),
                  ),
          ),
        section('SMS'),
        SwitchListTile(
          key: const ValueKey('capture.sms'),
          title: const Text('Read bank SMS'),
          subtitle: Text(
            !settings.smsEnabled
                ? 'Off. Orbit reads no SMS.'
                : status.smsPermission
                ? 'On: SMS from the ticked sources only. Other SMS are never read.'
                : 'Android has not allowed SMS yet. Allow it when asked, or in Settings.',
            style: dim,
          ),
          value: settings.smsEnabled,
          onChanged: busy || !settings.enabled
              ? null
              : (v) async {
                  if (v) await widget.bridge.requestSmsPermission();
                  await save(settings.copyWith(smsEnabled: v));
                  await load();
                },
        ),
        if (settings.smsEnabled && widget.onOpenSmsScan != null)
          ListTile(
            key: const ValueKey('capture.sms.scan'),
            title: const Text('Scan past SMS'),
            subtitle: Text('Pick dates, see what Orbit finds, then choose to add it.', style: dim),
            onTap: busy ? null : widget.onOpenSmsScan,
          ),
        OrbitSection(
          key: const ValueKey('capture.custom'),
          title: 'Your own banks and apps',
          children: [
            for (final source in custom)
              OrbitListRow(
                key: ValueKey('capture.custom.${source.id}'),
                headline: source.label,
                supporting: [
                  if (source.kind == CaptureSourceKind.sms) 'SMS from ${source.code}' else 'App notifications',
                  switch (formats[source.id] ?? 0) {
                    0 => 'general reader',
                    1 => '1 taught format',
                    final n => '$n taught formats',
                  },
                ].join(' · '),
                actions: [
                  if ((formats[source.id] ?? 0) > 0)
                    OrbitRowAction(
                      label: 'Delete taught formats',
                      onSelected: () => removeSource(source, formatsOnly: true),
                    ),
                  OrbitRowAction(
                    label: 'Remove source',
                    destructive: true,
                    onSelected: () => removeSource(source, formatsOnly: false),
                  ),
                ],
              ),
            if (settings.smsEnabled && widget.onFindSenders != null)
              OrbitListRow(
                key: const ValueKey('capture.custom.find'),
                headline: "Find my bank's messages",
                supporting: 'Lists SMS senders of payments from the last 90 days',
                leading: const Icon(Icons.search),
                chevron: true,
                onTap: busy || !settings.enabled ? null : () => _open(widget.onFindSenders),
              ),
            if (widget.onAddApp != null)
              OrbitListRow(
                key: const ValueKey('capture.custom.app'),
                headline: 'Add an app',
                supporting: 'Read payment notifications from one more app',
                leading: const Icon(Icons.add),
                chevron: true,
                onTap: busy || !settings.enabled ? null : () => _open(widget.onAddApp),
              ),
          ],
        ),
        section('Account mappings'),
        if (mappings.isEmpty)
          const ListTile(subtitle: Text('Saved mappings appear after you choose an account for a captured payment.')),
        for (final mapping in mappings)
          ListTile(
            title: Text(describeHint(mapping.hint, custom: {for (final source in custom) source.id: source})),
            subtitle: Text(names[mapping.accountId] ?? 'Account unavailable', style: dim),
            onTap: busy ? null : () => editMapping(mapping),
          ),
        if (rules.isNotEmpty) ...[
          section('Trusted rules'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('Off by default. A trusted rule saves matching payments without review.', style: dim),
          ),
          for (final r in rules)
            SwitchListTile(
              key: ValueKey('capture.trust.${r.id}'),
              title: Text(r.name),
              subtitle: Text(
                switch (trusted[r.id]) {
                  final t? when t.ruleRevision == r.revision =>
                    'Saves up to ${moneyAbs(t.cap < settings.autoSaveCap ? t.cap : settings.autoSaveCap, LedgerScope.of(context).state.mainCurrency)} without review',
                  _? => 'Edited since you trusted it. Switch on to trust it again.',
                  null => r.enabled ? 'You review each payment' : 'Rule is off',
                },
                style: dim,
              ),
              value: trusted[r.id]?.ruleRevision == r.revision,
              onChanged: busy || !settings.enabled || (!r.enabled && trusted[r.id] == null)
                  ? null
                  : (v) => setTrust(r, v),
            ),
        ],
        section('Health'),
        ListTile(
          title: const Text('Last message received'),
          trailing: Text(_when(status.lastReceivedAt ?? health?.lastReceivedAt), style: dim),
        ),
        ListTile(
          title: const Text('Waiting to be read'),
          trailing: Text('${status.waiting}', style: dim),
        ),
        ListTile(
          title: const Text('To review'),
          trailing: Text('${health?.open ?? 0}', style: dim),
        ),
        ListTile(
          title: const Text('Could not read'),
          trailing: Text('${health?.unread ?? 0}', style: dim),
        ),
        ListTile(
          title: const Text('Not payments (OTP, offers, failed)'),
          trailing: Text('${health?.notPayments ?? 0}', style: dim),
        ),
        if ((health?.hidden ?? 0) > 0)
          ListTile(
            title: const Text('Hidden by Android'),
            subtitle: Text(
              'Android hides sensitive messages such as OTPs from other apps. Orbit cannot read them.',
              style: dim,
            ),
            trailing: Text('${health?.hidden ?? 0}', style: dim),
          ),
        if (status.dropped > 0)
          ListTile(
            title: const Text('Dropped while Orbit was closed too long'),
            trailing: Text('${status.dropped}', style: dim),
          ),
        section('Privacy'),
        ListTile(
          title: const Text('Delete all capture text now'),
          subtitle: Text('Keeps the amounts Orbit read; removes the message text.', style: dim),
          onTap: busy
              ? null
              : () async {
                  setState(() => busy = true);
                  try {
                    await widget.repository.clearAllText(expectedGeneration: widget.generation);
                    await widget.bridge.clearQueue();
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                },
        ),
      ];
    }
    return Column(
      children: [
        const OrbitTopBar(title: 'Capture setup', back: true),
        Expanded(child: ListView(children: children)),
      ],
    );
  }
}
