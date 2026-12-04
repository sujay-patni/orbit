import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/parse/capture_parser.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';

const _corpus = 'test/features/capture/data/parse/corpus';
const _holdoutSha256 = '60f07d21466bda00a58fee4af427a6f2a3c4102040570b81e4bb0abee6378014';
const _reader = GenericParser();

List<Map<String, dynamic>> _load(String split) {
  final file = File('$_corpus/$split.jsonl');
  if (split == 'holdout') {
    final digest = const DartSha256().hashSync(file.readAsBytesSync()).bytes;
    expect(digest.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(), _holdoutSha256);
  }
  return [for (final line in file.readAsLinesSync()) jsonDecode(line) as Map<String, dynamic>];
}

ParseResult _parse(String text, String base, {bool notification = false}) => _reader.parse(
  CaptureMessage(
    sourceKind: notification ? CaptureSourceKind.notification : CaptureSourceKind.sms,
    sourceApp: notification ? 'com.example.bank' : 'sms',
    sender: notification ? null : 'VM-XYZBNK-T',
    body: text,
    receivedAt: 1767225600000,
  ),
  issuer: 'custom.example',
  baseCurrency: base,
  chosenSource: notification,
);

void main() {
  test('synthetic holdout meets general-reader accuracy targets', () {
    final tuning = _load('tuning');
    final holdout = _load('holdout');
    final positive = holdout.where((example) => example['payment'] == true).toList();
    final negative = holdout.where((example) => example['payment'] == false).toList();
    expect(tuning.length + holdout.length, 300);
    expect(positive.map((example) => example['format']).toSet(), hasLength(25));
    expect(positive, hasLength(80));
    expect(negative, hasLength(40));
    expect(
      tuning.map((example) => example['text']).toSet().intersection(holdout.map((example) => example['text']).toSet()),
      isEmpty,
    );
    var readable = 0, wrongReadable = 0, correct = 0, currencies = 0, suffixes = 0, references = 0, merchants = 0;
    for (final example in positive) {
      final result = _parse(
        example['text'] as String,
        example['base'] as String,
        notification: example['notification'] == true,
      );
      if (result is! Parsed) continue;
      final payment = result.payment;
      final correctAmount = payment.amount == example['amount'] && payment.direction.code == example['direction'];
      if (!payment.reviewOnly) {
        readable++;
        if (!correctAmount) wrongReadable++;
      }
      if (correctAmount) correct++;
      if (payment.currency == example['currency']) currencies++;
      if (payment.account?.last4 == example['last4']) suffixes++;
      if (payment.reference == example['reference']) references++;
      if (payment.counterparty?.toLowerCase() == (example['merchant'] as String).toLowerCase()) merchants++;
    }
    final falsePositives = [
      for (final example in negative)
        if (_parse(example['text'] as String, example['base'] as String) is Parsed) example,
    ];
    final metrics =
        'readable=$readable wrong=$wrongReadable correct=$correct currency=$currencies '
        'suffix=$suffixes reference=$references merchant=$merchants false_positive=${falsePositives.length}';
    expect(readable, greaterThanOrEqualTo(80), reason: metrics);
    expect(wrongReadable / readable, lessThanOrEqualTo(0.01), reason: metrics);
    expect(correct / positive.length, greaterThanOrEqualTo(0.85), reason: metrics);
    expect(falsePositives.length / negative.length, lessThanOrEqualTo(0.02), reason: metrics);
    expect(falsePositives.any((example) => example['otp'] == true), isFalse);
    expect(currencies / positive.length, greaterThanOrEqualTo(0.98), reason: metrics);
    expect(suffixes / positive.length, greaterThanOrEqualTo(0.90), reason: metrics);
    expect(references / positive.length, greaterThanOrEqualTo(0.90), reason: metrics);
    expect(merchants / positive.length, greaterThanOrEqualTo(0.70), reason: metrics);
  });

  test('unsupported currencies, excess precision and contradictory directions go to unread review', () {
    for (final text in [
      'JPY 42 debited from A/c XX1234 to Example Shops. Ref 710000010000',
      'KWD 20.500 debited from A/c XX1234 to Example Shops. Ref 710000010000',
      'USD 20.123 debited from A/c XX1234 to Example Shops. Ref 710000010000',
      'ZZZ 20.05 debited from A/c XX1234 to Example Shops. Ref 710000010000',
      'USD 20.05 debited and credited to A/c XX1234. Ref 710000010000',
    ]) {
      expect(_parse(text, 'USD'), isA<Ambiguous>(), reason: text);
    }
  });

  test('sets optional evidence confidence and resolves Rs from compatible base currency', () {
    final result = _parse('Rs. 120.25 debited from A/c XX1234 to Example Shops. Ref 710000010000', 'PKR') as Parsed;
    expect(result.payment.currency, 'PKR');
    expect(result.payment.confidence, 100);
    expect(ParsedPayment.fromJson(result.payment.toJson()), result.payment);
  });
}
