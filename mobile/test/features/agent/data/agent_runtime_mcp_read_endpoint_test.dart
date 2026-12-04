import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_runtime_mcp_read_endpoint.dart';
import 'package:orbit/features/agent/domain/agent_rate_limiter.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';

import '../../../support/ledger_fixture.dart';

class EndpointConnections extends AgentConnectionStore {
  EndpointConnections(OrbitRuntime runtime)
    : super(
        runtime.db,
        runtime.boundary,
        runtime.datasetGeneration,
        isReady: () => runtime.startup.value is StartupReady,
      );
  int authCalls = 0, readCalls = 0, callbacks = 0;
  bool failAuth = false;
  Completer<void>? authReady, resumeAuth, readReady, resumeRead;
  int? pauseRead;

  @override
  Future<AgentConnection?> authenticate(
    String? key, {
    bool accessEnabled = false,
    required int expectedGeneration,
  }) async {
    authCalls++;
    if (failAuth) throw ArgumentError('synthetic private auth failure');
    final result = await super.authenticate(key, accessEnabled: accessEnabled, expectedGeneration: expectedGeneration);
    authReady?.complete();
    if (resumeAuth != null) await resumeAuth!.future;
    return result;
  }

  @override
  Future<T> readAuthenticated<T>(
    String key, {
    required AgentConnection expectedConnection,
    required int expectedGeneration,
    required bool Function() accessAllowed,
    required Future<T> Function(AgentConnection current) read,
  }) {
    final number = ++readCalls;
    return super.readAuthenticated(
      key,
      expectedConnection: expectedConnection,
      expectedGeneration: expectedGeneration,
      accessAllowed: accessAllowed,
      read: (current) async {
        callbacks++;
        final value = await read(current);
        if (number == pauseRead) {
          readReady!.complete();
          await resumeRead!.future;
        }
        return value;
      },
    );
  }
}

