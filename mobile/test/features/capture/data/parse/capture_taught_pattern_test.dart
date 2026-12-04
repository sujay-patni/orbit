import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/parse/capture_parser.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/domain/parse/taught_pattern.dart';

const _sample = 'Dear Asha, USD 425.75 left A/C XX4321 for Cedar Shop; ref ABC55123 on 2026-01-01.';
const _variant = 'Dear Vale, EUR 74.25 left A/C XX9876 for Lark Studio; ref REF87611 on 2026-11-22.';

MessageSpan _span(String value) {
  final start = _sample.indexOf(value);
  return (start: start, end: start + value.length);
}

TaughtPattern? _teach({
  MessageSpan? amount,
  List<MessageSpan> wildcards = const [],
}) => TaughtPattern.teach(
  _sample,
  direction: PaymentDirection.debit,
  baseCurrency: 'USD',
  fields: {
    TaughtField.amount: amount ?? _span('425.75'),
    TaughtField.currency: _span('USD'),
    TaughtField.account: _span('4321'),
    TaughtField.merchant: _span('Cedar Shop'),
    TaughtField.reference: _span('ABC55123'),
  },
  wildcards: wildcards,
);

CaptureMessage _sms(String text, {String sender = 'VM-XYZBNK-T'}) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: sender,
  receivedAt: 1767225600000,
  body: text,
);

void main() {
  test('template stores only displayed literal wording and typed slots; unseen format can be taught', () {
    final template = _teach(wildcards: [_span('Asha')])!;
    expect(template.preview, isNot(contains(RegExp(r'[0-9]|Cedar Shop|ABC|Asha|USD'))));
    expect(template.preview, contains('{currency} {amount}'));
    expect(template.preview, contains('{digits}-{digits}-{digits}'));
    final result = const ProviderRegistry().parse(
      _sms(_variant),
      baseCurrency: 'USD',
      customSourceId: 'example',
      taughtPatterns: [template],
    );
    final payment = (result as Parsed).payment;
    expect(payment.providerId, 'taught');
    expect(payment.direction, PaymentDirection.debit);
    expect(payment.amount, 7425);
    expect(payment.currency, 'EUR');
    expect(payment.account, const AccountHint(issuer: 'custom.example', kind: AccountKind.bank, last4: '9876'));
    expect(payment.counterparty, 'Lark Studio');
    expect(payment.reference, 'REF87611');
  });

  test('teaching rejects an invalid slot; a matching OTP or promo never goes through it', () {
    expect(_teach(amount: _span('Dear')), isNull);
    final template = _teach(wildcards: [_span('Asha')])!;
    for (final word in ['OTP', 'Offer']) {
      final message = _sms(_variant.replaceFirst('Vale', word), sender: 'VM-HDFCBK');
      expect(template.read(message, issuer: 'hdfc', baseCurrency: 'USD'), isNull);
    }
    expect(
      const ProviderRegistry().parse(
        _sms(_variant.replaceFirst('Vale', 'OTP'), sender: 'VM-HDFCBK'),
        baseCurrency: 'USD',
        taughtPatterns: [template],
      ),
      const NotAPayment(NotPaymentReason.otp),
    );
  });
}
