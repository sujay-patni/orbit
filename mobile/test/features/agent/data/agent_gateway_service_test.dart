import 'dart:async';

import 'package:doorbell/doorbell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/agent/data/agent_gateway_catalog.dart';
import 'package:orbit/features/agent/data/agent_gateway_platform.dart';
import 'package:orbit/features/agent/data/agent_gateway_read_adapter.dart';
import 'package:orbit/features/agent/data/agent_gateway_registration.dart';
import 'package:orbit/features/agent/data/agent_gateway_service.dart';
import 'package:orbit/features/agent/presentation/agent_gateway_screen.dart';

import '../../../support/ledger_fixture.dart';
import '../../more/more_test_host.dart';
import 'agent_gateway_fixture.dart';

Registration _registration(Uri gateway, String id) => Registration(
  installId: id,
  connectorUrl: gateway.resolve('/i/$id/mcp'),
  tunnelUrl: gateway.replace(scheme: gateway.scheme == 'https' ? 'wss' : 'ws', path: '/t/$id'),
);

PairRequest _request() => PairRequest(
  pairId: 'pair-synthetic',
  code: 'synthetic-code',
  clientId: 'synthetic-client',
  clientName: 'Synthetic reader',
  registration: 'dcr',
  scopes: const [agentGatewayReadScope],
  expiresAt: DateTime.now().add(const Duration(seconds: 15)),
);

class _Platform implements AgentGatewayPlatform {
  @override
  final grants = MemoryGrantStore();
  final keyRequests = <bool>[];
  final biometricStarted = Completer<void>();
  final biometric = Completer<bool>();
  int cancellations = 0;
  Registration? saved;

  @override
  Future<String> applicationId() async => 'app.orbit.audit';

  @override
  Future<InstallKey> loadKey({required bool create}) async {
    keyRequests.add(create);
    return P256SoftwareKey.generate();
  }

  @override
  Future<Registration?> loadRegistration() async => saved;

  @override
  Future<void> saveRegistration(Registration registration) async => saved = registration;

  @override
  Future<bool> authenticate() {
    biometricStarted.complete();
    return biometric.future;
  }

  @override
  Future<void> cancelAuthentication() async => cancellations++;
}

class _Tunnel extends DoorbellTunnel {
  _Tunnel({
    required Registration registration,
    required super.key,
    required super.server,
    required super.grants,
    required super.onPairRequest,
    required super.onEvent,
    required super.canSendPairApproval,
    required this.reads,
  }) : super(tunnelUrl: registration.tunnelUrl, installId: registration.installId);

  final AgentGatewayReadAdapter reads;
  final _closed = Completer<void>();
  bool _connected = false, _accept = false;
  int closes = 0;

  @override
  bool get isConnected => _connected;
  @override
  bool get isAccepting => _accept;

  @override
  Future<void> run() {
    _connected = true;
    onEvent!(const TunnelConnected(catalogPublished: true));
    return _closed.future;
  }

  @override
  Future<void> close() async {
    closes++;
    _connected = false;
    if (!_closed.isCompleted) _closed.complete();
  }

  @override
  void acceptNewConnections([Duration window = const Duration(minutes: 10)]) => _accept = true;
  @override
  void stopAccepting() => _accept = false;

  void installedExpired() {
    _connected = false;
    onEvent!(const TunnelDisconnected(4404, 'Unknown install'));
  }
}

Future<void> _when(AgentGatewayService service, bool Function() condition) async {
  if (condition()) return;
  final reached = Completer<void>();
  void listener() {
    if (condition() && !reached.isCompleted) reached.complete();
  }

  service.addListener(listener);
  try {
    await reached.future.timeout(const Duration(seconds: 5));
  } finally {
    service.removeListener(listener);
  }
}

