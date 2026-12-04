import 'dart:convert';

import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';

/// One MCP tool. [handler] validates arguments against [inputSchema] before accessing data,
/// returns JSON-encodable structured content, and throws [AgentRefusal] to refuse.
class McpTool {
  const McpTool({
    required this.name,
    required this.title,
    required this.description,
    required this.inputSchema,
    required this.handler,
    this.scope = AgentScope.read,
    bool? readOnly,
  }) : readOnly = readOnly ?? scope == AgentScope.read;
  final String name;
  final String title;
  final String description;
  final Map<String, Object?> inputSchema;
  final AgentScope scope;
  final bool readOnly;
  final Future<Object?> Function(Map<String, Object?> arguments, AgentCaller caller) handler;

  Map<String, Object?> toJson() => {
    'name': name,
    'title': title,
    'description': description,
    'inputSchema': inputSchema,
    'annotations': {'readOnlyHint': readOnly, 'destructiveHint': scope == AgentScope.trash, 'openWorldHint': false},
  };
}

/// A transport-neutral HTTP request / response, so the same handling serves the loopback listener and the
/// relay link (P3). Header names in [headers] are matched case-insensitively.
class McpHttpRequest {
  McpHttpRequest(this.method, Map<String, String> headers, this.body)
    : headers = {for (final e in headers.entries) e.key.toLowerCase(): e.value};
  final String method;
  final Map<String, String> headers;
  final String body;
}

class McpHttpResponse {
  const McpHttpResponse(this.status, [this.body, this.headers = const {}]);
  final int status;
  final Map<String, Object?>? body;
  final Map<String, String> headers;

  String? get text => body == null ? null : jsonEncode(body);
}

/// MCP over Streamable HTTP for Orbit (F11 PLAN rev 5, P0).
///
/// Speaks the stateless 2026-07-28 revision and, for clients that have not moved yet, the legacy
/// `initialize` handshake of 2025-11-25 and earlier ("dual-era"). Orbit only offers tools, keeps no session
/// state and always answers with `application/json`.
class McpServer {
  McpServer({
    required this.authenticate,
    required List<McpTool> tools,
    this.serverName = 'orbit',
    this.serverVersion = '0.5',
    this.instructions,
    this.busy,
  }) : _tools = {for (final t in tools) t.name: t} {
    if (_tools.length != tools.length) throw ArgumentError('Duplicate tool name');
  }

  static const modern = '2026-07-28';
  static const legacy = ['2025-11-25', '2025-06-18', '2025-03-26'];
  static const supported = [modern, ...legacy];

  /// Maps the `Authorization` header value to a connection, or null to refuse with 401.
  final Future<AgentCaller?> Function(String? authorization) authenticate;
  final Map<String, McpTool> _tools;
  final String serverName;
  final String serverVersion;
  final String? instructions;

  /// Returns a plain-language reason while Orbit cannot serve tools (restore running, startup not ready), else null.
  final String? Function()? busy;

  static const _json = {'content-type': 'application/json; charset=utf-8'};

  Future<McpHttpResponse> handle(McpHttpRequest r) async {
    if (r.method != 'POST') return const McpHttpResponse(405, null, {'allow': 'POST'});
    // A web page would send Origin; the CLI clients and the relay do not (P0: servers MUST validate Origin).
    if (r.headers.containsKey('origin')) return _error(403, null, -32600, 'Origin not allowed');
    final caller = await authenticate(r.headers['authorization']);
    if (caller == null) {
      return const McpHttpResponse(401, null, {'www-authenticate': 'Bearer'});
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(r.body);
    } catch (_) {
      return _error(400, null, -32700, 'Parse error');
    }
    if (decoded is! Map<String, Object?> ||
        decoded['jsonrpc'] != '2.0' ||
        decoded['method'] is! String ||
        (decoded.containsKey('id') && decoded['id'] is! String && decoded['id'] is! int)) {
      return _error(400, null, -32600, 'Invalid request');
    }
    final method = decoded['method'] as String;
    final id = decoded['id'];
    final isNotification = !decoded.containsKey('id');
    if (decoded.containsKey('params') && decoded['params'] is! Map<String, Object?>) {
      return _error(400, id, -32602, 'Params must be an object');
    }
    final params = (decoded['params'] as Map<String, Object?>?) ?? const <String, Object?>{};
    if (params.containsKey('_meta') && params['_meta'] is! Map<String, Object?>) {
      return _error(400, id, -32602, 'Metadata must be an object');
    }
    final meta = params['_meta'] is Map<String, Object?>
        ? params['_meta'] as Map<String, Object?>
        : const <String, Object?>{};
    final bodyVersion = meta['io.modelcontextprotocol/protocolVersion'];
    final headerVersion = r.headers['mcp-protocol-version'];

    // ---- Legacy era: initialize handshake, version from the header (default 2025-03-26 per that spec). ----
    if (bodyVersion == null && headerVersion != modern) {
      if (method == 'initialize') {
        final requested = params['protocolVersion'];
        if (isNotification ||
            requested is! String ||
            params['capabilities'] is! Map<String, Object?> ||
            !_validImplementation(params['clientInfo'])) {
          return _error(400, id, -32602, 'Invalid initialization parameters');
        }
        final chosen = legacy.contains(requested) ? requested : legacy.first;
        return _result(id, {
          'protocolVersion': chosen,
          'capabilities': {
            'tools': {'listChanged': false},
          },
          'serverInfo': {'name': serverName, 'version': serverVersion},
          if (instructions != null) 'instructions': instructions,
        });
      }
      final v = headerVersion ?? '2025-03-26';
      if (!legacy.contains(v)) return _unsupported(id, v);
      if (isNotification) return const McpHttpResponse(202);
      return _dispatch(id, method, params, caller, modernEra: false);
    }

    // ---- 2026-07-28: every request carries its version; headers must match the body. ----
    if (bodyVersion is! String ||
        meta['io.modelcontextprotocol/clientCapabilities'] is! Map<String, Object?> ||
        (meta.containsKey('io.modelcontextprotocol/clientInfo') &&
            !_validImplementation(meta['io.modelcontextprotocol/clientInfo']))) {
      return _error(400, id, -32602, 'Missing or invalid request metadata');
    }
    if (headerVersion != bodyVersion ||
        r.headers['mcp-method'] != method ||
        (method == 'tools/call' &&
            (params['name'] is! String || _decodeHeader(r.headers['mcp-name']) != params['name']))) {
      return _error(400, id, -32020, 'Header mismatch');
    }
    if (bodyVersion != modern) return _unsupported(id, bodyVersion);
    if (isNotification) return const McpHttpResponse(202);
    return _dispatch(id, method, params, caller, modernEra: true);
  }

