/// Phase B: the one-off historic SMS scan (PLAN 2, 5 and 8.3 `sms_history_scan.dart`). The native side returns
/// the inbox SMS of a date range from the ticked sources' sender codes; nothing is stored until the person sees
/// the preview and taps "Add". Only payments go on to the inbox; OTPs, offers and unreadable messages are
/// counted and dropped with their text.
library;

import 'package:orbit/features/capture/data/parse/capture_parser.dart';
import 'package:orbit/features/capture/data/payment_key.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';

/// SMS sender codes the receiver and the scan read: those of the ticked sources and the person's own SMS
/// sources, only while capture and SMS are both on. Empty means no SMS is read at all.
Set<String> smsSenderCodes(
  CaptureSettings s, {
  List<CaptureProvider>? providers,
  Iterable<CaptureSource> custom = const [],
}) => !s.enabled || !s.smsEnabled
    ? const {}
    : {
        for (final p in providers ?? CaptureProviders.active)
          if (s.sources.contains(p.id)) ...p.smsSenders,
        for (final c in custom)
          if (c.kind == CaptureSourceKind.sms) c.code,
      };

/// Packages whose notifications the listener stores: the ticked providers' and the person's own apps.
/// Nothing while capture is off.
Set<String> notificationPackages(
  CaptureSettings s, {
  List<CaptureProvider>? providers,
  Iterable<CaptureSource> custom = const [],
}) => !s.enabled
    ? const {}
    : {
        for (final p in providers ?? CaptureProviders.active)
          if (s.sources.contains(p.id)) ...p.packages,
        for (final c in custom)
          if (c.kind == CaptureSourceKind.notification) c.code,
      };

/// One payment the scan found, for the preview list. No message text.
class ScanPayment {
  const ScanPayment(this.message, this.payment);
  final CaptureMessage message;
  final ParsedPayment payment;
}

class SmsScanPreview {
  const SmsScanPreview({this.payments = const [], this.alreadySeen = 0, this.notPayments = 0, this.unread = 0});

  /// New payments, oldest first: what "Add" sends to the inbox.
  final List<ScanPayment> payments;

  /// Messages Capture already has (received live or in an earlier scan); never added twice.
  final int alreadySeen;
  final int notPayments, unread;

  int get total => payments.length + alreadySeen + notPayments + unread;

  /// The identity `capture_events` is unique on: source kind, delivery key and text hash.
  static String identity(CaptureMessage m) => '${m.sourceKind.code}|${m.deliveryKey}|${bodyHash(m)}';

  /// Builds the preview. [seen]: [identity] of every scanned message Capture already stored
  /// (`CaptureRepository.seenIdentities`).
  static SmsScanPreview build(
    List<CaptureMessage> scanned,
    Set<String> seen, {
    ProviderRegistry registry = const ProviderRegistry(),
    String? baseCurrency,
    Set<String> configuredCurrencies = const {},
  }) {
    final payments = <ScanPayment>[];
    var already = 0, notPay = 0, unread = 0;
    for (final m in [...scanned]..sort((a, b) => a.receivedAt.compareTo(b.receivedAt))) {
      if (m.sourceKind != CaptureSourceKind.sms) continue;
      if (seen.contains(identity(m))) {
        already++;
        continue;
      }
      switch (registry.parse(m, baseCurrency: baseCurrency, configuredCurrencies: configuredCurrencies)) {
        case Parsed(:final payment):
          payments.add(ScanPayment(m, payment));
        case NotAPayment():
          notPay++;
        case Ambiguous() || NoMatch():
          unread++;
      }
    }
    return SmsScanPreview(payments: payments, alreadySeen: already, notPayments: notPay, unread: unread);
  }
}

/// One sender code found by "Find my bank's messages" (PLAN 4.1). Counts only; no message text or amounts.
class SenderCandidate {
  const SenderCandidate({required this.code, required this.payments, required this.paid, required this.received});
  final String code;

  /// Messages the general reader took for payments.
  final int payments;
  final int paid, received;
}

/// Groups an in-memory scan of every SMS by sender code and keeps senders that sent payment-looking
/// messages. Senders a built-in provider reads, and the person's own SMS sources, are left out. Nothing is
/// stored: the caller discards [messages] when the screen closes.
List<SenderCandidate> discoverSenders(
  List<CaptureMessage> messages, {
  ProviderRegistry registry = const ProviderRegistry(),
  Iterable<CaptureSource> custom = const [],
  String? baseCurrency,
  Set<String> configuredCurrencies = const {},
}) {
  final builtIn = {for (final p in registry.providers) ...p.smsSenders};
  final added = {
    for (final c in custom)
      if (c.kind == CaptureSourceKind.sms) c.code,
  };
  final paid = <String, int>{}, received = <String, int>{};
  for (final m in messages) {
    final sender = m.sender;
    if (m.sourceKind != CaptureSourceKind.sms || sender == null) continue;
    final code = senderCode(sender);
    if (builtIn.contains(code) || added.contains(code) || !RegExp(r'^[A-Z0-9+]{2,20}$').hasMatch(code)) continue;
    final result = registry.generic.parse(
      m,
      issuer: 'unknown',
      baseCurrency: baseCurrency,
      configuredCurrencies: configuredCurrencies,
    );
    if (result case Parsed(:final payment)) {
      final counts = payment.direction == PaymentDirection.debit ? paid : received;
      counts[code] = (counts[code] ?? 0) + 1;
    }
  }
  final codes = {...paid.keys, ...received.keys};
  return [
    for (final code in codes)
      SenderCandidate(
        code: code,
        payments: (paid[code] ?? 0) + (received[code] ?? 0),
        paid: paid[code] ?? 0,
        received: received[code] ?? 0,
      ),
  ]..sort((a, b) => a.payments != b.payments ? b.payments.compareTo(a.payments) : a.code.compareTo(b.code));
}
