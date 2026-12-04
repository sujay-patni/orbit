import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:doorbell/doorbell.dart';

enum GatewaySetupFailure implements Exception { invalidUrl, inviteRequired, invalidInvite, unavailable, interrupted }

Uri parseAgentGatewayUrl(String value, {required bool audit}) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.host.contains(':') ||
      uri.authority.contains('@') ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      !(uri.scheme == 'https' || (audit && uri.scheme == 'http' && uri.host == '127.0.0.1'))) {
    throw GatewaySetupFailure.invalidUrl;
  }
  return Uri.parse(issuerOf(uri));
}

Registration checkedAgentRegistration(Registration value, Uri gateway) {
  final id = value.installId;
  final connector = value.connectorUrl;
  final tunnel = value.tunnelUrl;
  bool sameOrigin(Uri url, String scheme) =>
      url.scheme == scheme &&
      !url.authority.contains('@') &&
      !url.hasQuery &&
      !url.hasFragment &&
      issuerOf(url) == issuerOf(gateway);
  if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) ||
      value.devToken != null ||
      !sameOrigin(connector, gateway.scheme) ||
      connector.path != '/i/$id/mcp' ||
      !sameOrigin(tunnel, gateway.scheme == 'https' ? 'wss' : 'ws') ||
      tunnel.path != '/t/$id') {
    throw GatewaySetupFailure.unavailable;
  }
  return value;
}

typedef GatewayRegistrar = Future<Registration> Function(
  Uri gateway, {
  required String appId,
  required InstallKey key,
  String? invite,
  required bool Function() eligible,
});

/// Uses Doorbell's message format and the non-exportable install key. Orbit strictly bounds and
/// validates registration responses and disables redirects before sending any signed material.
Future<Registration> registerAgentGateway(
  Uri gateway, {
  required String appId,
  required InstallKey key,
  String? invite,
  required bool Function() eligible,
}) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  void check() {
    if (!eligible()) throw GatewaySetupFailure.interrupted;
  }

  try {
    check();
    final challenge = await _post(http, gateway.resolve('/v1/installs/challenge'), const {}, check);
    final nonce = challenge['challenge'];
    if (nonce is! String || nonce.isEmpty || nonce.length > 256) throw GatewaySetupFailure.unavailable;
    final message = registrationMessage(
      issuer: issuerOf(gateway),
      challenge: nonce,
      appId: appId,
      alg: key.alg,
      publicJwk: key.publicJwk,
    );
    check();
    final signature = await key.sign(Uint8List.fromList(utf8.encode(message))).timeout(const Duration(seconds: 8));
    final result = await _post(http, gateway.resolve('/v1/installs'), {
      'invite': ?invite,
      'appId': appId,
      'alg': key.alg,
      'publicKeyJwk': key.publicJwk,
      'challenge': nonce,
      'sig': base64Url.encode(signature).replaceAll('=', ''),
    }, check);
    check();
    return checkedAgentRegistration(Registration.fromJson(result), gateway);
  } on GatewaySetupFailure {
    rethrow;
  } catch (_) {
    throw GatewaySetupFailure.unavailable;
  } finally {
    http.close(force: true);
  }
}

Future<Map<String, Object?>> _post(
  HttpClient client,
  Uri url,
  Map<String, Object?> body,
  void Function() check,
) async {
  const timeout = Duration(seconds: 8);
  check();
  final request = await client.postUrl(url).timeout(timeout);
  check();
  request.followRedirects = false;
  request.headers.contentType = ContentType.json;
  request.write(jsonEncode(body));
  final response = await request.close().timeout(timeout);
  if (response.statusCode != HttpStatus.created && response.statusCode != HttpStatus.forbidden) {
    throw GatewaySetupFailure.unavailable;
  }
  final bytes = await _body(response).timeout(timeout);
  final value = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
  if (response.statusCode == HttpStatus.created) return value;
  throw switch (value['error']) {
    'invite_required' => GatewaySetupFailure.inviteRequired,
    'invite_invalid' || 'invalid_invite' => GatewaySetupFailure.invalidInvite,
    _ => GatewaySetupFailure.unavailable,
  };
}

Future<Uint8List> _body(HttpClientResponse response) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response) {
    if (bytes.length + chunk.length > 64 * 1024) throw GatewaySetupFailure.unavailable;
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}
