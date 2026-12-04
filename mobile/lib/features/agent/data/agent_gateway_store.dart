import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/features/agent/data/agent_gateway_catalog.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/backup/backup.dart' show RestoreMutationBoundary;

typedef GatewayIdentity = ({String issuer, String installId});

/// The app supplies its authoritative dataset and recovery signals to the gateway feature.
class AgentGatewayRuntime {
  const AgentGatewayRuntime({
    required this.db,
    required this.boundary,
    required this.datasetGeneration,
    required this.replacingDataset,
    required this.readinessChanges,
    required this.isReady,
    required this.sampleMode,
  });

  final OrbitDatabase db;
  final RestoreMutationBoundary boundary;
  final ValueListenable<int> datasetGeneration;
  final ValueListenable<bool> replacingDataset;
  final Listenable readinessChanges;
  final bool Function() isReady;
  final bool sampleMode;
}

class AgentGatewayPolicy {
  AgentGatewayPolicy._(this.row, List<String> accounts) : accountIds = Set.unmodifiable(accounts);

  final AgentRemoteGrantRow row;
  final Set<String> accountIds;

  AgentCaller get caller => AgentCaller(
    connectionId: row.id,
    name: row.clientLabel,
    scopes: const {AgentScope.read},
    allowedAccountIds: accountIds,
    hideNotes: row.hideNotes,
  );
}

enum GatewayReadOutcome { delivered, refused, invalid, failed, interrupted, limited }

