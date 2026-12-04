// Device-wave synthetic source: audit/debug builds with --dart-define=ORBIT_SYNTHETIC_CAPTURE=true only.
// Synthetic text only; no real bank wording beyond the shared grammar.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/parse/capture_parser.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/presentation/capture_setup_screen.dart';

/// What `adb shell cmd notification post -t 'Synthetic Bank' orbit-syn-1 '<text>'` delivers to the listener.
CaptureMessage shellNote(String text, {String key = '0|com.android.shell|0|orbit-syn-1|2000'}) => CaptureMessage(
  sourceKind: CaptureSourceKind.notification,
  sourceApp: 'com.android.shell',
  title: 'Synthetic Bank',
  body: text,
  receivedAt: 1767225600000,
  deliveryKey: key,
);

const _spend = 'Sent Rs.250.00 From Synthetic Bank A/C *4321 To ORBIT TEST CAFE On 01/01/26 Ref 900000000001';

void main() {
  test('host tests and release builds: the synthetic source is off and the providers are exactly the real list', () {
    expect(syntheticCaptureEnabled, isFalse, reason: 'needs a debug build AND the dart-define');
    expect(CaptureProviders.active, CaptureProviders.all);
    expect(CaptureProviders.all.any((p) => p.packages.contains('com.android.shell')), isFalse);
    expect(const ProviderRegistry().providerFor(shellNote(_spend)), isNull);
    expect(CaptureProviders.byId('synthetic'), isNull);
    // Ticking is impossible without the provider, so the listener never stores shell notifications.
    expect(listenedPackages(const CaptureSettings(enabled: true, sources: {'synthetic'})), isEmpty);
  });

  test('audit build: shell notifications read as a normal (not review-only) payment from the synthetic provider', () {
    final registry = ProviderRegistry(CaptureProviders.activeWith(withSynthetic: true));
    expect(registry.providerFor(shellNote(_spend))?.id, 'synthetic');
    final r = registry.parse(shellNote(_spend));
    expect(r, isA<Parsed>());
    final p = (r as Parsed).payment;
    expect(
      (p.providerId, p.amount, p.direction, p.reviewOnly, p.account?.last4),
      ('synthetic', 25000, PaymentDirection.debit, false, '4321'),
    );
    expect(p.counterparty, contains('ORBIT TEST CAFE'));
  });

  test('audit build: every device-plan message reads as planned (DEVICE-PLAN.md step 4)', () {
    final registry = ProviderRegistry(CaptureProviders.activeWith(withSynthetic: true));
    Parsed read(String t) => registry.parse(shellNote(t)) as Parsed;
    final books = read(
      'Sent Rs.1,200.00 From Synthetic Bank A/C *4321 To ORBIT TEST BOOKS On 14/11/26 Ref 900000000002',
    ).payment;
    expect((books.amount, books.direction, books.account?.last4), (120000, PaymentDirection.debit, '4321'));
    final credit = read('Rs.5,000.00 credited to Synthetic Bank A/C *4321 from ORBIT TEST PAYER Ref 900000000003')
        .payment;
    expect(
      (credit.amount, credit.direction, credit.account?.last4, credit.reviewOnly),
      (500000, PaymentDirection.credit, '4321', false),
    );
  });

  test('audit build: an OTP-like synthetic message is not a payment', () {
    final registry = ProviderRegistry(CaptureProviders.activeWith(withSynthetic: true));
    expect(registry.parse(shellNote('123456 is your OTP for Synthetic Bank. Do not share it.')), isA<NotAPayment>());
  });
}
