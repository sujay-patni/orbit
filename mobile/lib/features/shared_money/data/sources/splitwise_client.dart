import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One HTTP answer: status and body text. Nothing else from the response is used.
class SplitwiseResponse {
  const SplitwiseResponse(this.status, this.body);
  final int status;
  final String body;
}

/// The only network door F5 has (PLAN D1 = A): GET to a fixed host. Tests pass a fake; nothing in tests touches the
/// network.
abstract interface class SplitwiseTransport {
  Future<SplitwiseResponse> get(Uri uri, String apiKey);
}

/// Why a fetch stopped. The message is for the owner; it never contains the key or raw response text.
class SplitwiseFetchError implements Exception {
  const SplitwiseFetchError(this.message);
  final String message;
  static const keyRefused = SplitwiseFetchError('Splitwise refused the key. Check it on Splitwise and save it again.');
  static const unreachable = SplitwiseFetchError('Splitwise could not be reached. Try again later.');
  static const unexpected = SplitwiseFetchError('Splitwise sent an answer Orbit cannot read.');
  @override
  String toString() => message;
}

/// `dart:io` transport: https only, host `secure.splitwise.com` only, no redirects, timeouts, bounded body.
class IoSplitwiseTransport implements SplitwiseTransport {
  IoSplitwiseTransport({this.timeout = const Duration(seconds: 30), this.maxBytes = 8 << 20});
  final Duration timeout;
  final int maxBytes;

  @override
  Future<SplitwiseResponse> get(Uri uri, String apiKey) async {
    if (uri.scheme != 'https' || uri.host != SplitwiseClient.host) throw ArgumentError('Splitwise host only');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 5);
    try {
      return await () async {
        final request = await client.getUrl(uri);
        request
          ..followRedirects = false
          ..headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey')
          ..headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close();
        final bytes = <int>[];
        await for (final chunk in response) {
          bytes.addAll(chunk);
          if (bytes.length > maxBytes) throw SplitwiseFetchError.unexpected;
        }
        return SplitwiseResponse(response.statusCode, utf8.decode(bytes, allowMalformed: false));
      }().timeout(timeout);
    } finally {
      client.close(force: true);
    }
  }
}

/// The raw responses of one fetch, ready for `SplitwiseParser.read`, plus the newest `updated_at` seen.
class SplitwiseFetch {
  const SplitwiseFetch({
    required this.currentUser,
    required this.groups,
    required this.friends,
    required this.expensePages,
    this.newestUpdate,
  });
  final Map<String, dynamic> currentUser;
  final Map<String, dynamic> groups, friends;
  final List<Map<String, dynamic>> expensePages;

  /// ISO time of the newest expense change in this fetch (the next cursor), or null when there was none.
  final String? newestUpdate;
}

/// Splitwise API v3, read only: current user, groups, friends and every page of expenses changed since [updatedAfter].
class SplitwiseClient {
  SplitwiseClient(this.transport, {this.pageSize = 200, this.maxPages = 100});
  static const host = 'secure.splitwise.com';
  final SplitwiseTransport transport;
  final int pageSize, maxPages;

  Uri _uri(String path, [Map<String, String>? query]) => Uri.https(host, '/api/v3.0/$path', query);

  Future<Map<String, dynamic>> _get(String apiKey, Uri uri) async {
    final SplitwiseResponse r;
    try {
      r = await transport.get(uri, apiKey);
    } on SplitwiseFetchError {
      rethrow;
    } on Exception {
      throw SplitwiseFetchError.unreachable;
    }
    if (r.status == 401 || r.status == 403) throw SplitwiseFetchError.keyRefused;
    if (r.status != 200) throw SplitwiseFetchError.unreachable;
    try {
      final body = jsonDecode(r.body);
      if (body is Map<String, dynamic>) return body;
    } on FormatException {
      // fall through
    }
    throw SplitwiseFetchError.unexpected;
  }

  Future<SplitwiseFetch> fetch(String apiKey, {String? updatedAfter}) async {
    final user = await _get(apiKey, _uri('get_current_user'));
    final groups = await _get(apiKey, _uri('get_groups'));
    final friends = await _get(apiKey, _uri('get_friends'));
    final pages = <Map<String, dynamic>>[];
    DateTime? newest;
    String? newestText;
    for (var page = 0; ; page++) {
      if (page >= maxPages) throw SplitwiseFetchError.unexpected;
      final body = await _get(
        apiKey,
        _uri('get_expenses', {'limit': '$pageSize', 'offset': '${page * pageSize}', 'updated_after': ?updatedAfter}),
      );
      pages.add(body);
      final list = body['expenses'];
      if (list is! List) throw SplitwiseFetchError.unexpected;
      for (final e in list) {
        final at = e is Map<String, dynamic> && e['updated_at'] is String
            ? DateTime.tryParse(e['updated_at'] as String)
            : null;
        if (at != null && (newest == null || at.isAfter(newest))) {
          newest = at;
          newestText = (e as Map<String, Object?>)['updated_at'] as String;
        }
      }
      if (list.length < pageSize) break;
    }
    return SplitwiseFetch(
      currentUser: user,
      groups: groups,
      friends: friends,
      expensePages: pages,
      newestUpdate: newestText,
    );
  }
}
