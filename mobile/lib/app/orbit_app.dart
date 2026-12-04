import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/app/module_usage_probe.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/design_system/feedback/orbit_snack_bar.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/modules/module_scope.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/platform/quick_entry.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/agent/data/agent_gateway_service.dart';
import 'package:orbit/features/agent/data/agent_gateway_store.dart';
import 'package:orbit/features/agent/presentation/agent_desktop_service.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/budgets/presentation/budget_alert_watcher.dart';
import 'package:orbit/features/budgets/presentation/budgets_home_card.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/goals/data/goal_link_guard.dart';
import 'package:orbit/features/goals/presentation/goals_home_card.dart';
import 'package:orbit/features/help/help.dart' show HelpRepository, HelpTopics;
import 'package:orbit/features/investments/presentation/investments_guards.dart';
import 'package:orbit/features/investments/presentation/investments_routes.dart';
import 'package:orbit/features/more/presentation/more_guards.dart';
import 'package:orbit/features/onboarding/domain/setup_progress.dart';
import 'package:orbit/features/onboarding/onboarding.dart'
    show FeaturesScreen, SetupDecision, SetupScreen, ledgerIsEmpty, setupDecision;
import 'package:orbit/features/onboarding/sample/sample_launcher.dart';
import 'package:orbit/features/onboarding/sample/sample_ui.dart';
import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/security_host.dart';
import 'package:orbit/features/shared_money/data/personal_report_state.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/trading/data/trading_guard.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Check shared-expense refusals before investment refusals, while
/// at startup the investments catch-up (orphaned trades, due SIPs) runs before Goals is marked ready.
CompositeGuards appLedgerGuards({
  required LedgerGuards investments,
  required LedgerGuards more,
  LedgerGuards? goals,
  LedgerGuards? sources,
  LedgerGuards? trading,
  LedgerGuards? accountSaver,
}) => CompositeGuards(
  [more, ?goals, ?sources, ?trading, investments],
  accountSaver: accountSaver,
  startupOrder: [investments, more, ?trading],
);

/// The Flutter app shell. Screens are placeholders until
/// P5 ports them one by one; the shell (tabs, Money switch, motion, Back, lock, hide amounts, undo
/// snackbar, backup banner, recovery gate) is the real one.
class OrbitApp extends StatefulWidget {
  const OrbitApp({
    super.key,
    required this.runtime,
    required this.securityPreferences,
    required this.privacy,
    required this.authenticator,
    this.quickEntries,
    this.notificationTaps,
    this.offerSetup = false,
    this.sampleLauncher,
  });
  final OrbitRuntime runtime;
  final SecurityPreferences securityPreferences;
  final WindowPrivacy privacy;
  final Authenticator authenticator;
  final QuickEntryLaunches? quickEntries;
  final NotificationTaps? notificationTaps;
  final SampleLauncher? sampleLauncher;

  /// Offer first-run setup on an empty ledger (F8). `main` turns it on; shell tests that pump an empty
  /// ledger leave it off so they keep testing the shell.
  final bool offerSetup;

  @override
  State<OrbitApp> createState() => _OrbitAppState();
}

class _OrbitAppState extends State<OrbitApp> with WidgetsBindingObserver {
  late final nav = OrbitNavigator(_page, investmentEntryRoute: (id) => investmentEntryRoute(widget.runtime, id));
  late final _entries = widget.quickEntries ?? AndroidQuickEntryLaunches();
  StreamSubscription<void>? _entryChanges, _tapChanges;
  late final _taps = widget.notificationTaps ?? OrbitPlatform.notifications;
  final _consumedTaps = <String>{};
  bool _entryScheduled = false, _entryBusy = false;
  final _consumedEntries = <String>{};
  int _entryRevision = 0;
  late final backupStatus = ValueNotifier<AutoBackupStatus>(widget.runtime.backups.status);
  StreamSubscription<AutoBackupStatus>? _sub;
  final _host = GlobalKey<SecurityHostState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  LedgerStore? _store;
  AgentGatewayService? _agentGateway;
  StreamSubscription<String>? _messages;

