import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/features/agent/data/mcp/ledger_read_tools.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';

/// Shared ledger read execution. The invoking transport authenticates the caller and holds
/// the runtime's Restore read boundary for the entire call.
class AgentLedgerReadExecutor {
  AgentLedgerReadExecutor(OrbitDatabase db) : _tools = LedgerReadTools(OrbitDao(db).snapshot);

  final LedgerReadTools _tools;

  static List<McpTool> get definitions =>
      LedgerReadTools(() async => throw StateError('Definition-only provider')).tools;

  Future<Object?> read(
    String name,
    Map<String, Object?> args,
    AgentCaller caller,
  ) {
    if (!caller.may(AgentScope.read)) throw const AgentRefusal('Read permission is required.');
    final tool = _tools.tools.where((tool) => tool.name == name).firstOrNull;
    if (tool == null) throw const AgentRefusal('Unknown ledger read tool.');
    return tool.handler(args, caller);
  }
}
