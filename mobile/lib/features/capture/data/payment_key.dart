/// Stable payment identity (PLAN 8.5). The key is computed from message content, never from a random id,
/// so a re-scan after a restore or on a new phone recognises a payment the ledger already has.
library;

import 'dart:convert';

import 'package:cryptography/dart.dart';

import 'package:orbit/features/capture/domain/capture_model.dart';

/// Key for one parsed payment.
///
/// [ordinal] counts same-fingerprint payments from the same source in arrival order (the second identical
/// coffee in the same minute is 2). It is ignored when the message has a reference.
/// Every reference stays issuer-qualified (PLAN 8.5; R1 ruling, 13 Nov). A reference's numeric shape is
/// never proof that two issuers describe the same payment; cross-source matching is separate.
String paymentKey(ParsedPayment p, {int ordinal = 1}) {
  final ref = p.reference;
  if (ref != null) {
    final r = ref.toUpperCase();
    return 'ref|${_issuer(p)}|$r|${p.direction.code}';
  }
  return '${fingerprintBase(p)}|$ordinal';
}

/// Everything in a fingerprint key except the ordinal.
String fingerprintBase(ParsedPayment p) {
  final minute = p.occurredAt ~/ 60000;
  return 'fp|${_issuer(p)}|${p.account?.code ?? '-'}|${p.direction.code}|${p.currency}${p.amount}|$minute';
}

String _issuer(ParsedPayment p) => p.account?.issuer ?? p.providerId;

/// Dismissed payments are remembered in backups by this hash only: no amount or reference in clear.
String hashedKey(String key) {
  final bytes = const DartSha256().hashSync(utf8.encode('orbit.capture.v1|$key')).bytes;
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Hash of the message text, used with the delivery key to store a re-delivered message once.
String bodyHash(CaptureMessage m) {
  final bytes = const DartSha256().hashSync(utf8.encode('${m.title ?? ''}\u0000${m.body}')).bytes;
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
