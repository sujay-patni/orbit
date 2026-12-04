import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_entry_writes.dart';
import 'package:orbit/features/agent/data/agent_runtime_read_adapter.dart';
import 'package:orbit/features/agent/data/mcp/agent_ledger_read_executor.dart';
import 'package:orbit/features/agent/domain/agent_rate_limiter.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';

/// Explicit transport-neutral endpoint: the five reads, plus `orbit_preview_entry` / `orbit_commit` once
/// [attachWrites] / [attachStore] gave it the app's ledger store (write scope only; commits admitted against the
/// connection's hourly write budget). Own one instance across requests/reconnects; MCP-ENDPOINT-CONTRACT.md
/// defines ordering/accounting.
class AgentRuntimeMcpReadEndpoint {
  AgentRuntimeMcpReadEndpoint(this.runtime, {AgentConnectionStore? connections, AgentRateLimiter? limiter})
    : _connections = connections ?? AgentConnectionStore.forRuntime(runtime),
      _limiter = limiter ?? AgentRateLimiter() {
    _reads = AgentRuntimeReadAdapter(runtime, connections: _connections);
  }

  final OrbitRuntime runtime;
  final AgentConnectionStore _connections;
  final AgentRateLimiter _limiter;
  late final AgentRuntimeReadAdapter _reads;
  AgentEntryWrites? _writes;
  bool _enabled = false;
  int _epoch = 0;

  static const writeLimitMessage = AgentEntryWrites.writeLimitMessage;

  /// Exposes the write tools over the app's one [LedgerStore] (its guards and change notifications).
  void attachStore(LedgerStore store) => attachWrites(AgentEntryWrites(store, _connections));

  /// Same as [attachStore] with a prepared [AgentEntryWrites] (tests inject clocks); it must use this endpoint's
  /// connection store. Previews live in that one instance across requests.
  void attachWrites(AgentEntryWrites writes) {
    if (!identical(writes.connections, _connections)) throw ArgumentError('Writes must share the connection store.');
    if (!identical(writes.runtime, runtime)) throw ArgumentError('Writes must use this runtime.');
    _writes?.clearPreviews();
    _writes = writes;
  }

  void setAccessEnabled(bool enabled) {
    if (_enabled != enabled) {
      _enabled = enabled;
      _epoch++;
      _reads.setAccessEnabled(enabled);
      _writes?.clearPreviews();
    }
  }

  Future<McpHttpResponse> handle(McpHttpRequest incoming) async {
    final request = McpHttpRequest(incoming.method, incoming.headers, incoming.body);
    final epoch = _epoch, generation = runtime.datasetGeneration.value;
    bool allowed() =>
        _enabled &&
        epoch == _epoch &&
        runtime.startup.value is StartupReady &&
        runtime.datasetGeneration.value == generation;
    ({String key, AgentConnection connection})? authentication;
    var attempted = false;
    try {
      // Reuse canonical metadata, replacing every handler: direct DAO handlers are never registered.
      final definitions = AgentLedgerReadExecutor.definitions;
      final server = McpServer(
        authenticate: (header) async {
          if (attempted) throw StateError('Protocol authentication repeated');
          attempted = true;
          if (!allowed() || header == null || header.length < 7 || header.substring(0, 7).toLowerCase() != 'bearer ') {
            return null;
          }
          final key = header.substring(7);
          final current = await _connections.authenticate(
            key,
            accessEnabled: allowed(),
            expectedGeneration: generation,
          );
          if (current == null || !allowed()) return null;
          // Trusted endpoint classification: ALL authenticated POST attempts, including invalid RPCs, are reads here.
          if (_limiter.tryAcquire(current.caller) != AgentAdmission.allowed) throw const _AdmissionRefused();
          authentication = (key: key, connection: current);
          return current.caller;
        },
        tools: [
          for (final definition in definitions)
            McpTool(
              name: definition.name,
              title: definition.title,
              description: definition.description,
              inputSchema: definition.inputSchema,
              scope: definition.scope,
              readOnly: definition.readOnly,
              handler: (args, _) async {
                final context = authentication;
                if (context == null || !allowed()) throw const AgentRefusal('Agent access is unavailable.');
                return _reads.callAuthenticated(
                  context.key,
                  definition.name,
                  args,
                  authenticated: context.connection,
                  expectedGeneration: generation,
                  accessAllowed: allowed,
                );
              },
            ),
          if (_writes case final writes?) ..._writeTools(writes, () => authentication, generation, allowed),
        ],
      );
      final response = await server.handle(request);
      final context = authentication;
      if (context == null) return response; // Core pre-auth 405/403/401; no financial data.
      // Also protect metadata/handshakes and results after core async formatting, without nesting auth.
      try {
        return await _connections.readAuthenticated(
          context.key,
          expectedConnection: context.connection,
          expectedGeneration: generation,
          accessAllowed: allowed,
          read: (_) async => response,
        );
      } on AgentRefusal {
        return _unauthorized;
      } on FormatException {
        return _unauthorized;
      } on StateError {
        return _unauthorized;
      }
    } on _AdmissionRefused {
      return const McpHttpResponse(429);
    } catch (_) {
      return const McpHttpResponse(503);
    }
  }

