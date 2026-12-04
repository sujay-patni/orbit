import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';

const reader = AgentCaller(
  connectionId: 'reader',
  name: 'Synthetic reader',
  scopes: {AgentScope.read},
  hiddenAccountIds: {'hidden'},
  hideNotes: true,
);
const writer = AgentCaller(
  connectionId: 'writer',
  name: 'Synthetic writer',
  scopes: {AgentScope.read, AgentScope.write},
);
const meta = {
  'io.modelcontextprotocol/protocolVersion': McpServer.modern,
  'io.modelcontextprotocol/clientCapabilities': <String, Object?>{},
};

McpHttpRequest request(
  String method, {
  Map<String, Object?> params = const {},
  Map<String, String> headers = const {},
  Object? id = 1,
  bool modern = true,
  bool notification = false,
}) {
  return McpHttpRequest(
    'POST',
    {
      'Authorization': 'Bearer reader',
      if (modern) ...{
        'MCP-Protocol-Version': McpServer.modern,
        'Mcp-Method': method,
        if (method == 'tools/call') 'Mcp-Name': '${params['name']}',
      },
      ...headers,
    },
    jsonEncode({
      'jsonrpc': '2.0',
      if (!notification) 'id': id,
      'method': method,
      'params': {if (modern) '_meta': meta, ...params},
    }),
  );
}

Map<String, Object?> result(McpHttpResponse r) => r.body!['result'] as Map<String, Object?>;
int error(McpHttpResponse r) => (r.body!['error'] as Map)['code'] as int;

