import 'package:doorbell/doorbell.dart';
import 'package:orbit/features/agent/data/mcp/agent_ledger_read_executor.dart';
import 'package:orbit/features/agent/data/mcp/ledger_read_tools.dart';

const agentGatewayReadScope = 'orbit:ledger.read';

/// The keys are the remote allowlist. The USB catalog can evolve independently.
const _layouts = <String, (String, Map<String, Object?>)>{
  'orbit_list_accounts': (
    'accounts',
    {'id': _text, 'name': _text, 'currency': _text, 'balanceMinor': _maybeInteger, 'note': _text},
  ),
  'orbit_list_transactions': (
    'transactions',
    {
      'id': _text,
      'type': _text,
      'dateEpochMs': _integer,
      'accountId': _text,
      'currency': _text,
      'amountMinor': _integer,
      'toAccountId': _maybeText,
      'toCurrency': _maybeText,
      'toAmountMinor': _maybeInteger,
      'categoryId': _maybeText,
      'tags': _text,
      'note': _text,
      'description': _text,
      'updatedAt': _integer,
    },
  ),
  'orbit_list_categories': (
    'categories',
    {'id': _text, 'name': _text, 'type': _text, 'parentId': _maybeText, 'archived': _boolean},
  ),
  'orbit_list_tags': ('tags', {'id': _text, 'name': _text}),
  'orbit_list_recurring': (
    'recurring',
    {
      'id': _text,
      'type': _text,
      'accountId': _text,
      'toAccountId': _maybeText,
      'amountMinor': _integer,
      'currency': _text,
      'categoryId': _maybeText,
      'frequency': _text,
      'nextEpochDay': _integer,
      'endEpochDay': _maybeInteger,
      'active': _boolean,
      'note': _text,
      'description': _text,
      'tags': _text,
    },
  ),
};

bool isGatewayReadTool(String name) => _layouts.containsKey(name);

DoorbellCatalog orbitGatewayCatalog({
  required bool audit,
  required Future<Object> Function(String name, Map<String, Object?> args, CallContext context) read,
}) {
  final definitions = {for (final definition in AgentLedgerReadExecutor.definitions) definition.name: definition};
  return DoorbellCatalog(
    app: AppInfo(
      id: audit ? 'app.orbit.audit' : 'app.orbit',
      name: 'Orbit',
      version: '0.6.0',
    ),
    scopes: const [Scope(agentGatewayReadScope, 'Read ledger', 'Read selected accounts and ledger metadata')],
    tools: [
      for (final MapEntry(key: name, value: layout) in _layouts.entries)
        ToolSpec(
          name: name,
          title: definitions[name]!.title,
          description: definitions[name]!.description,
          scope: agentGatewayReadScope,
          inputSchema: definitions[name]!.inputSchema,
          outputSchema: _object({
            layout.$1: {'type': 'array', 'items': _object(layout.$2)},
            'nextOffset': _maybeInteger,
            if (layout.$1 == 'accounts') ...{
              'asOf': const {'type': 'string', 'format': 'date'},
              'coverage': _text,
            },
          }),
          annotations: const ToolAnnotations.read(),
          maxPageSize: LedgerReadTools.maxPage,
          handler: (args, context) => read(name, args, context),
        ),
    ],
  );
}

Map<String, Object?> _object(Map<String, Object?> fields) => {
  'type': 'object',
  'properties': fields,
  'required': fields.keys.toList(),
  'additionalProperties': false,
};

const _text = {'type': 'string'};
const _integer = {'type': 'integer'};
const _boolean = {'type': 'boolean'};
const _maybeText = {
  'type': ['string', 'null'],
};
const _maybeInteger = {
  'type': ['integer', 'null'],
};