void main() {
  late TestLedger ledger;
  late _Platform platform;
  late AgentGatewayService service;
  late List<_Tunnel> tunnels;
  late List<(Uri, String?)> registrations;
  late bool requireInvite;
  const gateway = 'https://gateway.synthetic.invalid';

  AgentGatewayService make(OrbitRuntime runtime) => AgentGatewayService(
    gatewayRuntime(runtime),
    platform: platform,
    registrar: (uri, {required appId, required key, invite, required eligible}) async {
      expect(appId, 'app.orbit.audit');
      expect(eligible(), isTrue);
      registrations.add((uri, invite));
      if (requireInvite && invite == null) throw GatewaySetupFailure.inviteRequired;
      return _registration(uri, 'install-${registrations.length}');
    },
    tunnelFactory:
        ({
          required registration,
          required key,
          required server,
          required grants,
          required onPairRequest,
          required onEvent,
          required reads,
          required canSendPairApproval,
        }) {
          final tunnel = _Tunnel(
            registration: registration,
            key: key,
            server: server,
            grants: grants,
            onPairRequest: onPairRequest,
            onEvent: onEvent,
            reads: reads,
            canSendPairApproval: canSendPairApproval,
          );
          tunnels.add(tunnel);
          return tunnel;
        },
  );

  void foreground(AgentGatewayService target) {
    target.setSecurityAllowed(true);
    target.setLifecycle(AppLifecycleState.resumed);
    target.setModuleEnabled(true);
  }

  setUp(() async {
    ledger = await TestLedger.open();
    platform = _Platform();
    registrations = [];
    tunnels = [];
    requireInvite = false;
    service = make(ledger.runtime);
  });
  tearDown(() async {
    service.dispose();
    await ledger.close();
  });

  test('dormant until eligible explicit connect and manual resume after cold start', () async {
    await service.start(gateway);
    expect(platform.keyRequests, isEmpty);
    expect(tunnels, isEmpty);
    foreground(service);
    await service.loadSaved();
    expect(platform.keyRequests, isEmpty);
    await service.start(gateway);
    expect(platform.keyRequests, [true]);
    expect(registrations, hasLength(1));
    expect(tunnels, hasLength(1));
    expect(service.connectorUrl, platform.saved!.connectorUrl);
    expect(tunnels.single.server.catalog.app.id, 'app.orbit.audit');

    service.setLifecycle(AppLifecycleState.paused);
    expect(tunnels.single.closes, 1);
    expect(service.connectorUrl, isNull);
    service.setLifecycle(AppLifecycleState.resumed);
    expect(tunnels, hasLength(1));

    final cold = make(ledger.runtime);
    addTearDown(cold.dispose);
    foreground(cold);
    await cold.loadSaved();
    expect(cold.status, AgentGatewayStatus.paused);
    expect(tunnels, hasLength(1));
    await cold.start(gateway);
    expect(tunnels, hasLength(2));
    expect(platform.keyRequests, [true, false]);
    expect(registrations, hasLength(1));
    cold.setModuleEnabled(false);
    expect(tunnels.last.closes, 1);
    expect(cold.connectorUrl, isNull);
  });

  test('sample mode never creates a key or transport', () async {
    final runtime = await OrbitRuntime.create(
      ledger.db,
      ledger.dir,
      sampleMode: true,
      settingsFile: MemoryKeyValueStore(),
    );
    runtime.startup.value = const StartupReady();
    final sample = make(runtime);
    addTearDown(sample.dispose);
    foreground(sample);
    await sample.loadSaved();
    await sample.start(gateway);
    expect(platform.keyRequests, isEmpty);
    expect(tunnels, isEmpty);
  });

  test('invite retry and aged-out replacement only expose the newly connected URL', () async {
    foreground(service);
    requireInvite = true;
    await service.start(gateway);
    expect(service.status, AgentGatewayStatus.inviteRequired);
    expect(service.connectorUrl, isNull);
    await service.start(gateway, invite: 'synthetic-invite');
    final first = service.connectorUrl;
    expect(first, isNotNull);
    expect(registrations.map((entry) => entry.$2), [null, 'synthetic-invite']);

    tunnels.single.installedExpired();
    expect(service.connectorUrl, isNull);
    await _when(service, () => service.status == AgentGatewayStatus.inviteRequired);
    await service.start(gateway, invite: 'replacement-invite');
    expect(service.status, AgentGatewayStatus.connected);
    expect(service.connectorUrl, isNot(first));
    expect(platform.keyRequests.last, isFalse);
  });

  for (final lock in [false, true]) {
    test(
      'biometrics ${lock ? 'cannot approve after Orbit locks' : 'can resume from inactive and activate policy'}',
      () async {
        foreground(service);
        await service.start(gateway);
        final tunnel = tunnels.single;
        service.acceptNewConnections(true);
        final request = _request();
        final decision = tunnel.onPairRequest!(request);
        await _when(service, () => service.pairing != null);
        expect(service.pairing!.accounts.map((a) => a.id), contains(Fx.cash.id));
        service.choosePairing({Fx.cash.id});
        await platform.biometricStarted.future;
        service.setLifecycle(AppLifecycleState.inactive);
        expect(service.eligible, isFalse);
        expect(tunnel.closes, 0);
        if (lock) service.setSecurityAllowed(false);
        platform.biometric.complete(true);
        service.setLifecycle(AppLifecycleState.resumed);
        expect((await decision).approved, !lock);
        if (lock) {
          expect(service.pairing, isNull);
          expect(tunnel.closes, 1);
          expect(platform.cancellations, 1);
          return;
        }

        final grant = StoredGrant(
          grantId: 'synthetic-grant',
          clientId: request.clientId,
          clientName: request.clientName,
          scopes: request.scopes,
          createdAt: DateTime.now(),
          jws: 'synthetic-grant-fixture',
        );
        await tunnel.grants!.put(grant);
        expect(await tunnel.grants!.active(), isEmpty);
        expect(tunnel.canSendPairApproval!(request, grant.grantId), isTrue);
        await _when(service, () => service.pairing == null);
        expect((await tunnel.grants!.active()).single.grantId, grant.grantId);

        final context = CallContext(
          grant: CallGrant(grantId: grant.grantId, clientId: grant.clientId, scopes: grant.scopes),
          requestId: 'synthetic-read',
          deadline: DateTime.now().add(const Duration(seconds: 10)),
        );
        expect(await tunnel.reads.authorize(context), isTrue);
        expect(tunnel.reads.canSend(context), isTrue);
        service.setSecurityAllowed(false);
        expect(tunnel.reads.canSend(context), isFalse);
      },
    );
  }

  testWidgets('gateway setup has a blank default and an inline invite on a narrow device', (tester) async {
    foreground(service);
    requireInvite = true;
    tester.view
      ..physicalSize = const Size(360, 760)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final host = MoreTestHost();
    await host.boot(
      tester,
      route: 'agents/gateway',
      groups: const [Fx.group],
      accounts: const [Fx.cash, Fx.bank],
      categories: const [Fx.food],
      testRoutes: {
        'agents/gateway': orbitRoute((_, _) => AgentGatewayScreen(service: service), tab: 'more'),
      },
    );
    addTearDown(() => host.close(tester));
    await tester.pumpAndSettle();
    final url = find.widgetWithText(TextField, 'Gateway URL');
    expect(tester.widget<TextField>(url).controller!.text, isEmpty);
    expect(find.text('Invite code'), findsNothing);
    expect(platform.keyRequests, isEmpty);

    await tester.enterText(url, gateway);
    await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Invite needed'), findsOneWidget);
    final invite = find.widgetWithText(TextField, 'Invite code');
    expect(tester.widget<TextField>(invite).obscureText, isTrue);
    await tester.enterText(invite, 'synthetic-invite');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Connect'));
    await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);
    expect(find.byTooltip('Copy connector URL'), findsOneWidget);
    expect(find.text('Invite code'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('gateway parsing and registration reject unexpected origins and credentials', () {
    expect(parseAgentGatewayUrl('$gateway/', audit: false), Uri.parse(gateway));
    for (final value in [
      'http://127.0.0.1:8787',
      '$gateway/path',
      '$gateway?query',
      '$gateway#x',
      'https://me@gateway.synthetic.invalid',
    ]) {
      expect(() => parseAgentGatewayUrl(value, audit: false), throwsA(GatewaySetupFailure.invalidUrl));
    }
    expect(parseAgentGatewayUrl('http://127.0.0.1:8787', audit: true).port, 8787);
    final origin = Uri.parse(gateway);
    expect(checkedAgentRegistration(_registration(origin, 'synthetic'), origin).installId, 'synthetic');
    expect(
      () => checkedAgentRegistration(_registration(Uri.parse('https://foreign.invalid'), 'synthetic'), origin),
      throwsA(GatewaySetupFailure.unavailable),
    );
  });
}