void main() {
  late McpServer server;
  late int calls;
  late AgentCaller? receivedCaller;
  McpTool tool(
    String name, {
    AgentScope scope = AgentScope.read,
    Future<Object?> Function(Map<String, Object?>, AgentCaller)? handler,
  }) => McpTool(
    name: name,
    title: name,
    description: 'Synthetic test tool',
    inputSchema: const {'type': 'object'},
    scope: scope,
    readOnly: scope == AgentScope.read,
    handler:
        handler ??
        (args, caller) async {
          calls++;
          receivedCaller = caller;
          return {'ok': true};
        },
  );

  setUp(() {
    calls = 0;
    receivedCaller = null;
    server = McpServer(
      authenticate: (key) async => switch (key) {
        'Bearer reader' => reader,
        'Bearer writer' => writer,
        _ => null,
      },
      tools: [
        tool('read'),
        tool('write', scope: AgentScope.write),
        tool('trash', scope: AgentScope.trash),
      ],
    );
  });

  test('discovery and ping work without a handshake or optional client identity', () async {
    final response = await server.handle(request('server/discover', id: 'discover'));
    expect(response.status, 200);
    expect(response.headers['content-type'], 'application/json; charset=utf-8');
    expect(response.body!['id'], 'discover');
    expect(result(response)['resultType'], 'complete');
    expect(result(response)['supportedVersions'], McpServer.supported);
    expect(result(response)['cacheScope'], 'private');
    expect(result(await server.handle(request('ping')))['resultType'], 'complete');
  });

  test('listing and calling enforce the authenticated scopes every time', () async {
    final listed = result(await server.handle(request('tools/list')))['tools'] as List;
    expect(listed.map((t) => (t as Map)['name']), ['read']);
    final denied = await server.handle(request('tools/call', params: {'name': 'write'}));
    expect(error(denied), -32602);
    expect(calls, 0);
    final granted = await server.handle(
      request('tools/call', params: {'name': 'write'}, headers: {'Authorization': 'Bearer writer'}),
    );
    expect(result(granted)['isError'], false);
    expect(calls, 1);
    expect(receivedCaller, same(writer));
    final revoked = await server.handle(
      request('tools/call', params: {'name': 'read'}, headers: {'Authorization': 'revoked'}),
    );
    expect(revoked.status, 401);
    expect(calls, 1);
  });

  test('handler receives privacy policy from credentials, never request identity', () async {
    await server.handle(
      request(
        'tools/call',
        params: {'name': 'read', 'connectionId': 'writer', 'hideNotes': false, 'hiddenAccountIds': []},
      ),
    );
    expect(receivedCaller, same(reader));
    expect(receivedCaller!.hiddenAccountIds, {'hidden'});
    expect(receivedCaller!.hideNotes, true);
  });

  test('rejects Origin and unsupported HTTP methods without invoking a tool', () async {
    expect(
      (await server.handle(
        request('tools/call', params: {'name': 'read'}, headers: {'Origin': 'https://untrusted.invalid'}),
      )).status,
      403,
    );
    for (final method in ['GET', 'DELETE', 'PUT']) {
      final r = await server.handle(McpHttpRequest(method, const {}, ''));
      expect(r.status, 405);
      expect(r.headers['allow'], 'POST');
    }
    expect(calls, 0);
  });

  test('malformed JSON, batches and invalid request IDs never dispatch', () async {
    for (final raw in ['{', '[]', 'null', '{"jsonrpc":"2.0","id":1,"result":{}}']) {
      final r = await server.handle(McpHttpRequest('POST', {'Authorization': 'Bearer reader'}, raw));
      expect(r.status, 400);
      expect(error(r), raw == '{' ? -32700 : -32600);
    }
    for (final id in [null, true, 1.5, <Object?>[], <Object?, Object?>{}]) {
      final r = await server.handle(request('tools/call', params: {'name': 'read'}, id: id));
      expect(error(r), -32600);
      expect(r.body!.containsKey('id'), false);
    }
    expect(calls, 0);
  });

  test('params and metadata must be objects', () async {
    for (final value in [null, 1, 'invalid', <Object?>[]]) {
      final body = {'jsonrpc': '2.0', 'id': 1, 'method': 'tools/call', 'params': value};
      expect(
        error(await server.handle(McpHttpRequest('POST', {'Authorization': 'Bearer reader'}, jsonEncode(body)))),
        -32602,
      );
      expect(error(await server.handle(request('tools/call', params: {'name': 'read', '_meta': value}))), -32602);
    }
    expect(calls, 0);
  });

  test('modern required version and capabilities are checked on every request', () async {
    for (final invalid in <Map<String, Object?>>[
      {},
      {'io.modelcontextprotocol/protocolVersion': McpServer.modern},
      {...meta, 'io.modelcontextprotocol/clientCapabilities': []},
      {
        ...meta,
        'io.modelcontextprotocol/clientInfo': {'name': 'missing version'},
      },
    ]) {
      final r = await server.handle(request('tools/call', params: {'name': 'read', '_meta': invalid}));
      expect(r.status, 400);
      expect(error(r), -32602);
    }
    expect(calls, 0);
  });

  test('mirrored headers must match; values are case sensitive', () async {
    for (final headers in [
      {'MCP-Protocol-Version': ''},
      {'Mcp-Method': ''},
      {'Mcp-Method': 'TOOLS/CALL'},
      {'Mcp-Name': ''},
      {'Mcp-Name': 'other'},
      {'Mcp-Name': ' read '},
      {'Mcp-Name': '=?base64?invalid?='},
    ]) {
      final r = await server.handle(request('tools/call', params: {'name': 'read'}, headers: headers));
      expect(r.status, 400);
      expect(error(r), -32020);
    }
    expect(calls, 0);
  });

  test('Base64 name headers decode before comparison including Unicode', () async {
    final unicodeServer = McpServer(authenticate: (_) async => reader, tools: [tool('पढ़ें')]);
    final r = await unicodeServer.handle(
      request(
        'tools/call',
        params: {'name': 'पढ़ें'},
        headers: {'Mcp-Name': '=?base64?${base64.encode(utf8.encode('पढ़ें'))}?='},
      ),
    );
    expect(result(r)['isError'], false);
    expect(calls, 1);
  });

  test('unknown protocol versions return supported versions, unknown methods return 404', () async {
    final r = await server.handle(
      request(
        'ping',
        params: {
          '_meta': {...meta, 'io.modelcontextprotocol/protocolVersion': '2099-01-01'},
        },
        headers: {'MCP-Protocol-Version': '2099-01-01'},
      ),
    );
    expect(error(r), -32022);
    expect(((r.body!['error'] as Map)['data'] as Map)['supported'], McpServer.supported);
    final unknown = await server.handle(request('unknown/method'));
    expect(unknown.status, 404);
    expect(error(unknown), -32601);
  });

  test('legacy initialization and tools retain the legacy result shape', () async {
    for (final version in McpServer.legacy) {
      final r = await server.handle(
        request(
          'initialize',
          modern: false,
          params: {
            'protocolVersion': version,
            'capabilities': <String, Object?>{},
            'clientInfo': {'name': 'synthetic', 'version': '1'},
          },
        ),
      );
      expect(result(r)['protocolVersion'], version);
      expect(result(r).containsKey('resultType'), false);
      final call = await server.handle(
        request('tools/call', modern: false, params: {'name': 'read'}, headers: {'MCP-Protocol-Version': version}),
      );
      expect(result(call)['isError'], false);
      expect(result(call).containsKey('resultType'), false);
    }
    expect(error(await server.handle(request('initialize', modern: false))), -32602);
  });

  test('accepted notifications have no response body and cannot execute tools', () async {
    for (final modern in [true, false]) {
      final r = await server.handle(
        request('tools/call', modern: modern, notification: true, params: {'name': 'read'}),
      );
      expect(r.status, 202);
      expect(r.body, isNull);
      expect(r.text, isNull);
    }
    expect(calls, 0);
  });

  test('restore/startup busy state blocks calls before handler runs', () async {
    final busyServer = McpServer(
      authenticate: (_) async => reader,
      tools: [tool('read')],
      busy: () => 'Orbit is restoring data. Try again when it finishes.',
    );
    final r = await busyServer.handle(request('tools/call', params: {'name': 'read'}));
    expect(result(r)['isError'], true);
    expect(calls, 0);
  });

  test('tool refusals are useful but unexpected failure details are hidden', () async {
    final failureServer = McpServer(
      authenticate: (_) async => reader,
      tools: [
        tool('refuse', handler: (_, _) async => throw const AgentRefusal('Choose an account.')),
        tool('fail', handler: (_, _) async => throw StateError('private synthetic account balance')),
      ],
    );
    final refused = await failureServer.handle(request('tools/call', params: {'name': 'refuse'}));
    expect(result(refused)['isError'], true);
    expect(refused.text, contains('Choose an account.'));
    final failed = await failureServer.handle(request('tools/call', params: {'name': 'fail'}));
    expect(result(failed)['isError'], true);
    expect(failed.text, isNot(contains('private synthetic')));
  });

  test('modern structured content supports JSON arrays', () async {
    final arrayServer = McpServer(
      authenticate: (_) async => reader,
      tools: [
        tool('array', handler: (_, _) async => [1, 2]),
      ],
    );
    expect(result(await arrayServer.handle(request('tools/call', params: {'name': 'array'})))['structuredContent'], [
      1,
      2,
    ]);
  });

  test('duplicate tool names fail construction', () {
    expect(
      () => McpServer(authenticate: (_) async => reader, tools: [tool('same'), tool('same')]),
      throwsArgumentError,
    );
  });
}