  static bool _validImplementation(Object? value) =>
      value is Map<String, Object?> && value['name'] is String && value['version'] is String;

  /// Decode the HTTP binding's UTF-8 Base64 sentinel before comparing against the body.
  static String? _decodeHeader(String? value) {
    if (value == null) return null;
    if (value.startsWith('=?base64?') && value.endsWith('?=')) {
      try {
        return utf8.decode(base64.decode(value.substring(9, value.length - 2)));
      } on FormatException {
        return null;
      }
    }
    if (value.trim() != value || value.codeUnits.any((c) => c < 0x20 || c > 0x7e)) return null;
    return value;
  }

  Future<McpHttpResponse> _dispatch(
    Object? id,
    String method,
    Map<String, Object?> params,
    AgentCaller caller, {
    required bool modernEra,
  }) async {
    Map<String, Object?> complete(Map<String, Object?> m) => modernEra ? {'resultType': 'complete', ...m} : m;
    switch (method) {
      case 'ping':
        return _result(id, complete({}));
      case 'server/discover':
        return _result(id, {
          'resultType': 'complete',
          'supportedVersions': supported,
          'capabilities': {
            'tools': {'listChanged': false},
          },
          if (instructions != null) 'instructions': instructions,
          'ttlMs': 0,
          'cacheScope': 'private',
          '_meta': {
            'io.modelcontextprotocol/serverInfo': {'name': serverName, 'version': serverVersion},
          },
        });
      case 'tools/list':
        return _result(
          id,
          complete({
            'tools': [for (final t in _visible(caller)) t.toJson()],
            if (modernEra) ...{'ttlMs': 0, 'cacheScope': 'private'},
          }),
        );
      case 'tools/call':
        final name = params['name'];
        final tool = name is String ? _tools[name] : null;
        if (tool == null || !caller.may(tool.scope)) {
          return _error(modernEra ? 400 : 200, id, -32602, 'Unknown tool: $name');
        }
        final args = params['arguments'];
        if (args != null && args is! Map<String, Object?>) {
          return _error(modernEra ? 400 : 200, id, -32602, 'Arguments must be an object');
        }
        return _result(
          id,
          complete(await _call(tool, (args as Map<String, Object?>?) ?? const {}, caller, modernEra: modernEra)),
        );
      default:
        return _error(modernEra ? 404 : 200, id, -32601, 'Method not found: $method');
    }
  }

  Future<Map<String, Object?>> _call(
    McpTool tool,
    Map<String, Object?> args,
    AgentCaller caller, {
    required bool modernEra,
  }) async {
    final reason = busy?.call();
    if (reason != null) return _toolError(reason);
    try {
      final out = await tool.handler(args, caller);
      return {
        'content': [
          {'type': 'text', 'text': jsonEncode(out)},
        ],
        if (modernEra || out is Map<String, Object?>) 'structuredContent': out,
        'isError': false,
      };
    } on AgentRefusal catch (e) {
      return _toolError(e.message);
    } catch (_) {
      // Never send internal details (stack traces may name accounts or amounts) to the agent's maker.
      return _toolError('Orbit could not complete this request.');
    }
  }

  Iterable<McpTool> _visible(AgentCaller caller) => _tools.values.where((t) => caller.may(t.scope));

  static Map<String, Object?> _toolError(String message) => {
    'content': [
      {'type': 'text', 'text': message},
    ],
    'isError': true,
  };

  static McpHttpResponse _result(Object? id, Map<String, Object?> result) =>
      McpHttpResponse(200, {'jsonrpc': '2.0', 'id': id, 'result': result}, _json);

  static McpHttpResponse _error(int status, Object? id, int code, String message, [Object? data]) =>
      McpHttpResponse(status, {
        'jsonrpc': '2.0',
        'id': ?id,
        'error': {'code': code, 'message': message, 'data': ?data},
      }, _json);

  static McpHttpResponse _unsupported(Object? id, String requested) =>
      _error(400, id, -32022, 'Unsupported protocol version', {'supported': supported, 'requested': requested});
}
