import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/mcp/agent_ledger_read_executor.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';

/// Explicitly constructed, transport-neutral adapter. No listener, runtime registration or live access.
/// Each request owns its auth context and fresh snapshot; READ-ADAPTER-CONTRACT.md defines linearization.
class AgentRuntimeReadAdapter {
  AgentRuntimeReadAdapter(this.runtime, {AgentConnectionStore? connections})
    : _connections = connections ?? AgentConnectionStore.forRuntime(runtime),
      _executor = AgentLedgerReadExecutor(runtime.db) {
    if (!identical(_connections.db, runtime.db) ||
        !identical(_connections.boundary, runtime.boundary) ||
        !identical(_connections.generation, runtime.datasetGeneration)) {
      throw ArgumentError('Connection store must belong to the same runtime.');
    }
  }

  final OrbitRuntime runtime;
  final AgentConnectionStore _connections;
  final AgentLedgerReadExecutor _executor;
  bool _enabled = false;
  int _accessEpoch = 0;

  void setAccessEnabled(bool enabled) {
    if (_enabled != enabled) {
      _enabled = enabled;
      _accessEpoch++;
    }
  }

  bool _allowed(int epoch, int generation) =>
      _enabled &&
      epoch == _accessEpoch &&
      runtime.startup.value is StartupReady &&
      runtime.datasetGeneration.value == generation;

  Future<Object?> call(
    String? key,
    String toolName,
    Map<String, Object?> arguments, {
    required int expectedGeneration,
  }) {
    final epoch = _accessEpoch, args = Map<String, Object?>.of(arguments);
    bool allowed() => _allowed(epoch, expectedGeneration);
    return _safe(() async {
      if (!allowed() || key == null) throw const AgentRefusal('Agent access is unavailable.');
      // Canonical mutating authentication deliberately remains OUTSIDE the read lock.
      final authenticated = await _connections.authenticate(
        key,
        accessEnabled: allowed(),
        expectedGeneration: expectedGeneration,
      );
      if (authenticated == null || !allowed()) throw const AgentRefusal('Agent access is unavailable.');
      return callAuthenticated(
        key,
        toolName,
        args,
        authenticated: authenticated,
        expectedGeneration: expectedGeneration,
        accessAllowed: allowed,
      );
    });
  }

  /// Trusted protocol composition only: retain its canonical authenticated policy, never request fields.
  /// Revalidates that exact policy under the read boundary without repeating mutating authentication.
  Future<Object?> callAuthenticated(
    String key,
    String toolName,
    Map<String, Object?> arguments, {
    required AgentConnection authenticated,
    required int expectedGeneration,
    required bool Function() accessAllowed,
  }) {
    final epoch = _accessEpoch, args = Map<String, Object?>.of(arguments);
    bool allowed() => _allowed(epoch, expectedGeneration) && accessAllowed();
    return _safe(() async {
      if (!allowed()) throw const AgentRefusal('Agent access is unavailable.');
      return _connections.readAuthenticated(
        key,
        expectedConnection: authenticated,
        expectedGeneration: expectedGeneration,
        accessAllowed: allowed,
        read: (current) => _executor.read(toolName, args, current.caller),
      );
    });
  }

  static Future<T> _safe<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on FormatException {
      throw const AgentRefusal('Agent connection is unavailable.');
    } on StateError {
      throw const AgentRefusal('Orbit data changed or is unavailable. Retry the request.');
    } on AgentRefusal {
      rethrow;
    } catch (_) {
      throw const AgentRefusal('Orbit could not complete this read.');
    }
  }
}