/// Device-only policy and metadata. All mutations share the data replacement boundary.
class AgentGatewayStore {
  AgentGatewayStore(this.runtime, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final AgentGatewayRuntime runtime;
  final DateTime Function() _clock;
  final _revoked = <String>{};

  bool permits(String grantId) => !_revoked.contains(grantId);
  OrbitDatabase get _db => runtime.db;
  static const activityLimit = 200;
  static const activityAge = Duration(days: 30);

  bool isCurrent(int generation) =>
      !runtime.sampleMode &&
      !runtime.replacingDataset.value &&
      runtime.isReady() &&
      runtime.datasetGeneration.value == generation;

  Future<T?> _mutate<T>(int generation, Future<T> Function() action) => runtime.boundary.mutate(() async {
    if (!isCurrent(generation)) return null;
    return _db.transaction(action);
  });

  Future<AgentRemoteGrantRow?> _row(String id) =>
      (_db.select(_db.agentRemoteGrants)..where((row) => row.id.equals(id))).getSingleOrNull();

  /// A staged row is ineligible until the SDK's post-persistence pairing guard commits it.
  Future<bool> stage(
    GatewayIdentity gateway, {
    required String id,
    required String clientId,
    required String clientLabel,
    required Set<String> accounts,
    required bool hideNotes,
    required int generation,
    required bool Function() eligible,
  }) async {
    final encoded = jsonEncode(accounts.toList()..sort());
    final cleanLabel = clientLabel.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
    final label = String.fromCharCodes(cleanLabel.runes.take(120));
    final createdAt = _clock().millisecondsSinceEpoch;
    return await _mutate(generation, () async {
          if (!eligible()) return false;
          await _db
              .into(_db.agentRemoteGrants)
              .insert(
                AgentRemoteGrantRow(
                  id: id,
                  issuer: gateway.issuer,
                  installId: gateway.installId,
                  clientId: clientId,
                  clientLabel: label.isEmpty ? 'Agent' : label,
                  accountIds: encoded,
                  hideNotes: hideNotes,
                  createdAt: createdAt,
                ),
              );
          return eligible();
        }) ??
        false;
  }

  Future<bool> activate(String id, int generation, bool Function() eligible) async {
    try {
      return await _mutate(generation, () async {
            if (!eligible() || !permits(id)) return false;
            final count =
                await (_db.update(_db.agentRemoteGrants)
                      ..where((row) => row.id.equals(id) & row.revokedAt.isNull() & row.activatedAt.isNull()))
                    .write(AgentRemoteGrantsCompanion(activatedAt: Value(_clock().millisecondsSinceEpoch)));
            if (!eligible() || !permits(id)) throw const _ApprovalEnded();
            return count == 1;
          }) ??
          false;
    } on _ApprovalEnded {
      return false;
    }
  }

  Future<void> revoke(String id, int generation) async {
    _revoked.add(id);
    await _mutate(generation, () async {
      await (_db.update(_db.agentRemoteGrants)..where((row) => row.id.equals(id) & row.revokedAt.isNull())).write(
        AgentRemoteGrantsCompanion(revokedAt: Value(_clock().millisecondsSinceEpoch)),
      );
    });
  }

  Future<void> revokeInstallation(GatewayIdentity gateway, int generation) async {
    await _mutate(generation, () async {
      await (_db.update(_db.agentRemoteGrants)..where(
            (r) => r.issuer.equals(gateway.issuer) & r.installId.equals(gateway.installId) & r.revokedAt.isNull(),
          ))
          .write(AgentRemoteGrantsCompanion(revokedAt: Value(_clock().millisecondsSinceEpoch)));
    });
  }

  Future<AgentGatewayPolicy?> current(String id, GatewayIdentity gateway, int generation) =>
      runtime.boundary.read(() => currentInRead(id, gateway, generation));

  /// Only call while holding the runtime's read boundary.
  Future<AgentGatewayPolicy?> currentInRead(String id, GatewayIdentity gateway, int generation) async {
    if (!isCurrent(generation) || !permits(id)) return null;
    final row = await _row(id);
    if (row == null ||
        row.issuer != gateway.issuer ||
        row.installId != gateway.installId ||
        row.revokedAt != null ||
        row.activatedAt == null ||
        !isCurrent(generation) ||
        !permits(id)) {
      return null;
    }
    try {
      final accounts = (jsonDecode(row.accountIds) as List<Object?>).cast<String>();
      return AgentGatewayPolicy._(row, accounts);
    } on Object {
      return null;
    }
  }

  Future<List<AgentRemoteGrantRow>> connections(GatewayIdentity gateway, int generation) =>
      runtime.boundary.read(() async {
        if (!isCurrent(generation)) return [];
        final rows =
            await (_db.select(_db.agentRemoteGrants)
                  ..where(
                    (r) =>
                        r.issuer.equals(gateway.issuer) &
                        r.installId.equals(gateway.installId) &
                        r.activatedAt.isNotNull(),
                  )
                  ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]))
                .get();
        return isCurrent(generation) ? rows : [];
      });

  Future<void> record(
    AgentGatewayPolicy policy,
    String tool,
    GatewayReadOutcome outcome,
    int generation,
  ) async {
    final now = _clock();
    await _mutate(generation, () async {
      await _db
          .into(_db.agentRemoteActivity)
          .insert(
            AgentRemoteActivityCompanion.insert(
              grantId: policy.row.id,
              clientLabel: policy.row.clientLabel,
              tool: isGatewayReadTool(tool) ? tool : 'request',
              outcome: outcome.name,
              createdAt: now.millisecondsSinceEpoch,
            ),
          );
      await (_db.update(_db.agentRemoteGrants)..where((r) => r.id.equals(policy.row.id))).write(
        AgentRemoteGrantsCompanion(lastUsedAt: Value(now.millisecondsSinceEpoch)),
      );
      await _db.customStatement(
        'DELETE FROM agent_remote_activity WHERE createdAt < ? OR id NOT IN '
        '(SELECT id FROM agent_remote_activity ORDER BY createdAt DESC, id DESC LIMIT ?)',
        [now.subtract(activityAge).millisecondsSinceEpoch, activityLimit],
      );
    });
  }

  Future<List<AgentRemoteActivityRow>> activity(int generation) => runtime.boundary.read(() async {
    if (!isCurrent(generation)) return [];
    final minimum = _clock().subtract(activityAge).millisecondsSinceEpoch;
    final rows =
        await (_db.select(_db.agentRemoteActivity)
              ..where((r) => r.createdAt.isBiggerOrEqualValue(minimum))
              ..orderBy([(r) => OrderingTerm.desc(r.createdAt), (r) => OrderingTerm.desc(r.id)])
              ..limit(activityLimit))
            .get();
    return isCurrent(generation) ? rows : [];
  });
}

class _ApprovalEnded implements Exception {
  const _ApprovalEnded();
}