void main() {
  late TestLedger ledger;
  late EndpointConnections connections;
  late IssuedAgentConnection issued;
  late AgentRuntimeMcpReadEndpoint endpoint;
  late int now;
  setUp(() async {
    ledger = await TestLedger.open(
      data: Fx.ledger(
        txs: [
          Fx.tx('cash-entry').copyWith(note: 'cash private fixture'),
          Fx.tx('bank-entry', account: 'bank').copyWith(note: 'bank private fixture'),
        ],
      ),
    );
    connections = EndpointConnections(ledger.runtime);
    issued = await connections.create(name: 'Synthetic endpoint', expectedGeneration: 0);
    now = 0;
    endpoint = AgentRuntimeMcpReadEndpoint(
      ledger.runtime,
      connections: connections,
      limiter: AgentRateLimiter(elapsedMilliseconds: () => now),
    );
  });
  tearDown(() => ledger.close());

  McpHttpRequest request(
    String method, {
    String? key,
    Map<String, Object?> params = const {},
    bool modern = true,
    bool notification = false,
    Map<String, String> headers = const {},
  }) => McpHttpRequest(
    'POST',
    {
      'Authorization': 'Bearer ${key ?? issued.key}',
      if (modern) ...{
        'MCP-Protocol-Version': McpServer.modern,
        'Mcp-Method': method,
        if (method == 'tools/call') 'Mcp-Name': '${params['name']}',
      },
      ...headers,
    },
    jsonEncode({
      'jsonrpc': '2.0',
      if (!notification) 'id': 1,
      'method': method,
      'params': {
        if (modern)
          '_meta': {
            'io.modelcontextprotocol/protocolVersion': McpServer.modern,
            'io.modelcontextprotocol/clientCapabilities': <String, Object?>{},
          },
        ...params,
      },
    }),
  );
  Future<McpHttpResponse> handle(McpHttpRequest r) => endpoint.handle(r).timeout(const Duration(seconds: 10));
  Future<McpHttpResponse> read({
    String? key,
    String tool = 'orbit_list_transactions',
    Map<String, Object?> args = const {},
  }) => handle(request('tools/call', key: key, params: {'name': tool, 'arguments': args}));
  Map<String, Object?> result(McpHttpResponse r) => r.body!['result'] as Map<String, Object?>;
  Future<void> policy({bool hiddenNotes = false, Set<String> hidden = const {}}) => connections.updateOptions(
    issued.connection.id,
    name: 'Synthetic endpoint',
    scopes: {AgentScope.read},
    hiddenAccountIds: hidden,
    hideNotes: hiddenNotes,
    askOnPhone: false,
    expectedGeneration: 0,
  );
  void fenceAuth() {
    connections.authReady = Completer();
    connections.resumeAuth = Completer();
  }

  void clearAuthFence() {
    connections.authReady = null;
    connections.resumeAuth = null;
  }

  test('default off and readiness/recovery/key gates; core method and Origin order unchanged', () async {
    expect((await read()).status, 401);
    expect((await handle(McpHttpRequest('GET', {}, ''))).status, 405);
    expect((await handle(request('ping', headers: {'Origin': 'https://synthetic.invalid'}))).status, 403);
    expect(connections.authCalls, 0);
    endpoint.setAccessEnabled(true);
    for (final state in [const StartupRecovering(), const StartupRecoveryFailed('Synthetic')]) {
      ledger.runtime.startup.value = state;
      expect((await read()).status, 401);
    }
    ledger.runtime.startup.value = const StartupReady();
    expect((await handle(request('ping', key: 'invalid'))).status, 401);
    expect(connections.callbacks, 0);
    // Failed credentials and pre-auth gates have not charged the real connection.
    for (var i = 0; i < 60; i++) {
      expect((await handle(request('ping'))).status, 200);
    }
  });

  test('modern discovery/list/five reads and all legacy handshakes use existing protocol', () async {
    endpoint.setAccessEnabled(true);
    final discovery = result(await handle(request('server/discover')));
    expect(discovery['supportedVersions'], McpServer.supported);
    final listing = result(await handle(request('tools/list')))['tools'] as List;
    expect(listing, hasLength(5));
    expect(
      listing.cast<Map<String, Object?>>().every(
        (t) => (t['annotations'] as Map<String, Object?>)['readOnlyHint'] == true,
      ),
      true,
    );
    for (final tool in ['accounts', 'transactions', 'categories', 'tags', 'recurring']) {
      final output = result(await read(tool: 'orbit_list_$tool'));
      expect(output['isError'], false);
      expect((output['structuredContent'] as Map).containsKey(tool), true);
    }
    for (final version in McpServer.legacy) {
      final r = await handle(
        request(
          'initialize',
          modern: false,
          params: {
            'protocolVersion': version,
            'capabilities': <String, Object?>{},
            'clientInfo': {'name': 'Synthetic', 'version': '1'},
          },
        ),
      );
      expect(result(r)['protocolVersion'], version);
      expect(result(r).containsKey('resultType'), false);
    }
    expect((await read(tool: 'orbit_commit')).body!['error'], isA<Map<Object?, Object?>>());
  });

  test('exactly 60 admissions, no double charge, and limiter survives enable/reconnect/rename', () async {
    endpoint.setAccessEnabled(true);
    for (var i = 0; i < 60; i++) {
      expect(result(await read())['isError'], false);
    }
    expect(connections.authCalls, 60);
    final before = connections.callbacks;
    final denied = await read();
    expect(denied.status, 429);
    expect(denied.body, isNull);
    expect(connections.callbacks, before);
    endpoint.setAccessEnabled(false);
    endpoint.setAccessEnabled(true);
    await connections.updateOptions(
      issued.connection.id,
      name: 'Renamed synthetic endpoint',
      scopes: {AgentScope.read},
      hiddenAccountIds: {},
      hideNotes: false,
      askOnPhone: false,
      expectedGeneration: 0,
    );
    expect((await read()).status, 429);
    now = 59999;
    expect((await read()).status, 429);
    now = 60000;
    expect(result(await read())['isError'], false);
  });

  test('capacity refusal cannot execute a handler or evict another live budget', () async {
    endpoint = AgentRuntimeMcpReadEndpoint(
      ledger.runtime,
      connections: connections,
      limiter: AgentRateLimiter(elapsedMilliseconds: () => now, maxConnections: 1),
    );
    final other = await connections.create(name: 'Other capacity fixture', expectedGeneration: 0);
    endpoint.setAccessEnabled(true);
    expect((await read()).status, 200);
    final before = connections.callbacks;
    expect((await read(key: other.key)).status, 429);
    expect(connections.callbacks, before);
    now = 60000;
    expect((await read(key: other.key)).status, 200);
  });

  test('malformed unknown invalid and notification attempts cannot bypass total admission', () async {
    endpoint.setAccessEnabled(true);
    for (var i = 0; i < 60; i++) {
      final r = switch (i % 5) {
        0 => McpHttpRequest('POST', {'Authorization': 'Bearer ${issued.key}'}, '{'),
        1 => request('unknown/method'),
        2 => request('tools/call', params: {'name': 'unknown', 'operation': 'write'}),
        3 => request('notifications/initialized', notification: true),
        _ => request('tools/call', params: {'name': 'orbit_list_transactions', 'arguments': []}),
      };
      final response = await handle(r);
      expect(response.status, isNot(429));
    }
    final before = connections.callbacks;
    expect((await read()).status, 429);
    expect(connections.callbacks, before);
    now = 60000;
    expect(result(await read())['isError'], false);
  });

  test('concurrent clients have independent scopes/privacy/quotas and no shared caller', () async {
    await policy(hiddenNotes: true, hidden: {'bank'});
    final other = await connections.create(
      name: 'Other synthetic',
      scopes: {AgentScope.read, AgentScope.write},
      hiddenAccountIds: {'cash'},
      expectedGeneration: 0,
    );
    endpoint.setAccessEnabled(true);
    final responses = await Future.wait([read(), read(key: other.key), read(), read(key: other.key)]);
    for (var i = 0; i < responses.length; i++) {
      final body = jsonEncode(result(responses[i]));
      expect(body, contains(i.isEven ? 'cash-entry' : 'bank-entry'));
      expect(body, isNot(contains(i.isEven ? 'bank-entry' : 'cash-entry')));
      expect(body.contains('private fixture'), i.isOdd);
    }
    final row = (await ledger.db.select(ledger.db.agentConnections).get()).singleWhere(
      (r) => r.id == issued.connection.id,
    );
    await ledger.runtime.boundary.mutate(
      () => ledger.db.transaction(() async {
        await ledger.db.into(ledger.db.agentConnections).insertOnConflictUpdate(row.copyWith(scopes: '["write"]'));
      }),
    );
    expect((await read()).status, 401);
    expect((await read(key: other.key)).status, 200);
  });

  test('pinned policy refuses relaxation and tightening after protocol authentication', () async {
    endpoint.setAccessEnabled(true);
    for (final hidden in [true, false]) {
      await policy(hiddenNotes: hidden);
      fenceAuth();
      final pending = read();
      await connections.authReady!.future;
      await policy(hiddenNotes: !hidden);
      connections.resumeAuth!.complete();
      final response = await pending;
      expect(response.status, 401);
      expect(response.body, isNull);
      clearAuthFence();
    }
    expect(connections.callbacks, 0);
  });

  test('metadata responses also revalidate revocation after protocol authentication', () async {
    endpoint.setAccessEnabled(true);
    fenceAuth();
    final pending = handle(request('tools/list'));
    await connections.authReady!.future;
    await connections.revoke(issued.connection.id, expectedGeneration: 0);
    connections.resumeAuth!.complete();
    final response = await pending;
    expect(response.status, 401);
    expect(response.body, isNull);
    expect(connections.callbacks, 0);
  });

  test('revocation after protocol auth refuses without a tool callback', () async {
    endpoint.setAccessEnabled(true);
    fenceAuth();
    final pending = read();
    await connections.authReady!.future;
    await connections.revoke(issued.connection.id, expectedGeneration: 0);
    connections.resumeAuth!.complete();
    expect((await pending).status, 401);
    expect(connections.callbacks, 0);
  });

  test('revoke queued behind constructed tool data wins final response validation', () async {
    endpoint.setAccessEnabled(true);
    connections.pauseRead = 1;
    connections.readReady = Completer();
    connections.resumeRead = Completer();
    final pending = read();
    await connections.readReady!.future;
    final revoke = connections.revoke(issued.connection.id, expectedGeneration: 0);
    connections.resumeRead!.complete();
    await revoke;
    final response = await pending;
    expect(response.status, 401);
    expect(response.body, isNull);
  });

  test('disable/re-enable invalidates both pre-handler and final response contexts', () async {
    endpoint.setAccessEnabled(true);
    fenceAuth();
    final pending = read();
    await connections.authReady!.future;
    endpoint.setAccessEnabled(false);
    endpoint.setAccessEnabled(true);
    connections.resumeAuth!.complete();
    expect((await pending).status, 401);
    clearAuthFence();
    connections.pauseRead = connections.readCalls + 2; // tool read, then final response read
    connections.readReady = Completer();
    connections.resumeRead = Completer();
    final finalPending = read();
    await connections.readReady!.future;
    endpoint.setAccessEnabled(false);
    endpoint.setAccessEnabled(true);
    connections.resumeRead!.complete();
    expect((await finalPending).status, 401);
  });

  test('real restore after protocol auth clears credentials and invalidates captured generation', () async {
    endpoint.setAccessEnabled(true);
    fenceAuth();
    final snapshot = await ledger.runtime.storage.capture();
    final prepared = await ledger.runtime.gateway.prepare(RestoreCandidate('Synthetic restore', snapshot, true));
    final pending = read();
    await connections.authReady!.future;
    expect(await ledger.runtime.gateway.commit(prepared.token), isA<RestoreSuccess>());
    connections.resumeAuth!.complete();
    expect((await pending).status, 401);
    clearAuthFence();
    expect(connections.callbacks, 0);
    final fresh = await connections.create(
      name: 'Restored synthetic',
      expectedGeneration: ledger.runtime.datasetGeneration.value,
    );
    expect(result(await read(key: fresh.key))['isError'], false);
  });

  test('restore queued behind constructed tool data wins final generation and credential validation', () async {
    endpoint.setAccessEnabled(true);
    final snapshot = await ledger.runtime.storage.capture();
    final prepared = await ledger.runtime.gateway.prepare(RestoreCandidate('Synthetic queued restore', snapshot, true));
    connections.pauseRead = 1;
    connections.readReady = Completer();
    connections.resumeRead = Completer();
    final pending = read();
    await connections.readReady!.future;
    final restore = ledger.runtime.gateway.commit(prepared.token);
    connections.resumeRead!.complete();
    expect(await restore, isA<RestoreSuccess>());
    final response = await pending;
    expect(response.status, 401);
    expect(response.body, isNull);
  });

  test('request headers are copied before waiting and body identities never supply auth', () async {
    endpoint.setAccessEnabled(true);
    fenceAuth();
    final r = request('tools/call', params: {'name': 'orbit_list_transactions', 'connectionId': 'untrusted'});
    final pending = handle(r);
    await connections.authReady!.future;
    r.headers['mcp-method'] = 'changed';
    r.headers['authorization'] = 'Bearer invalid';
    connections.resumeAuth!.complete();
    expect(result(await pending)['isError'], false);
  });

  test('unexpected auth and real malformed DAO failures never expose internal details', () async {
    endpoint.setAccessEnabled(true);
    connections.failAuth = true;
    final unavailable = await read();
    expect(unavailable.status, 503);
    expect(unavailable.body, isNull);
    connections.failAuth = false;
    await ledger.runtime.boundary.mutate(
      () => ledger.db.transaction(
        () => ledger.db.customStatement('UPDATE txs SET originalAmount = ? WHERE id = ?', [
          'synthetic private corruption',
          'cash-entry',
        ]),
      ),
    );
    final response = await read();
    expect(result(response)['isError'], true);
    expect(response.text, isNot(contains('synthetic private corruption')));
  });
}
