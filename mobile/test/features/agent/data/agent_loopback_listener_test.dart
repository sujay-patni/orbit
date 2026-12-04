import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/agent/data/agent_loopback_listener.dart';
import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';

class RealHttp extends HttpOverrides {}

/// Real loopback HTTP framing with non-Latin-1 bodies, and slot reuse after failures (G2 PLAN §9).
void main() {
  late HttpClient client;
  setUp(() => client = HttpOverrides.runWithHttpOverrides(HttpClient.new, RealHttp()));
  tearDown(() => client.close(force: true));

  Future<(int, ContentType?, List<int>)> post(int port, String mode) async {
    final r = await client.postUrl(Uri.parse('http://127.0.0.1:$port/mcp')).timeout(const Duration(seconds: 3));
    r.headers.contentType = ContentType.json;
    r.headers.set('x-synthetic-mode', mode);
    r.write('{}');
    final response = await r.close().timeout(const Duration(seconds: 3));
    final bytes = await response
        .fold<List<int>>([], (all, chunk) => all..addAll(chunk))
        .timeout(
          const Duration(seconds: 3),
        );
    return (response.statusCode, response.headers.contentType, bytes);
  }

  const unicode = {'text': 'limit (1–200) · ₹1,234.50 · बचत खाता · 🙂'};

  test('a body outside Latin-1 is sent as UTF-8 bytes with a charset and exact length', () async {
    final listener = await AgentLoopbackListener.bind(
      isCurrent: () => true,
      handle: (_) async => const McpHttpResponse(200, unicode, {'content-type': 'application/json'}),
    );
    try {
      final (status, type, bytes) = await post(listener.port, 'unicode');
      expect(status, 200);
      expect(type?.mimeType, 'application/json');
      expect(type?.charset, 'utf-8');
      expect(bytes, utf8.encode(jsonEncode(unicode)));
      expect(jsonDecode(utf8.decode(bytes)), unicode);
    } finally {
      await listener.close();
    }
  });

  Future<McpHttpResponse> byMode(McpHttpRequest request) {
    switch (request.headers['x-synthetic-mode']) {
      case 'unicode':
        return Future.value(const McpHttpResponse(200, unicode, {'content-type': 'application/json'}));
      case 'throw':
        return Future.error(StateError('synthetic failure'));
      case 'slow':
        // Finishes after the deadline, like a slow read; a handler that never finishes keeps its work slot by design.
        return Future.delayed(const Duration(milliseconds: 600), () => const McpHttpResponse(200));
      default:
        return Future.value(const McpHttpResponse(200, {'ok': true}, {'content-type': 'application/json'}));
    }
  }

  test('completed and failed responses free their slots over more than 8 sequential requests', () async {
    // A long deadline, so only a completed connection (not the deadline timer) can free a slot.
    final listener = await AgentLoopbackListener.bind(
      isCurrent: () => true,
      deadline: const Duration(seconds: 5),
      handle: byMode,
    );
    try {
      // The default cap is 8 accepted sockets; each mode runs 12 times in sequence.
      for (final (mode, status) in [('plain', 200), ('unicode', 200), ('throw', 503)]) {
        for (var i = 0; i < 12; i++) {
          expect((await post(listener.port, mode)).$1, status, reason: '$mode request $i');
        }
      }
      expect((await post(listener.port, 'plain')).$1, 200);
    } finally {
      await listener.close();
    }
  });

  test('timed-out responses free their slots over more than 8 sequential requests', () async {
    final listener = await AgentLoopbackListener.bind(
      isCurrent: () => true,
      deadline: const Duration(milliseconds: 300),
      handle: byMode,
    );
    try {
      for (var i = 0; i < 10; i++) {
        // The socket's absolute deadline usually closes the connection before a 408 can be written.
        final outcome = await post(listener.port, 'slow').then<Object>((r) => r.$1, onError: (Object e) => e);
        expect(outcome, anyOf(408, isA<HttpException>()), reason: 'timed-out request $i');
      }
      expect((await post(listener.port, 'plain')).$1, 200);
    } finally {
      await listener.close();
    }
  });

  test('abandoned sockets past the deadline free their slots for later clients', () async {
    final listener = await AgentLoopbackListener.bind(
      isCurrent: () => true,
      maxConnections: 2,
      deadline: const Duration(milliseconds: 200),
      handle: (_) async => const McpHttpResponse(200, {'ok': true}, {'content-type': 'application/json'}),
    );
    try {
      for (var i = 0; i < 10; i++) {
        final socket = await Socket.connect(InternetAddress.loopbackIPv4, listener.port);
        socket.write('POST /mcp HTTP/1.1\r\n');
        await socket.drain<void>().timeout(const Duration(seconds: 3));
        socket.destroy();
        expect((await post(listener.port, 'plain')).$1, 200, reason: 'request after abandoned socket $i');
      }
    } finally {
      await listener.close();
    }
  });
}
