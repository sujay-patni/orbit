import 'dart:async';

import 'package:doorbell/doorbell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/features/agent/data/agent_gateway_catalog.dart';
import 'package:orbit/features/agent/data/agent_gateway_grants.dart';
import 'package:orbit/features/agent/data/agent_gateway_platform.dart';
import 'package:orbit/features/agent/data/agent_gateway_read_adapter.dart';
import 'package:orbit/features/agent/data/agent_gateway_registration.dart';
import 'package:orbit/features/agent/data/agent_gateway_store.dart';
import 'package:orbit/features/agent/domain/agent_rate_limiter.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show Account;

enum AgentGatewayStatus { off, paused, connecting, connected, offline, inviteRequired, failed }

class AgentGatewayPairing {
  AgentGatewayPairing(this.request, Iterable<Account> accounts) : accounts = List.unmodifiable(accounts);

  final PairRequest request;
  final List<Account> accounts;
  final choice = Completer<({Set<String> accounts, bool hideNotes})?>();
  ({Set<String> accounts, bool hideNotes})? approved;
  String? stagedGrant;
}

typedef NewGatewayTunnel = DoorbellTunnel Function({
  required Registration registration,
  required InstallKey key,
  required DoorbellServer server,
  required GrantStore grants,
  required PairHandler onPairRequest,
  required void Function(TunnelEvent) onEvent,
  required AgentGatewayReadAdapter reads,
  required bool Function(PairRequest, String) canSendPairApproval,
});

DoorbellTunnel _gatewayTunnel({
  required Registration registration,
  required InstallKey key,
  required DoorbellServer server,
  required GrantStore grants,
  required PairHandler onPairRequest,
  required void Function(TunnelEvent) onEvent,
  required AgentGatewayReadAdapter reads,
  required bool Function(PairRequest, String) canSendPairApproval,
}) => DoorbellTunnel(
  tunnelUrl: registration.tunnelUrl,
  installId: registration.installId,
  key: key,
  server: server,
  grants: grants,
  onPairRequest: onPairRequest,
  onEvent: onEvent,
  canSendCall: reads.canSend,
  onCallFinished: reads.finish,
  canSendPairApproval: canSendPairApproval,
);

/// One real-runtime gateway activation. Reading local settings or constructing the service
/// opens no socket or key. A new process waits for a deliberate Connect or Resume action.
class AgentGatewayService extends ChangeNotifier {
  AgentGatewayService(
    this.runtime, {
    this.platform = const AndroidAgentGatewayPlatform(),
    this.registrar = registerAgentGateway,
    this.tunnelFactory = _gatewayTunnel,
  }) : policies = AgentGatewayStore(runtime) {
    runtime.datasetGeneration.addListener(pause);
    runtime.replacingDataset.addListener(_checkExternalGate);
    runtime.readinessChanges.addListener(_checkExternalGate);
  }

  final AgentGatewayRuntime runtime;
  final AgentGatewayPlatform platform;
  final AgentGatewayStore policies;
  final GatewayRegistrar registrar;
  final NewGatewayTunnel tunnelFactory;
  final _limiter = AgentRateLimiter();
  DoorbellTunnel? _tunnel;
  Registration? _registration;
  GatewayIdentity? _expiredInstallation;
  String? _replacementIssuer;
  AgentGatewayPairing? _pairing;
  Timer? _acceptExpiry, _pairExpiry;
  Completer<void>? _biometricResumed;
  bool _unlocked = false, _moduleOn = false, _foreground = false;
  bool _disposed = false, _starting = false;
  AgentGatewayPairing? _biometricPair;
  int _epoch = 0;
  String? _appId;
  AgentGatewayStatus _status = AgentGatewayStatus.off;
  GatewaySetupFailure? _setupFailure;
  String? _pairMessage;

  static final _services = Expando<AgentGatewayService>();

