import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_loopback_listener.dart';
import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';
import 'package:orbit/features/agent/presentation/agent_desktop_service.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

class Notice implements AgentAccessNotice {
  bool allowed = true;
  Completer<bool>? pending;
  Completer<void>? reached;
  int shows = 0, hides = 0;
  @override
  Future<bool> show() async {
    shows++;
    reached?.complete();
    return pending == null ? allowed : pending!.future;
  }

  @override
  Future<void> hide() async {
    hides++;
  }
}

class RealHttp extends HttpOverrides {}

void main() {
  late TestLedger ledger;
  late Notice notice;
  late AgentDesktopService service;
  late HttpClient client;
  late IssuedAgentConnection issued;
  var now = 0;
  setUp(() async {
    ledger = await TestLedger.open();
    notice = Notice();
    now = 0;
    service = AgentDesktopService(
      ledger.runtime,
      notice: notice,
      elapsedMilliseconds: () => now,
      observeLifecycle: false,
    );
    issued = await AgentConnectionStore.forRuntime(ledger.runtime)
        .create(name: 'Synthetic HTTP reader', expectedGeneration: 0);
    client = HttpOverrides.runWithHttpOverrides(HttpClient.new, RealHttp());
  });
  tearDown(() async {
    client.close(force: true);
    await service.disposeService();
    await ledger.close();
  });
  Future<(int, String)> send(
    int port, {
    String? body,
    String path = '/mcp',
    String method = 'POST',
    String? origin,
    String? host,
    String? key,
    bool json = true,
    bool knownLength = false,
  }) async {
    final r = await client
        .openUrl(method, Uri.parse('http://127.0.0.1:$port$path'))
        .timeout(const Duration(seconds: 5));
    if (json) r.headers.contentType = ContentType.json;
    r.headers.set('Authorization', 'Bearer ${key ?? issued.key}');
    r.headers.set('MCP-Protocol-Version', McpServer.modern);
    r.headers.set('Mcp-Method', 'ping');
    if (origin != null) r.headers.set('Origin', origin);
    if (host != null) r.headers.set('Host', host);
    final text =
        body ??
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'ping',
          'params': {
            '_meta': {
              'io.modelcontextprotocol/protocolVersion': McpServer.modern,
              'io.modelcontextprotocol/clientCapabilities': <String, Object?>{},
            },
          },
        });
    if (method == 'POST') {
      if (knownLength) r.contentLength = utf8.encode(text).length;
      r.write(text);
    }
    final response = await r.close().timeout(const Duration(seconds: 5));
    return (response.statusCode, await utf8.decoder.bind(response).join().timeout(const Duration(seconds: 5)));
  }

  test('default off; explicit unlocked start binds real loopback and serves existing MCP', () async {
    expect(service.port, isNull);
    expect(await service.enable(unlocked: false), false);
    expect(notice.shows, 0);
    expect(await service.enable(unlocked: true), true);
    expect(service.expiresInMilliseconds, 1800000);
    final port = service.port!;
    expect((await send(port)).$1, 200);
    expect((await send(port, key: 'invalid')).$1, 401);
    expect((await send(port, origin: 'https://synthetic.invalid')).$1, 403);
    expect((await send(port, method: 'GET')).$1, 405);
    expect((await send(port, path: '/other')).$1, 404);
    expect((await send(port, host: 'synthetic.invalid')).$1, 403);
    await service.disable();
    expect(service.port, isNull);
    await expectLater(send(port), throwsA(anything));
    expect(notice.hides, greaterThan(0));
  });

  test('body bytes/content type are bounded before protocol work', () async {
    await service.enable(unlocked: true);
    final port = service.port!;
    expect((await send(port, json: false)).$1, 415);
    expect((await send(port, body: 'x' * 65537, knownLength: true)).$1, 413);
    expect((await send(port, body: 'x' * 65537)).$1, 413);
    expect((await send(port, body: '{')).$1, 400);
    expect((await send(port, body: String.fromCharCode(0xff))).$1, 400);
  });

  test('notice refusal and interrupted enable leave no bound port', () async {
    notice.allowed = false;
    expect(await service.enable(unlocked: true), false);
    expect(service.enabled, false);
    notice.pending = Completer();
    notice.reached = Completer();
    final start = service.enable(unlocked: true);
    await notice.reached!.future;
    final stop = service.disable();
    notice.pending!.complete(true);
    expect(await start, false);
    await stop;
    expect(service.port, isNull);
  });

  test('expiry/background/recovery are one-way OFF; foreground lock does not itself stop access', () async {
    await service.enable(unlocked: true);
    service.didChangeAppLifecycleState(AppLifecycleState.inactive);
    expect(service.enabled, true); // visible app/native prompts; app lock is not a service event
    now = 1800000;
    service.checkExpiry();
    await service.disable();
    expect(service.enabled, false);
    now = 1800001;
    await service.enable(unlocked: true);
    service.didChangeAppLifecycleState(AppLifecycleState.paused);
    await service.disable();
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(service.enabled, false);
    await service.enable(unlocked: true);
    ledger.runtime.startup.value = const StartupRecovering();
    await service.disable();
    ledger.runtime.startup.value = const StartupReady();
    expect(service.enabled, false);
  });

  test('real restore stops listener and invalidates keys; disposal closes synchronously', () async {
    await service.enable(unlocked: true);
    final snapshot = await ledger.runtime.storage.capture();
    final prepared = await ledger.runtime.gateway.prepare(RestoreCandidate('Synthetic restore', snapshot, true));
    expect(await ledger.runtime.gateway.commit(prepared.token), isA<RestoreSuccess>());
    expect(service.enabled, false);
    await service.disable();
    expect(
      await AgentConnectionStore.forRuntime(ledger.runtime)
          .all(expectedGeneration: ledger.runtime.datasetGeneration.value),
      isEmpty,
    );
    await service.enable(unlocked: true);
    final disposed = service.disposeService();
    expect(service.enabled, false);
    await disposed;
    expect(await service.enable(unlocked: true), false);
  });

  test('raw sockets, including incomplete headers, have an absolute deadline', () async {
    final listener = await AgentLoopbackListener.bind(
      handle: (_) async => const McpHttpResponse(200),
      isCurrent: () => true,
      deadline: const Duration(milliseconds: 150),
    );
    try {
      expect(listener.address.address, '127.0.0.1');
      final socket = await Socket.connect(InternetAddress.loopbackIPv4, listener.port);
      socket.write('POST /mcp HTTP/1.1\r\n');
      await socket.drain<void>().timeout(const Duration(seconds: 3));
      socket.destroy();
    } finally {
      await listener.close();
    }
  });

  test('closing the listener destroys an in-flight client before late data can be emitted', () async {
    final entered = Completer<void>(), release = Completer<McpHttpResponse>();
    final listener = await AgentLoopbackListener.bind(
      isCurrent: () => true,
      handle: (_) {
        entered.complete();
        return release.future;
      },
    );
    final pending = send(listener.port);
    final assertion = expectLater(pending, throwsA(anything));
    await entered.future;
    await listener.close();
    await assertion;
    release.complete(const McpHttpResponse(200, {'synthetic': 'late data'}));
  });

  test('accepted socket cap rejects a third client before handler execution', () async {
    final ready = Completer<void>(), release = Completer<McpHttpResponse>();
    var handled = 0;
    final listener = await AgentLoopbackListener.bind(
      isCurrent: () => true,
      maxConnections: 2,
      deadline: const Duration(seconds: 5),
      handle: (_) {
        if (++handled == 2) ready.complete();
        return release.future;
      },
    );
    try {
      final first = send(listener.port), second = send(listener.port);
      await ready.future.timeout(const Duration(seconds: 3));
      await expectLater(send(listener.port).timeout(const Duration(seconds: 2)), throwsA(anything));
      expect(handled, 2);
      release.complete(const McpHttpResponse(200));
      expect((await first).$1, 200);
      expect((await second).$1, 200);
    } finally {
      if (!release.isCompleted) release.complete(const McpHttpResponse(503));
      await listener.close();
    }
  });

  group('real loopback HTTP carries non-Latin-1 tool text (G2 PLAN §9)', () {
    const rupeeAccount = Account(
      id: 'rupee',
      name: '₹ बचत खाता',
      groupId: 'g',
      currency: 'INR',
      hidden: false,
      sortOrder: 2,
    );
    late TestLedger unicodeLedger;
    late AgentDesktopService unicodeService;
    late IssuedAgentConnection unicodeKey;
    setUp(() async {
      final base = Fx.ledger();
      unicodeLedger = await TestLedger.open(
        data: OrbitData(
          groups: base.groups,
          accounts: [...base.accounts, rupeeAccount],
          categories: base.categories,
          txs: [
            ...base.txs,
            Fx.tx('t-rupee', amount: 123450, account: 'rupee'),
          ],
          recurring: base.recurring,
          currencies: base.currencies,
          tags: base.tags,
        ),
      );
      unicodeService = AgentDesktopService(
        unicodeLedger.runtime,
        notice: Notice(),
        elapsedMilliseconds: () => 0,
        observeLifecycle: false,
      );
      unicodeKey = await AgentConnectionStore.forRuntime(
        unicodeLedger.runtime,
      ).create(name: 'Synthetic unicode reader', expectedGeneration: 0);
    });
    tearDown(() async {
      await unicodeService.disposeService();
      await unicodeLedger.close();
    });

    Future<(int, ContentType?, List<int>)> rpc(int port, String method, [Map<String, Object?>? params]) async {
      final r = await client.postUrl(Uri.parse('http://127.0.0.1:$port/mcp')).timeout(const Duration(seconds: 5));
      r.headers.contentType = ContentType.json;
      r.headers.set('Authorization', 'Bearer ${unicodeKey.key}');
      r.headers.set('MCP-Protocol-Version', McpServer.modern);
      r.headers.set('Mcp-Method', method);
      if (method == 'tools/call') r.headers.set('Mcp-Name', '${params!['name']}');
      r.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': method,
          'params': {
            ...?params,
            '_meta': {
              'io.modelcontextprotocol/protocolVersion': McpServer.modern,
              'io.modelcontextprotocol/clientCapabilities': <String, Object?>{},
            },
          },
        }),
      );
      final response = await r.close().timeout(const Duration(seconds: 5));
      final bytes = await response
          .fold<List<int>>([], (all, chunk) => all..addAll(chunk))
          .timeout(const Duration(seconds: 5));
      expect(response.contentLength, anyOf(-1, bytes.length));
      return (response.statusCode, response.headers.contentType, bytes);
    }

    test('tools/list returns 200 with UTF-8 descriptions', () async {
      expect(await unicodeService.enable(unlocked: true), true);
      final (status, type, bytes) = await rpc(unicodeService.port!, 'tools/list');
      expect(status, 200);
      expect(type?.charset, 'utf-8');
      final tools = ((jsonDecode(utf8.decode(bytes)) as Map)['result'] as Map)['tools'] as List;
      expect(tools.map((t) => (t as Map)['description']).join('\n'), contains('1–200'));
    });

    test('tools/call results with ₹ and refusals with an en dash survive the HTTP framing', () async {
      expect(await unicodeService.enable(unlocked: true), true);
      final port = unicodeService.port!;
      final (status, type, bytes) = await rpc(port, 'tools/call', {
        'name': 'orbit_list_accounts',
        'arguments': <String, Object?>{},
      });
      expect(status, 200);
      expect(type?.charset, 'utf-8');
      final result = (jsonDecode(utf8.decode(bytes)) as Map)['result'] as Map;
      expect(result['isError'], false);
      final accounts = (result['structuredContent'] as Map)['accounts'] as List;
      expect(accounts.map((a) => (a as Map)['name']), contains('₹ बचत खाता'));

      final (refusalStatus, _, refusalBytes) = await rpc(port, 'tools/call', {
        'name': 'orbit_list_transactions',
        'arguments': {'limit': 0},
      });
      expect(refusalStatus, 200);
      final refusal = (jsonDecode(utf8.decode(refusalBytes)) as Map)['result'] as Map;
      expect(refusal['isError'], true);
      expect(jsonEncode(refusal['content']), contains('1–200'));

      // More than the 8-socket cap of sequential non-ASCII requests still reaches the endpoint.
      for (var i = 0; i < 12; i++) {
        expect((await rpc(port, 'tools/list')).$1, 200, reason: 'tools/list $i');
      }
    });
  });
}
