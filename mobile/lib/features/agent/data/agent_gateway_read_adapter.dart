import 'dart:async';

import 'package:doorbell/doorbell.dart';
import 'package:orbit/features/agent/data/agent_gateway_catalog.dart';
import 'package:orbit/features/agent/data/agent_gateway_store.dart';
import 'package:orbit/features/agent/data/mcp/agent_ledger_read_executor.dart';
import 'package:orbit/features/agent/domain/agent_rate_limiter.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';

/// One disposable authorization context per gateway activation. The owner supplies a guard that
/// turns false synchronously on an Orbit lock, background, module disable, Restore or gateway switch.
class AgentGatewayReadAdapter {
  AgentGatewayReadAdapter({
    required this.store,
    required this.gateway,
    required this.limiter,
    required this.eligible,
  }) : _executor = AgentLedgerReadExecutor(store.runtime.db),
       _generation = store.runtime.datasetGeneration.value;

  final AgentGatewayStore store;
  final GatewayIdentity gateway;
  final AgentRateLimiter limiter;
  final bool Function() eligible;
  final AgentLedgerReadExecutor _executor;
  final int _generation;
  final _attempts = <String, _ReadAttempt>{};

  bool _available(CallContext context) =>
      !context.isCancelled && eligible() && store.isCurrent(_generation) && store.permits(context.grant.grantId);

  Future<bool> authorize(CallContext context) async {
    final grant = context.grant;
    if (!_available(context) ||
        grant.grantId == 'dev' ||
        grant.scopes.length != 1 ||
        grant.scopes.single != agentGatewayReadScope) {
      return false;
    }
    final policy = await store.current(grant.grantId, gateway, _generation);
    if (policy == null || policy.row.clientId != grant.clientId || !_available(context)) return false;
    final admitted = limiter.tryAcquire(policy.caller) == AgentAdmission.allowed;
    _attempts[context.requestId] = _ReadAttempt(context, policy, admitted);
    return admitted;
  }

  _ReadAttempt? _attempt(CallContext context) {
    final attempt = _attempts[context.requestId];
    return identical(attempt?.context, context) ? attempt : null;
  }

  /// No asynchronous work between this test and the SDK's socket enqueue.
  bool canSend(CallContext context) => _attempt(context) != null && _available(context);

  void audit(AuditEvent event) {
    final attempt = _attempts[event.requestId];
    if (attempt == null) return;
    attempt
      ..name = event.name
      ..outcome = switch (event.outcome) {
        'ok' => GatewayReadOutcome.delivered,
        'invalid' => GatewayReadOutcome.invalid,
        'denied' || 'refused' => GatewayReadOutcome.refused,
        _ => GatewayReadOutcome.failed,
      };
  }

  void finish(CallContext context, bool sent) {
    final attempt = _attempt(context);
    if (attempt == null) return;
    _attempts.remove(context.requestId);
    final outcome = !attempt.admitted
        ? GatewayReadOutcome.limited
        : !sent
        ? GatewayReadOutcome.interrupted
        : attempt.outcome;
    unawaited(_record(attempt, outcome));
  }

  Future<void> _record(_ReadAttempt attempt, GatewayReadOutcome outcome) async {
    try {
      await store.record(attempt.policy, attempt.name, outcome, _generation);
    } catch (_) {
      // A local metadata write cannot extend the call or leak an internal error.
    }
  }

  Future<Object> read(String name, Map<String, Object?> arguments, CallContext context) async {
    final attempt = _attempt(context);
    if (attempt == null || !attempt.admitted || !_available(context) || !isGatewayReadTool(name)) {
      throw const ToolRefusal('Orbit read access is unavailable.');
    }
    final args = Map<String, Object?>.of(arguments);
    try {
      return await store.runtime.boundary.read(() async {
        if (!_available(context)) throw const AgentRefusal('Orbit read access is unavailable.');
        final current = await store.currentInRead(attempt.policy.row.id, gateway, _generation);
        final original = attempt.policy.row;
        if (current == null ||
            current.row.clientId != original.clientId ||
            current.row.accountIds != original.accountIds ||
            current.row.hideNotes != original.hideNotes ||
            current.row.activatedAt != original.activatedAt ||
            !_available(context)) {
          throw const AgentRefusal('Orbit read access changed.');
        }
        final result = await _executor.read(name, args, current.caller);
        if (!_available(context) || result == null) throw const AgentRefusal('Orbit read access is unavailable.');
        return result;
      });
    } on AgentRefusal catch (refusal) {
      throw ToolRefusal(refusal.message);
    } catch (_) {
      throw const ToolRefusal('Orbit could not complete this read.');
    }
  }
}

class _ReadAttempt {
  _ReadAttempt(this.context, this.policy, this.admitted);

  final CallContext context;
  final AgentGatewayPolicy policy;
  final bool admitted;
  String name = '';
  GatewayReadOutcome outcome = GatewayReadOutcome.failed;
}