  static AgentGatewayService attach(Object owner, AgentGatewayRuntime runtime) =>
      _services[owner] ??= AgentGatewayService(runtime);
  static AgentGatewayService? of(Object runtime) => _services[runtime];
  static void detach(Object runtime) {
    _services[runtime]?.dispose();
    _services[runtime] = null;
  }

  bool get _available =>
      !_disposed &&
      !runtime.sampleMode &&
      _moduleOn &&
      _unlocked &&
      !runtime.replacingDataset.value &&
      runtime.isReady();
  bool get eligible => _available && _foreground;
  bool get busy => _starting;
  bool get accepting => _tunnel?.isAccepting == true;
  bool get isRegistered => _registration != null;
  bool get isActive => _tunnel != null || _starting;
  AgentGatewayStatus get status => _status;
  GatewaySetupFailure? get setupFailure => _setupFailure;
  String? get pairMessage => _pairMessage;
  AgentGatewayPairing? get pairing => _pairing;
  Uri? get gatewayUrl {
    final origin =
        _replacementIssuer ??
        (_registration == null ? _expiredInstallation?.issuer : issuerOf(_registration!.tunnelUrl));
    return origin == null ? null : Uri.parse(origin);
  }

  /// A lost or unconfirmed install must never be offered as a ready connector.
  Uri? get connectorUrl => eligible && _status == AgentGatewayStatus.connected ? _registration?.connectorUrl : null;

  void setModuleEnabled(bool enabled) {
    _moduleOn = enabled;
    _checkExternalGate();
  }

  void setSecurityAllowed(bool allowed) {
    _unlocked = allowed;
    _checkExternalGate();
  }

