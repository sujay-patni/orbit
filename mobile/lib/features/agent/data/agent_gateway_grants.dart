import 'package:doorbell/doorbell.dart';
import 'package:orbit/features/agent/data/agent_gateway_catalog.dart';
import 'package:orbit/features/agent/data/agent_gateway_store.dart';

/// Restricts encrypted SDK grants to local policies bound to this installation.
class AgentGatewayGrants implements GrantStore {
  AgentGatewayGrants({
    required this.native,
    required this.policies,
    required this.gateway,
    required this.generation,
    required this.stage,
  });

  final GrantStore native;
  final AgentGatewayStore policies;
  final GatewayIdentity gateway;
  final int generation;
  final Future<void> Function(StoredGrant grant) stage;

  @override
  Future<List<StoredGrant>> all() async {
    if (!policies.isCurrent(generation)) return [];
    final stored = await native.all();
    final result = <StoredGrant>[];
    await policies.runtime.boundary.read(() async {
      for (final grant in stored) {
        if (!grant.isActive || grant.scopes.length != 1 || grant.scopes.single != agentGatewayReadScope) continue;
        final policy = await policies.currentInRead(grant.grantId, gateway, generation);
        if (policy?.row.clientId == grant.clientId) result.add(grant);
      }
    });
    return policies.isCurrent(generation) ? result.where((g) => policies.permits(g.grantId)).toList() : [];
  }

  @override
  Future<void> put(StoredGrant grant) async {
    await stage(grant);
    await native.put(grant);
  }

  @override
  Future<void> revoke(String grantId, DateTime at) async {
    try {
      await policies.revoke(grantId, generation);
    } finally {
      await native.revoke(grantId, at);
    }
  }
}