  /// Which optional modules have data (F8): re-read at start and after every restore.
  final _moduleUsage = ValueNotifier<ModuleUsage>(ModuleUsage.none);
  bool _setupChecked = false;
  bool _switchingDataset = false, _closingDataset = false;
  bool? _restartEnteringSample;

  Future<void> _changeDataset([SampleProfile? profile]) async {
    final launcher = widget.sampleLauncher;
    if (launcher == null || _switchingDataset) return;
    final entering = profile != null;
    if (entering) {
      final store = _store;
      if (store == null || !ledgerIsEmpty(store.state)) return;
    }
    _switchingDataset = true;
    _agentGateway?.pause();
    try {
      if (profile != null) {
        await launcher.enter(profile);
      } else {
        await launcher.leave();
      }
      if (mounted) setState(() => _restartEnteringSample = entering);
    } catch (_) {
      _switchingDataset = false;
      _messenger.currentState?.showSnackBar(const SnackBar(content: Text('Could not change the dataset. Try again.')));
    }
  }

  Future<void> _closeDataset() async {
    if (_closingDataset) return;
    _closingDataset = true;
    try {
      await widget.runtime.boundary.mutate(widget.runtime.db.close);
    } finally {
      await OrbitPlatform.closeForDatasetRestart();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = widget.runtime.backups.statusChanges.listen((s) => backupStatus.value = s);
    final runtime = widget.runtime;
    if (!runtime.sampleMode && Platform.isAndroid) {
      _agentGateway = AgentGatewayService.attach(
        runtime,
        AgentGatewayRuntime(
          db: runtime.db,
          boundary: runtime.boundary,
          datasetGeneration: runtime.datasetGeneration,
          replacingDataset: runtime.replacingDataset,
          readinessChanges: runtime.startup,
          isReady: () => runtime.startup.value is StartupReady,
          sampleMode: runtime.sampleMode,
        ),
      );
      _agentGateway!.setLifecycle(WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.detached);
      runtime.settings.addListener(_updateGatewayModule);
      _moduleUsage.addListener(_updateGatewayModule);
      _updateGatewayModule();
    }
    runtime.startup.addListener(_startLedger);
    _startLedger();
    if (!widget.runtime.sampleMode) {
      _entryChanges = _entries.changes.listen((_) {
        _entryRevision++;
        _scheduleEntry();
      });
      _tapChanges = _taps.changes.listen((_) {
        _entryRevision++;
        _scheduleEntry();
      });
      nav.addListener(_scheduleEntry);
    }
  }

  /// The ledger store is built only once recovery is ready.
  void _startLedger() {
    if (_store != null || widget.runtime.startup.value is! StartupReady) return;
    final r = widget.runtime;
    final store = LedgerStore(
      r,
      guards: appLedgerGuards(
        investments: investmentsGuards(r),
        more: moreGuards(r),
        goals: GoalLinkGuard(r.db),
        sources: SourcesGuards(r.db),
        trading: TradingGuards(r.db),
        accountSaver: moreAccountSaver(r),
      ),
    )..editorExtensions = appEditorExtensions(r);
    if (!r.sampleMode) {
      AgentDesktopService.of(r).attachStore(store); // F11 write tools over the app's one store (R1 ruling 33)
      r.captureAfterIntake = () => CaptureApprovals(
        store,
        CaptureRepository(r.db, r.boundary, r.datasetGeneration),
      ).autoSave(generation: r.datasetGeneration.value); // F1 trusted auto-save in the background (R1 ruling 35)
    }
    store.undo.addListener(() => _showUndo(store));
    _messages = store.messages.listen(
      (m) => _messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 4))),
    );
    store.addListener(_scheduleEntry);
    store.addListener(_checkSetup);
    r.datasetGeneration.addListener(_probeModules);
    unawaited(_probeModules());
    unawaited(store.start());
    setState(() => _store = store);
  }

  void _updateGatewayModule() => _agentGateway?.setModuleEnabled(
    ModuleState.fromSetting(widget.runtime.settings.value.modules, usage: _moduleUsage.value).isOn(OrbitModule.agents),
  );

  Future<void> _probeModules() async {
    try {
      final usage = await probeModuleUsage(widget.runtime.db);
      if (mounted) _moduleUsage.value = usage;
    } catch (_) {
      // Unknown usage leaves modules as chosen; nothing is hidden that the person turned on.
    }
  }

  /// First-run setup (F8 PLAN §2.1), once the ledger and startup recovery have loaded.
  Future<void> _checkSetup() async {
    final store = _store;
    if (widget.runtime.sampleMode || !widget.offerSetup || _setupChecked || store == null || !store.state.loaded) {
      return;
    }
    _setupChecked = true;
    final settings = widget.runtime.settingsStore;
    if (await settings.setupDone()) return;
    final progress = SetupProgress.decode(await settings.setupProgress());
    final restored = await store.dao.restoreReceipt() != null;
    switch (setupDecision(ledger: store.state, progress: progress, restored: restored)) {
      case SetupDecision.show:
        final current = progress ?? SetupProgress.start();
        if (progress == null) await settings.saveSetupProgress(current.encode());
        await settings.setChecklist(SettingsStore.checklistActive);
        await _whenNavigatorReady();
        if (mounted && !nav.routeNames.contains(SetupScreen.route)) {
          unawaited(nav.push<void>(SetupScreen.route, arguments: current));
        }
      case SetupDecision.markDone:
        await settings.markSetupDone();
    }
  }

  /// The navigator mounts once the lock allows content; setup waits for it rather than racing the lock.
  Future<void> _whenNavigatorReady() async {
    for (var i = 0; i < 600 && mounted && nav.key.currentState == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// "Entry deleted" + Undo, Short; a newer undo replaces the older one.
  void _showUndo(LedgerStore store) {
    final u = store.undo.value;
    final m = _messenger.currentState;
    if (u == null || m == null) return;
    final hidden = _host.currentState?.snapshot.policy?.hideAmounts ?? false;
    OrbitSnackBar.showWithAction(
      m,
      content: Text(hidden ? 'Saved' : u.message),
      actionLabel: 'Undo',
      onAction: () => store.runUndo(u),
      replaceCurrent: true,
    ).closed.then((reason) {
      if (reason != SnackBarClosedReason.action && store.undo.value == u) store.undo.value = null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.runtime.startup.removeListener(_startLedger);
    unawaited(_entryChanges?.cancel());
    unawaited(_tapChanges?.cancel());
    nav.removeListener(_scheduleEntry);
    unawaited(_sub?.cancel());
    unawaited(_messages?.cancel());
    widget.runtime.datasetGeneration.removeListener(_probeModules);
    if (_agentGateway != null) {
      widget.runtime.settings.removeListener(_updateGatewayModule);
      _moduleUsage.removeListener(_updateGatewayModule);
      AgentGatewayService.detach(widget.runtime);
    }
    _moduleUsage.dispose();
    GoalsCardModel.disposeFor(widget.runtime);
    unawaited(BudgetsCardModel.disposeFor(widget.runtime));
    unawaited(AgentDesktopService.disposeFor(widget.runtime));
    unawaited(PersonalReportState.disposeFor(widget.runtime));
    _store?.dispose();
    super.dispose();
  }

  void _scheduleEntry() {
    if (widget.runtime.sampleMode || _switchingDataset || !mounted || _entryScheduled) return;
    _entryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _entryScheduled = false;
      if (mounted && !_switchingDataset) unawaited(_consumeEntry());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool get _entryReady =>
      mounted &&
      _host.currentState?.contentAllowed == true &&
      widget.runtime.startup.value is StartupReady &&
      _store?.state.loaded == true &&
      nav.key.currentState != null;

  Future<void> _consumeEntry() async {
    if (_entryBusy || !_entryReady) return;
    _entryBusy = true;
    final revision = _entryRevision;
    try {
      await _consumeTap();
      final request = await _entries.peek();
      if (request == null || !_entryReady) return;
      if (!_consumedEntries.add(request.id)) {
        await _entries.acknowledge(request.id);
        return;
      }
      if (nav.routeNames.any((r) => Uri.parse(r).path.startsWith('edit/'))) {
        _messenger.currentState?.showSnackBar(
          const SnackBar(
            content: Text('Your current entry is still open. Finish or discard it before starting another.'),
          ),
        );
      } else {
        if (nav.current == OrbitRoutes.home) nav.openMoney(OrbitRoutes.txs);
        unawaited(nav.newTx(type: request.kind));
      }
      await _entries.acknowledge(request.id);
    } finally {
      _entryBusy = false;
      if (_entryRevision != revision) _scheduleEntry();
    }
  }

  /// A notification tap (R0b), once Orbit is unlocked and ready: opens its route unless an editor is open
  /// (the editor wins, as with quick entry). Only routes in [RouteTable] open; anything else just shows Orbit.
  Future<void> _consumeTap() async {
    final tap = await _taps.peek();
    if (tap == null || !_entryReady) return;
    final route = tap.route;
    if (_consumedTaps.add(tap.id) &&
        route != null &&
        RouteTable.match(RouteSettings(name: route)) != null &&
        !nav.routeNames.any((r) => Uri.parse(r).path.startsWith('edit/'))) {
      unawaited(nav.push<void>(route));
    }
    await _taps.acknowledge(tap.id);
  }

  /// On stop, run today's backup if recovery is ready and a backup is due.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _agentGateway?.setLifecycle(state);
    if (widget.runtime.sampleMode || _switchingDataset) return;
    if (state == AppLifecycleState.paused && widget.runtime.startup.value is StartupReady) {
      widget.runtime.backups.runIfDueInBackground();
    }
    if (state == AppLifecycleState.resumed) widget.runtime.processCapture(); // F1 capture (R1, 13 Nov)
  }

  /// Back while the private tree is not mounted (cold start, locked): leave the app, don't finish it.
  @override
  Future<bool> didPopRoute() async {
    if (nav.key.currentState != null) return false; // pages handle it (PageFrame)
    await widget.privacy.moveTaskToBack();
    return true;
  }

  Widget _page(BuildContext context, RouteSettings s) {
    final name = s.name ?? OrbitRoutes.home;
    if (widget.runtime.sampleMode && _sampleRouteBlocked(name)) {
      return PageFrame(
        route: name,
        child: const Column(
          children: [
            OrbitTopBar(title: 'Sample data', back: true),
            Expanded(child: EmptyState(title: sampleUnavailable)),
          ],
        ),
      );
    }
    final ported = RouteTable.match(s);
    if (ported != null) {
      final module = moduleForRoute(name);
      if (module != null && !ModuleScope.of(context).isOn(module)) return _ModuleOffPage(route: name, module: module);
      return ported.$1(context, ported.$2);
    }
    return switch (name) {
      OrbitRoutes.accounts || OrbitRoutes.stats => PlaceholderPage(
        route: name,
        title: _titles[name]!,
        onBack: () => nav.openMoney(OrbitRoutes.txs),
      ), // Back hub
      _ => PlaceholderPage(route: name, title: _titles[name] ?? name, back: !OrbitRoutes.rootRoutes.contains(name)),
    };
  }

  static bool _sampleRouteBlocked(String name) => switch (Uri.parse(name).pathSegments) {
    ['backup' || 'privacy' || 'capture' || 'agents' || 'pcManager', ...] => true,
    ['people', 'apps' || 'cutover' || 'splitwise' || 'review' || 'link', ...] => true,
    ['people', 'source' || 'unassigned', 'splitwise' || 'splitkaro', ...] => true,
    _ => false,
  };

  static const _titles = {
    OrbitRoutes.home: 'Home',
    OrbitRoutes.txs: 'Transactions',
    OrbitRoutes.accounts: 'Accounts',
    OrbitRoutes.stats: 'Stats',
    OrbitRoutes.investments: 'Investments',
    OrbitRoutes.more: 'More',
    'settings': 'Settings',
    'search': 'Search',
    'edit/new': 'New entry',
    'backup': 'Backup',
    'privacy': 'Privacy & security',
  };

  AssetBundle? _helpBundle;
  Future<HelpTopicResolver>? _helpTopics;

  Future<HelpTopicResolver> _loadHelpTopics(BuildContext context) {
    final bundle = DefaultAssetBundle.of(context);
    if (!identical(_helpBundle, bundle)) {
      _helpBundle = bundle;
      _helpTopics = HelpRepository(bundle).all().then<HelpTopicResolver>(
        (articles) => (String route) {
          if (widget.runtime.sampleMode && _sampleRouteBlocked(route)) return null;
          return HelpTopics.forRoute(articles, route);
        },
      );
    }
    return _helpTopics!;
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Orbit',
    debugShowCheckedModeBanner: false,
    // D12 (c): follow the system light/dark setting. F9 fixes light mode on every screen.
    theme: orbitTheme(brightness: Brightness.light),
    darkTheme: orbitTheme(),
    themeMode: ThemeMode.system,
    navigatorKey: nav.key,
    scaffoldMessengerKey: _messenger,
    navigatorObservers: [nav.observer],
    onGenerateInitialRoutes: (_) => [nav.route(const RouteSettings(name: OrbitRoutes.home), instant: true)],
    onGenerateRoute: (s) => nav.route(s),
    builder: (context, child) {
      if (_restartEnteringSample case final entering?) {
        return SampleRestartScreen(entering: entering, close: _closeDataset);
      }
      final sample = widget.runtime.sampleMode;
      return SecurityHost(
        key: _host,
        runtime: widget.runtime,
        preferences: widget.securityPreferences,
        privacy: widget.privacy,
        authenticator: widget.authenticator,
        onPrivateAccessChanged: _agentGateway?.setSecurityAllowed,
        builder: (_) {
          _scheduleEntry();
          final store = _store;
          return FutureBuilder<HelpTopicResolver>(
            future: _loadHelpTopics(context),
            builder: (context, help) {
              final shell = OrbitShell(
                nav: nav,
                helpTopicForRoute: help.data,
                backupStatus: backupStatus,
                openBackup: () => unawaited(nav.push('backup', arguments: {'automatic': true})),
                hideBackupBanner: () => unawaited(widget.runtime.backups.hideBanner()),
                leaveApp: () => unawaited(widget.privacy.moveTaskToBack()),
                sampleBanner: sample && widget.sampleLauncher != null ? SampleBanner(leave: _changeDataset) : null,
                child: store == null
                    ? child!
                    : LedgerScope(
                        store: store,
                        child: _LedgerFormat(
                          usage: _moduleUsage,
                          sample: sample,
                          child: sample ? child! : BudgetAlertWatcher(store: store, child: child!),
                        ),
                      ),
              );
              return widget.sampleLauncher != null && !sample
                  ? SampleDataEntry(enter: _changeDataset, child: shell)
                  : shell;
            },
          );
        },
      );
    },
  );
}

/// System bar icons that follow the active theme, and the base-currency format scope from the ledger.
class _LedgerFormat extends StatelessWidget {
  const _LedgerFormat({required this.child, required this.usage, required this.sample});

  final Widget child;
  final ValueListenable<ModuleUsage> usage;
  final bool sample;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: orbitSystemBarsFor(Theme.of(context).brightness),
    child: Builder(
      builder: (context) {
        final ledger = LedgerScope.of(context).state;
        final currency = ledger.mainCurrency;
        final selection = ModuleSelection.decode(ledger.settings.modules);
        return ValueListenableBuilder<ModuleUsage>(
          valueListenable: usage,
          builder: (context, used, child) => ModuleScope(
            state: ModuleState(
              selection: sample
                  ? selection.withChoice(OrbitModule.capture, false).withChoice(OrbitModule.agents, false)
                  : selection,
              usage: used,
            ),
            child: child!,
          ),
          child: OrbitFormat.forCurrency(
            baseCurrency: currency,
            grouping: OrbitNumberFormat.resolveGrouping(ledger.settings.digitGrouping, currency),
            child: child,
          ),
        );
      },
    ),
  );
}

/// A deep link or notification into a module that is turned off: says so and offers to turn it on.
class _ModuleOffPage extends StatelessWidget {
  const _ModuleOffPage({required this.route, required this.module});
  final String route;
  final OrbitModule module;

  @override
  Widget build(BuildContext context) => PageFrame(
    route: route,
    child: Column(
      children: [
        OrbitTopBar(title: module.label, back: true),
        Expanded(
          child: EmptyState(
            icon: Icons.toggle_off_outlined,
            title: '${module.label} is turned off.',
            message: 'Your data stays saved.',
            actionLabel: 'Turn on ${module.label}',
            onAction: () =>
                unawaited(OrbitShell.of(context).nav.push<void>('${FeaturesScreen.route}?module=${module.id}')),
          ),
        ),
      ],
    ),
  );
}

/// Stand-in page for P4 review: shows the shell around it and demonstrates the shell features.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.route, required this.title, this.back = false, this.onBack});
  final String route, title;
  final bool back;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final shell = OrbitShell.of(context);
    final privacy = AmountPrivacy.of(context);
    final host = SecurityHost.of(context);
    Widget link(String label, String to) => ListTile(
      title: Text(label),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(shell.nav.push(to)),
    );
    return PageFrame(
      route: route,
      onBack: onBack,
      child: Column(
        children: [
          OrbitTopBar(title: title, back: back),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(8)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('$title screen', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        const Text(
                          'Ported in P5. This page only shows the app shell around it.',
                          style: TextStyle(color: Palette.textDim, fontSize: 13),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Text('Sample balance  ', style: TextStyle(color: Palette.textDim)),
                            Text(
                              privacy.show('₹1,23,456.00'),
                              style: const TextStyle(color: MoneyColors.income, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (route == OrbitRoutes.txs)
                  ListTile(
                    leading: const Icon(Icons.delete_outline),
                    title: const Text('Delete a sample entry (shows Undo)'),
                    onTap: () => OrbitShell.showUndo(
                      context,
                      'Entry deleted',
                      () => OrbitShell.showMessage(context, 'Restored'),
                    ),
                  ),
                if (route == OrbitRoutes.more) ...[
                  link('Settings (has tab bar)', 'settings'),
                  link('Backup (has tab bar)', 'backup'),
                  link('Search (no tab bar)', 'search'),
                  link('Privacy & security (no tab bar)', 'privacy'),
                ],
                if (route == OrbitRoutes.home) link('New entry (no tab bar)', 'edit/new'),
                if (route == 'settings') link('Search (push over a sub-page)', 'search'),
                if (route == 'privacy') _PrivacyControls(host: host),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Minimal privacy controls so the lock and hide amounts can be reviewed; the full screen comes in P5.
class _PrivacyControls extends StatelessWidget {
  const _PrivacyControls({required this.host});
  final SecurityHostState host;
  @override
  Widget build(BuildContext context) {
    final p = host.snapshot.policy;
    if (p == null) return const SizedBox.shrink();
    Future<void> change(SecurityPolicy next) async {
      await host.changePolicy(next);
    }

    return Column(
      children: [
        SwitchListTile(
          title: const Text('App lock'),
          subtitle: const Text('Ask for device authentication to open Orbit'),
          value: p.lockEnabled,
          onChanged: (v) => unawaited(change(p.copyWith(lockEnabled: v))),
        ),
        ListTile(
          title: const Text('Lock after'),
          trailing: DropdownButton<int>(
            value: p.graceMillis,
            items: const [
              DropdownMenuItem(value: 0, child: Text('Immediately')),
              DropdownMenuItem(value: 30000, child: Text('30 seconds')),
              DropdownMenuItem(value: 60000, child: Text('1 minute')),
              DropdownMenuItem(value: 300000, child: Text('5 minutes')),
            ],
            onChanged: p.lockEnabled ? (v) => unawaited(change(p.copyWith(graceMillis: v))) : null,
          ),
        ),
        SwitchListTile(
          title: const Text('Hide amounts'),
          value: p.hideAmounts,
          onChanged: (v) => unawaited(change(p.copyWith(hideAmounts: v))),
        ),
        SwitchListTile(
          title: const Text('Protect in Recents'),
          value: p.protectRecents,
          onChanged: (v) => unawaited(change(p.copyWith(protectRecents: v))),
        ),
        SwitchListTile(
          title: const Text('Allow screenshots'),
          value: p.allowScreenshots,
          onChanged: (v) => unawaited(change(p.copyWith(allowScreenshots: v))),
        ),
        ListTile(title: const Text('Lock now'), enabled: p.lockEnabled, onTap: host.lockNow),
      ],
    );
  }
}