  static const _unauthorized = McpHttpResponse(401, null, {'www-authenticate': 'Bearer'});

  /// Write tools run outside any read boundary: AgentEntryWrites takes the ledger's own mutation boundary and
  /// re-checks write scope and policy inside it. The core server hides them from, and refuses them for, callers
  /// without write scope before a handler runs.
  List<McpTool> _writeTools(
    AgentEntryWrites writes,
    ({String key, AgentConnection connection})? Function() authentication,
    int generation,
    bool Function() allowed,
  ) {
    AgentConnection current() {
      final context = authentication();
      if (context == null || !allowed()) throw const AgentRefusal('Agent access is unavailable.');
      return context.connection;
    }

    return [
      McpTool(
        name: 'orbit_preview_entry',
        title: 'Preview an entry',
        description:
            'Checks one expense, income or transfer entry and shows what would be saved. Saves nothing. Returns a '
            'previewId for orbit_commit, valid for 10 minutes. Amounts are positive integers in minor units (paise). '
            'A transfer moves money from account_id to to_account_id (same currency) and has no category.',
        inputSchema: _previewSchema,
        scope: AgentScope.write,
        readOnly: true,
        handler: (args, _) => writes.preview(current(), args, expectedGeneration: generation),
      ),
      McpTool(
        name: 'orbit_preview_edit',
        title: 'Preview an edit',
        description:
            'Checks a change to one existing entry: its category (recategorise), its tags (the list replaces the '
            'current tags; [] clears them) or its note. Saves nothing. Returns a previewId for orbit_commit, valid '
            'for 10 minutes. Entries of shared expenses, trades, goals or captured bills cannot be changed here.',
        inputSchema: _editSchema,
        scope: AgentScope.write,
        readOnly: true,
        handler: (args, _) => writes.previewEdit(current(), args, expectedGeneration: generation),
      ),
      McpTool(
        name: 'orbit_preview_budget',
        title: 'Preview a budget amount',
        description:
            'Checks a new amount for an existing monthly budget: category_id names the budget (leave it out for the '
            'overall "All" budget). With month (yyyy-MM) only that month changes; without it the default amount '
            'changes from next month on. Amounts are positive integers in minor units. Weekly budgets are changed '
            'on the phone. Saves nothing; returns a previewId for orbit_commit.',
        inputSchema: _budgetSchema,
        scope: AgentScope.write,
        readOnly: true,
        handler: (args, _) => writes.previewBudget(current(), args, expectedGeneration: generation),
      ),
      McpTool(
        name: 'orbit_preview_trash',
        title: 'Preview moving entries to Trash',
        description:
            'Checks moving 1–100 entries to Trash (restorable from Orbit, or with orbit_preview_undo). Saves nothing. '
            'Needs the Trash permission. Returns a previewId for orbit_commit, valid for 10 minutes. Entries of '
            'shared expenses, trades, goals or captured bills cannot be moved here.',
        inputSchema: _trashSchema,
        scope: AgentScope.trash,
        readOnly: true,
        handler: (args, _) => writes.previewTrash(current(), args, expectedGeneration: generation),
      ),
      McpTool(
        name: 'orbit_preview_undo',
        title: 'Preview undoing a change',
        description:
            'Checks undoing one change this connection made (historyId from orbit_commit): an added entry goes to '
            'Trash, an edit gets its previous values back, entries moved to Trash come back. Refused if the entries '
            'changed since. Saves nothing. Needs the Trash permission. Returns a previewId for orbit_commit.',
        inputSchema: _undoSchema,
        scope: AgentScope.trash,
        readOnly: true,
        handler: (args, _) => writes.previewUndo(current(), args, expectedGeneration: generation),
      ),
      McpTool(
        name: 'orbit_commit',
        title: 'Save a previewed entry',
        description:
            'Saves the change from an orbit_preview_* tool once the user agreed. request_key identifies this save: '
            'sending the same request_key again returns already_saved and saves nothing.',
        inputSchema: _commitSchema,
        scope: AgentScope.write,
        handler: (args, _) async {
          if (args.keys.any((k) => k != 'preview_id' && k != 'request_key')) {
            throw const AgentRefusal('Unsupported argument.');
          }
          final previewId = args['preview_id'], requestKey = args['request_key'];
          if (previewId is! String || previewId.isEmpty || previewId.length > 200) {
            throw const AgentRefusal('preview_id is required.');
          }
          if (requestKey is! String) throw const AgentRefusal('request_key must be 1–200 printable characters.');
          final connection = current();
          // The write slot is taken inside the save block after every check, and given back if nothing was saved.
          return writes.commit(
            connection,
            previewId: previewId,
            requestKey: requestKey,
            admission: _LimiterAdmission(_limiter, connection.caller),
          );
        },
      ),
    ];
  }

