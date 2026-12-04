import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:orbit/features/agent/domain/mcp/mcp_server.dart';

/// Owned, bounded HTTP framing only. JSON-RPC/auth/limits remain in the runtime endpoint.
class AgentLoopbackListener {
  AgentLoopbackListener._(this._raw, this._http, this.handle, this.isCurrent, this.deadline, this.maxBodyBytes);
  final _BoundedSockets _raw;
  final HttpServer _http;
  final Future<McpHttpResponse> Function(McpHttpRequest) handle;
  final bool Function() isCurrent;
  final Duration deadline;
  final int maxBodyBytes;
  int _pending = 0;
  bool _closed = false;
  int get port => _raw.port;
  InternetAddress get address => _raw.address;

  static Future<AgentLoopbackListener> bind({
    required Future<McpHttpResponse> Function(McpHttpRequest) handle,
    required bool Function() isCurrent,
    Duration deadline = const Duration(seconds: 10),
    int maxBodyBytes = 65536,
    int maxConnections = 8,
  }) async {
    final raw = _BoundedSockets(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0, backlog: maxConnections),
      maxConnections,
      deadline,
    );
    try {
      final http = HttpServer.listenOn(raw)..idleTimeout = const Duration(seconds: 5);
      final result = AgentLoopbackListener._(raw, http, handle, isCurrent, deadline, maxBodyBytes);
      http.listen((request) => unawaited(result._serve(request)), onError: (Object _) {});
      return result;
    } catch (_) {
      await raw.close();
      rethrow;
    }
  }

  Future<void> _reply(HttpRequest request, McpHttpResponse result) async {
    // Encode before touching the response: HttpResponse.write would use Latin-1 without a charset and throw
    // on text such as an en dash or ₹, leaving a half-written response.
    final text = result.text;
    final bytes = text == null ? null : utf8.encode(text);
    final response = request.response
      ..persistentConnection = false
      ..statusCode = result.status;
    result.headers.forEach(response.headers.set);
    if (bytes != null) {
      response.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
      response.contentLength = bytes.length;
      response.add(bytes);
    }
    await response.close().timeout(deadline);
  }

  Future<void> _serve(HttpRequest request) async {
    try {
      if (_closed || !isCurrent()) {
        await _reply(request, const McpHttpResponse(401));
        return;
      }
      final host = request.headers.value(HttpHeaders.hostHeader);
      final hostName = host == null ? null : Uri.tryParse('http://$host')?.host;
      if (request.connectionInfo?.remoteAddress.isLoopback != true || !{'127.0.0.1', 'localhost'}.contains(hostName)) {
        await _reply(request, const McpHttpResponse(403));
        return;
      }
      if (request.uri.path != '/mcp' || request.uri.hasQuery) {
        await _reply(request, const McpHttpResponse(404));
        return;
      }
      final headers = <String, String>{};
      request.headers.forEach((name, values) => headers[name] = values.join(','));
      String body = '';
      if (request.method == 'POST') {
        if (request.headers.contentType?.mimeType != 'application/json') {
          await _reply(request, const McpHttpResponse(415));
          return;
        }
        if (request.contentLength > maxBodyBytes) {
          await _reply(request, const McpHttpResponse(413));
          return;
        }
        final bytes = <int>[];
        await for (final chunk in request.timeout(deadline)) {
          if (bytes.length + chunk.length > maxBodyBytes) throw const _Oversized();
          bytes.addAll(chunk);
        }
        body = utf8.decode(bytes);
      }
      if (_closed || !isCurrent()) {
        await _reply(request, const McpHttpResponse(401));
        return;
      }
      if (_pending >= _raw.capacity) {
        await _reply(request, const McpHttpResponse(503));
        return;
      }
      _pending++;
      final work = Future.sync(() => handle(McpHttpRequest(request.method, headers, body)));
      unawaited(
        work.then<void>(
          (_) {
            _pending--;
          },
          onError: (Object _, StackTrace _) {
            _pending--;
          },
        ),
      );
      final result = await work.timeout(deadline);
      await _reply(request, !_closed && isCurrent() ? result : const McpHttpResponse(401));
    } on _Oversized {
      await _safeReply(request, 413);
    } on FormatException {
      await _safeReply(request, 400);
    } on TimeoutException {
      await _safeReply(request, 408);
    } catch (_) {
      await _safeReply(request, 503);
    }
  }

  Future<void> _safeReply(HttpRequest r, int status) async {
    try {
      await _reply(r, McpHttpResponse(status));
    } catch (_) {
      /* peer/epoch closed */
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _raw.destroyClients();
    await _http.close(force: true);
    await _raw.close();
  }
}

class _Oversized implements Exception {
  const _Oversized();
}

/// Bounds accepted sockets even before headers arrive. Absolute lifetime also bounds slow headers/bodies.
class _BoundedSockets extends Stream<Socket> implements ServerSocket {
  _BoundedSockets(this.server, this.capacity, this.deadline);
  final ServerSocket server;
  final int capacity;
  final Duration deadline;
  final _clients = <Socket, Timer>{};
  @override
  int get port => server.port;
  @override
  InternetAddress get address => server.address;
  @override
  StreamSubscription<Socket> listen(
    void Function(Socket)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => server
      .expand<Socket>((socket) {
        if (_clients.length >= capacity) {
          socket.destroy();
          return const [];
        }
        void release() {
          _clients.remove(socket)?.cancel();
        }

        // Free the slot when the deadline destroys the socket: `done` never completes after `destroy`.
        _clients[socket] = Timer(deadline, () {
          release();
          socket.destroy();
        });
        unawaited(socket.done.then<void>((_) => release(), onError: (Object _, StackTrace _) => release()));
        return [_SlotSocket(socket, release)];
      })
      .listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  void destroyClients() {
    for (final entry in _clients.entries.toList()) {
      entry.value.cancel();
      entry.key.destroy();
    }
    _clients.clear();
  }

  @override
  Future<ServerSocket> close() async {
    destroyClients();
    return server.close();
  }
}

/// The socket HttpServer sees. HttpServer ends every connection with [destroy], which never completes
/// [done], so the slot is released here as well as on [done] and at the deadline.
class _SlotSocket extends StreamView<Uint8List> implements Socket {
  _SlotSocket(this._socket, this._release) : super(_socket);
  final Socket _socket;
  final void Function() _release;

  @override
  void destroy() {
    _release();
    _socket.destroy();
  }

  @override
  Encoding get encoding => _socket.encoding;
  @override
  set encoding(Encoding value) => _socket.encoding = value;
  @override
  void add(List<int> data) => _socket.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) => _socket.addError(error, stackTrace);
  @override
  Future<void> addStream(Stream<List<int>> stream) => _socket.addStream(stream);
  @override
  Future<void> flush() => _socket.flush();
  @override
  Future<void> close() => _socket.close();
  @override
  Future<void> get done => _socket.done;
  @override
  void write(Object? object) => _socket.write(object);
  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) => _socket.writeAll(objects, separator);
  @override
  void writeln([Object? object = '']) => _socket.writeln(object);
  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);
  @override
  bool setOption(SocketOption option, bool enabled) => _socket.setOption(option, enabled);
  @override
  Uint8List getRawOption(RawSocketOption option) => _socket.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);
  @override
  int get port => _socket.port;
  @override
  int get remotePort => _socket.remotePort;
  @override
  InternetAddress get address => _socket.address;
  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;
}