  void setLifecycle(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      final waiter = _biometricResumed;
      if (waiter != null && !waiter.isCompleted) waiter.complete();
      _notify();
    } else if (state != AppLifecycleState.inactive || _biometricPair == null) {
      pause();
    }
  }

  void _checkExternalGate() {
    if (!_available) pause();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> loadSaved() async {
    if (!eligible || _registration != null || _starting) return;
    final request = _epoch;
    try {
      final id = await _loadAppId();
      final saved = await platform.loadRegistration();
      if (!eligible || request != _epoch || saved == null) return;
      final gateway = parseAgentGatewayUrl(issuerOf(saved.tunnelUrl), audit: id == 'app.orbit.audit');
      _registration = checkedAgentRegistration(saved, gateway);
      _status = AgentGatewayStatus.paused;
    } catch (_) {
      if (request == _epoch && eligible) {
        _status = AgentGatewayStatus.failed;
        _setupFailure = GatewaySetupFailure.unavailable;
      }
    }
    _notify();
  }

  Future<String> _loadAppId() async {
    final id = _appId ?? await platform.applicationId();
    if (id != 'app.orbit' && id != 'app.orbit.audit') throw GatewaySetupFailure.unavailable;
    return _appId = id!;
  }

  Future<void> start(String url, {String? invite, bool replace = false}) =>
      _start(url, invite: invite, replace: replace);

  Future<void> _start(String url, {String? invite, bool replace = false}) async {
    if (!eligible || _starting) return;
    final request = ++_epoch, generation = runtime.datasetGeneration.value;
    final previousTunnel = _tunnel;
    _tunnel = null;
    _stopPairing(previousTunnel);
    _starting = true;
    _status = AgentGatewayStatus.connecting;
    _setupFailure = null;
    _notify();
    bool current() => eligible && request == _epoch && policies.isCurrent(generation);
    void check() {
      if (!current()) throw GatewaySetupFailure.interrupted;
    }

    try {
      final appId = await _loadAppId();
      check();
      final gateway = parseAgentGatewayUrl(url, audit: appId == 'app.orbit.audit');
      final saved = _registration ?? await platform.loadRegistration();
      check();
      var registration = saved;
      final previous = saved == null ? null : _identity(saved);
      final target = issuerOf(gateway);
      final switching = previous != null && previous.issuer != target;
      if (switching && replace) _replacementIssuer = target;
      if (switching && _replacementIssuer != target) throw GatewaySetupFailure.invalidUrl;
      if (previous != null && (switching || previous == _expiredInstallation)) {
        final connections = await policies.connections(previous, generation);
        await policies.revokeInstallation(previous, generation);
        if (previousTunnel != null) {
          for (final connection in connections.where((c) => c.revokedAt == null)) {
            await previousTunnel.revokeGrant(connection.id);
          }
        }
        registration = null;
        _registration = null;
      }
      if (previousTunnel != null) await previousTunnel.close();
      check();
      final key = await platform.loadKey(create: saved == null);
      check();
      if (registration == null) {
        registration = await registrar(gateway, invite: invite, appId: appId, key: key, eligible: current);
        check();
        checkedAgentRegistration(registration, gateway);
        await platform.saveRegistration(registration);
        _expiredInstallation = null;
      } else {
        checkedAgentRegistration(registration, gateway);
      }
      check();
      _registration = registration;
      _replacementIssuer = null;
      _openTunnel(registration, key, request, generation, appId == 'app.orbit.audit');
    } on GatewaySetupFailure catch (error) {
      if (current()) {
        _setupFailure = error;
        _status = error == GatewaySetupFailure.inviteRequired || error == GatewaySetupFailure.invalidInvite
            ? AgentGatewayStatus.inviteRequired
            : AgentGatewayStatus.failed;
      }
    } catch (_) {
      if (current()) {
        _setupFailure = GatewaySetupFailure.unavailable;
        _status = AgentGatewayStatus.failed;
      }
    } finally {
      _starting = false;
      if (previousTunnel != null) unawaited(_close(previousTunnel));
      _notify();
    }
  }

  GatewayIdentity _identity(Registration value) => (issuer: issuerOf(value.tunnelUrl), installId: value.installId);

  void _openTunnel(Registration registration, InstallKey key, int epoch, int generation, bool audit) {
    final identity = _identity(registration);
    bool sameActivation() => _available && epoch == _epoch && policies.isCurrent(generation);
    final reads = AgentGatewayReadAdapter(
      store: policies,
      gateway: identity,
      limiter: _limiter,
      eligible: () => sameActivation() && _foreground,
    );
    late final DoorbellTunnel tunnel;
    bool pairEligible() => sameActivation() && tunnel.isConnected && (_foreground || _biometricPair != null);
    final grants = AgentGatewayGrants(
      native: platform.grants,
      policies: policies,
      gateway: identity,
      generation: generation,
      stage: (grant) => _stage(grant, identity, generation, pairEligible),
    );
    tunnel = tunnelFactory(
      registration: registration,
      key: key,
      server: DoorbellServer.withGrants(
        orbitGatewayCatalog(audit: audit, read: reads.read),
        grants,
        authorizeCall: reads.authorize,
        onAudit: reads.audit,
      ),
      grants: grants,
      onPairRequest: (request) => _requestPair(request, pairEligible),
      canSendPairApproval: (request, id) => _commitPair(request, id, generation, pairEligible, tunnel),
      reads: reads,
      onEvent: (event) {
        if (epoch != _epoch || _tunnel != tunnel) return;
        switch (event) {
          case TunnelConnected():
            _status = AgentGatewayStatus.connected;
          case TunnelDisconnected(code: final code):
            _stopPairing(tunnel);
            _status = AgentGatewayStatus.offline;
            if (code == 4404) {
              _expiredInstallation = identity;
              unawaited(_registerReplacement(registration, epoch));
            }
          case CatalogRejected():
            _status = AgentGatewayStatus.failed;
          default:
            break;
        }
        _notify();
      },
    );
    _tunnel = tunnel;
    unawaited(_run(tunnel, epoch));
  }

  Future<void> _run(DoorbellTunnel tunnel, int epoch) async {
    try {
      await tunnel.run();
    } catch (_) {
      // The current activation can still be retried without exposing transport errors.
    }
    if (_epoch == epoch && _tunnel == tunnel) {
      _tunnel = null;
      _status = AgentGatewayStatus.offline;
      _notify();
    }
  }

  Future<void> _registerReplacement(Registration previous, int epoch) async {
    // A disconnect can be observed before the connect action finishes publishing its state.
    await Future<void>.value();
    if (!eligible || epoch != _epoch) return;
    await _start(issuerOf(previous.tunnelUrl));
  }

  void pause() {
    if (_tunnel == null && !_starting && _pairing == null) return;
    _epoch++;
    final tunnel = _tunnel;
    _tunnel = null;
    _stopPairing(tunnel);
    _status = _registration == null ? AgentGatewayStatus.off : AgentGatewayStatus.paused;
    if (tunnel != null) unawaited(_close(tunnel));
    _notify();
  }

  Future<void> _close(DoorbellTunnel tunnel) async {
    try {
      await tunnel.close();
    } catch (_) {
      // The activation already prevents any further data delivery.
    }
  }

  void acceptNewConnections(bool accept) {
    final tunnel = _tunnel;
    if (!accept) {
      _stopPairing(tunnel);
    } else if (eligible && tunnel?.isConnected == true) {
      _pairMessage = null;
      tunnel!.acceptNewConnections();
      _acceptExpiry?.cancel();
      _acceptExpiry = Timer(const Duration(minutes: 10), () => acceptNewConnections(false));
    }
    _notify();
  }

  void _stopPairing(DoorbellTunnel? tunnel) {
    _acceptExpiry?.cancel();
    _acceptExpiry = null;
    tunnel?.stopAccepting();
    _clearPair();
  }

  void _clearPair() {
    _pairExpiry?.cancel();
    _pairExpiry = null;
    final previous = _pairing;
    _pairing = null;
    if (previous != null && !previous.choice.isCompleted) previous.choice.complete(null);
    if (previous != null && _biometricPair == previous) {
      _biometricPair = null;
      final waiting = _biometricResumed;
      _biometricResumed = null;
      if (waiting != null && !waiting.isCompleted) waiting.complete();
      unawaited(_cancelBiometrics());
    }
  }

  Future<void> _cancelBiometrics() async {
    try {
      await platform.cancelAuthentication();
    } catch (_) {
      // A result for this dismissed request is ignored.
    }
  }

  Future<PairDecision> _requestPair(PairRequest request, bool Function() available) async {
    const reject = PairDecision.reject();
    if (!available() ||
        !_foreground ||
        !accepting ||
        request.scopes.length != 1 ||
        request.scopes.single != agentGatewayReadScope ||
        _pairing != null) {
      return reject;
    }
    final accounts = await runtime.boundary.read(() async {
      final snapshot = await OrbitDao(runtime.db).snapshot();
      return snapshot.accounts.where((a) => !a.hidden && !a.deleted).toList();
    });
    final timeLeft = request.expiresAt.difference(DateTime.now());
    if (!available() || !_foreground || !accepting || timeLeft <= Duration.zero) return reject;
    final pair = _pairing = AgentGatewayPairing(request, accounts);
    _pairExpiry = Timer(timeLeft, () {
      _clearPair();
      _notify();
    });
    _notify();
    final selection = await pair.choice.future;
    if (selection == null || !available() || !_foreground || _pairing != pair) return reject;
    _biometricPair = pair;
    try {
      final ok = await platform.authenticate().timeout(request.expiresAt.difference(DateTime.now()));
      if (ok && !_foreground && available() && _pairing == pair) {
        final waiter = _biometricResumed = Completer<void>();
        await waiter.future.timeout(request.expiresAt.difference(DateTime.now()));
      }
      if (ok && available() && _foreground && _pairing == pair && request.expiresAt.isAfter(DateTime.now())) {
        pair.approved = selection;
        return const PairDecision.approve([agentGatewayReadScope]);
      }
      if (_pairing == pair) _pairMessage = 'Strong biometric approval is required.';
    } catch (_) {
      if (_pairing == pair) _pairMessage = 'Strong biometric approval is unavailable or expired.';
    } finally {
      if (_biometricPair == pair) {
        _biometricPair = null;
        _biometricResumed = null;
      }
      if (_pairing == pair && pair.approved == null) {
        _clearPair();
        _notify();
      }
    }
    return reject;
  }

  void choosePairing(Set<String>? accounts, {bool hideNotes = true}) {
    final pair = _pairing;
    if (pair == null || pair.choice.isCompleted) return;
    if (accounts == null || !eligible || !accepting) {
      _clearPair();
    } else {
      final selectable = pair.accounts.map((a) => a.id).toSet();
      if (!selectable.containsAll(accounts)) return;
      pair.choice.complete((accounts: Set.unmodifiable(accounts), hideNotes: hideNotes));
    }
    _notify();
  }

  bool _currentPair(AgentGatewayPairing pair, bool Function() available) =>
      _pairing == pair && available() && _foreground && pair.request.expiresAt.isAfter(DateTime.now());

  Future<void> _stage(StoredGrant grant, GatewayIdentity identity, int generation, bool Function() available) async {
    final pair = _pairing;
    final selection = pair?.approved;
    if (pair == null ||
        selection == null ||
        grant.clientId != pair.request.clientId ||
        !_currentPair(pair, available)) {
      throw GatewaySetupFailure.interrupted;
    }
    final staged = await policies.stage(
      identity,
      id: grant.grantId,
      clientId: grant.clientId,
      clientLabel: pair.request.clientName,
      accounts: selection.accounts,
      hideNotes: selection.hideNotes,
      generation: generation,
      eligible: () => _currentPair(pair, available),
    );
    if (!staged) throw GatewaySetupFailure.interrupted;
    pair.stagedGrant = grant.grantId;
  }

  bool _commitPair(
    PairRequest request,
    String id,
    int generation,
    bool Function() available,
    DoorbellTunnel tunnel,
  ) {
    final pair = _pairing;
    if (pair == null ||
        !identical(request, pair.request) ||
        pair.stagedGrant != id ||
        !_currentPair(pair, available) ||
        !policies.permits(id)) {
      return false;
    }
    unawaited(_activate(pair, id, generation, available, tunnel));
    return true;
  }

  Future<void> _activate(
    AgentGatewayPairing pair,
    String id,
    int generation,
    bool Function() available,
    DoorbellTunnel tunnel,
  ) async {
    var active = false;
    try {
      active = await policies.activate(id, generation, () => _currentPair(pair, available));
    } catch (_) {
      // Storage errors leave the staged grant ineligible.
    } finally {
      if (!active) {
        try {
          await tunnel.revokeGrant(id);
        } catch (_) {
          // Missing durable policy keeps the grant ineligible even if sync is unavailable.
        }
      }
      if (_pairing == pair) {
        _stopPairing(tunnel);
        _notify();
      }
    }
  }

  Future<List<AgentRemoteGrantRow>> connections() async {
    final registration = _registration;
    if (registration == null || !eligible) return [];
    return policies.connections(_identity(registration), runtime.datasetGeneration.value);
  }

  Future<List<AgentRemoteActivityRow>> activity() =>
      eligible ? policies.activity(runtime.datasetGeneration.value) : Future.value([]);

  Future<void> revoke(String id) async {
    if (!eligible) return;
    final local = policies.revoke(id, runtime.datasetGeneration.value);
    try {
      await local;
      final tunnel = _tunnel;
      if (tunnel != null) {
        await tunnel.revokeGrant(id);
      } else {
        await platform.grants.revoke(id, DateTime.now());
      }
    } finally {
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    pause();
    runtime.datasetGeneration.removeListener(pause);
    runtime.replacingDataset.removeListener(_checkExternalGate);
    runtime.readinessChanges.removeListener(_checkExternalGate);
    super.dispose();
  }
}