  static const _previewSchema = <String, Object?>{
    'type': 'object',
    'properties': {
      'type': {
        'type': 'string',
        'enum': ['expense', 'income', 'transfer'],
      },
      'account_id': {'type': 'string', 'minLength': 1, 'description': 'The source account for a transfer'},
      'to_account_id': {'type': 'string', 'minLength': 1, 'description': 'Transfers only: the destination account'},
      'amount': {'type': 'integer', 'minimum': 1, 'description': 'Minor units, e.g. 45000 = ₹450.00'},
      'date': {'type': 'string', 'format': 'date', 'description': 'yyyy-MM-dd'},
      'category_id': {'type': 'string', 'minLength': 1},
      'note': {'type': 'string', 'maxLength': 500},
    },
    'required': ['type', 'account_id', 'amount', 'date'],
    'additionalProperties': false,
  };

  static const _editSchema = <String, Object?>{
    'type': 'object',
    'properties': {
      'entry_id': {'type': 'string', 'minLength': 1},
      'category_id': {'type': 'string', 'minLength': 1},
      'tags': {
        'type': 'array',
        'items': {'type': 'string', 'minLength': 1},
        'maxItems': 50,
      },
      'note': {'type': 'string', 'maxLength': 500},
    },
    'required': ['entry_id'],
    'additionalProperties': false,
  };

  static const _budgetSchema = <String, Object?>{
    'type': 'object',
    'properties': {
      'category_id': {'type': 'string', 'minLength': 1},
      'amount': {'type': 'integer', 'minimum': 1, 'description': 'Minor units, e.g. 500000 = ₹5,000.00'},
      'month': {'type': 'string', 'pattern': r'^\d{4}-\d{2}$', 'description': 'yyyy-MM; omit for the default'},
    },
    'required': ['amount'],
    'additionalProperties': false,
  };

  static const _trashSchema = <String, Object?>{
    'type': 'object',
    'properties': {
      'entry_ids': {
        'type': 'array',
        'items': {'type': 'string', 'minLength': 1},
        'minItems': 1,
        'maxItems': 100,
      },
    },
    'required': ['entry_ids'],
    'additionalProperties': false,
  };

  static const _undoSchema = <String, Object?>{
    'type': 'object',
    'properties': {
      'history_id': {'type': 'string', 'minLength': 1},
    },
    'required': ['history_id'],
    'additionalProperties': false,
  };

  static const _commitSchema = <String, Object?>{
    'type': 'object',
    'properties': {
      'preview_id': {'type': 'string', 'minLength': 1},
      'request_key': {'type': 'string', 'minLength': 1, 'maxLength': 200},
    },
    'required': ['preview_id', 'request_key'],
    'additionalProperties': false,
  };
}

class _LimiterAdmission implements AgentWriteAdmission {
  _LimiterAdmission(this._limiter, this._caller);
  final AgentRateLimiter _limiter;
  final AgentCaller _caller;
  int? _slot;

  @override
  bool reserve() => (_slot ??= _limiter.reserveWrite(_caller)) != null;

  @override
  void release() {
    if (_slot case final slot?) _limiter.releaseWrite(_caller, slot);
    _slot = null;
  }
}

class _AdmissionRefused implements Exception {
  const _AdmissionRefused();
}
