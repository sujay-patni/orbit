// All messages here are synthetic: made-up amounts, digits, names and references (PLAN section 9).
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/parse/capture_parser.dart';
import 'package:orbit/features/capture/data/payment_key.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/domain/parse/message_grammar.dart' as g;

const _t = 1767225600000; // 1 Jan 2026 00:00 UTC

CaptureMessage sms(String sender, String body, {int at = _t}) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: sender,
  body: body,
  receivedAt: at,
  deliveryKey: 'k',
);
CaptureMessage note(String pkg, String body, {String? title, int at = _t}) => CaptureMessage(
  sourceKind: CaptureSourceKind.notification,
  sourceApp: pkg,
  title: title,
  body: body,
  receivedAt: at,
  deliveryKey: 'k',
);

const registry = ProviderRegistry();
ParsedPayment parsed(CaptureMessage m) {
  final r = registry.parse(m);
  expect(r, isA<Parsed>(), reason: '$r');
  return (r as Parsed).payment;
}

void main() {
  // Wording patterns supplied for D2 on 13 Nov; all details below are replaced with synthetic values.
  group('D2 synthetic format regressions', () {
    test('Scapia successful txn without digits keeps the account unresolved', () {
      final p = parsed(
        sms(
          'VM-SCAPIA',
          'Hi! Your txn of ₹275.00 at Example Media on your Scapia Federal RuPay credit card was successful. Not you? Go to Scapia support on the app.- Federal Bank',
        ),
      );
      expect(p.providerId, 'scapia');
      expect(p.amount, 27500);
      expect(p.kind, PaymentKind.expense);
      expect(p.account, const AccountHint(issuer: 'scapia', kind: AccountKind.card));
      expect(p.counterparty, 'Example Media');
    });
    test('advance debit notice is final not a completed payment', () {
      final message = sms(
        'VM-ICICIB',
        'ICICI Bank SAVINGS Account XX333 will be debited for Rs 82.00 on 02-Jan-26 towards Autopay for Example Music, EXAMPLE, Unique Mandate Number syntheticmandate@upi',
      );
      expect(registry.parse(message), const NotAPayment(NotPaymentReason.pending));
      expect(registry.parse(sms('XY-UNKNOWN', message.body)), const NotAPayment(NotPaymentReason.pending));
    });
    test('HSBC card used at merchant ignores both limit and due amounts', () {
      final p = parsed(
        sms(
          'VM-HSBCIN',
          'HSBC Credit Card xx2468 used at CAS*EXAMPLE for INR 617.00 on 01/01/26. Avl limit INR 85000.00; due INR 1100.00. Call support to report fraud.',
        ),
      );
      expect(p.amount, 61700);
      expect(p.account, const AccountHint(issuer: 'hsbc', kind: AccountKind.card, last4: '2468'));
      expect(p.counterparty, 'CAS*EXAMPLE');
    });
    test('ICICI debit with credited payee and colon UPI reference', () {
      final p = parsed(
        sms(
          'VM-ICICIB',
          'ICICI Bank Acct XX333 debited for Rs 245.00 on 01-Jan-26; Example Person credited. UPI:612300001234. Call support for dispute.',
        ),
      );
      expect(p.direction, PaymentDirection.debit);
      expect(p.amount, 24500);
      expect(p.reference, '612300001234');
      expect(p.account, const AccountHint(issuer: 'icici', kind: AccountKind.bank, last4: '333'));
      expect(p.counterparty, 'Example Person');
    });
    test('HDFC unmasked four-digit suffix is read without guessing', () {
      final p = parsed(
        sms(
          'VM-HDFCBK',
          'Spent Rs.280 On HDFC Bank Card 8642 At Example Foods On 2026-01-01:16:11:15.Not You? To Block+Reissue Call support',
        ),
      );
      expect(p.amount, 28000);
      expect(p.account, const AccountHint(issuer: 'hdfc', kind: AccountKind.card, last4: '8642'));
      expect(p.counterparty, 'Example Foods');
    });
    test('Zaggle meal wallet has its own suffix and excludes available balance', () {
      final p = parsed(
        sms(
          'VM-ZAGGLE',
          'INR 620 was spent on your MEAL WALLET ending XXXX 3579 on 01-JAN-26 10:42 PM at RAZ*Example. Avl bal: INR 15000.00 ZAGGLE',
        ),
      );
      expect(p.amount, 62000);
      expect(p.account, const AccountHint(issuer: 'zaggle', kind: AccountKind.wallet, last4: '3579'));
      expect(p.counterparty, 'RAZ*Example');
    });
    test('scheduled mutual-fund autopay is final not a payment', () {
      expect(
        registry.parse(
          sms(
            'VM-HSBCIN',
            'Dear Customer, Your HSBC UPI AutoPay for 2500.00 towards EXAMPLE FUND AUTOPAY is scheduled on 02/01/2026. Please ensure sufficient balance in your account. Ref no syntheticmandate@upi.',
          ),
        ),
        const NotAPayment(NotPaymentReason.pending),
      );
    });
    test('HSBC received-a-payment wording is a card repayment, not income', () {
      final p = parsed(
        sms(
          'VM-HSBCIN',
          'Dear Customer, we have received a payment of INR 14321.50 for credit card ending 2468 on 01-JAN-26. Thank you for using HSBC credit card.',
        ),
      );
      expect(p.amount, 1432150);
      expect(p.kind, PaymentKind.cardRepayment);
      expect(p.direction, PaymentDirection.credit);
      expect(p.account, const AccountHint(issuer: 'hsbc', kind: AccountKind.card, last4: '2468'));
    });
  });
  group('amounts', () {
    test('minor units', () {
      expect(g.toMinor('1,23,456.7'), 12345670);
      expect(g.toMinor('450'), 45000);
      expect(g.toMinor('450.05'), 45005);
      expect(g.toMinor('4x'), isNull);
    });
    test('balance, limit and due figures are skipped', () {
      final a = g.paymentAmounts('Rs.450.00 spent. Avl Bal Rs 12,000.00. Avl limit: INR 50,000');
      expect(a.map((e) => e.minor), [45000]);
    });
  });

  group('HDFC', () {
    test('card spend', () {
      final p = parsed(
        sms(
          'VM-HDFCBK-S',
          'Rs.450.00 spent on HDFC Bank Card x4321 at SWIGGY on 2026-01-01:13:05:11.Avl bal: Rs.12000.00. Not you? Call 18002586161',
        ),
      );
      expect(p.providerId, 'hdfc');
      expect(p.direction, PaymentDirection.debit);
      expect(p.kind, PaymentKind.expense);
      expect(p.amount, 45000);
      expect(p.account, const AccountHint(issuer: 'hdfc', kind: AccountKind.card, last4: '4321'));
      expect(p.counterparty, 'SWIGGY');
    });
    test('UPI debit from account with reference', () {
      final p = parsed(
        sms(
          'AD-HDFCBK',
          'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901 Not You? Call 18002586161',
        ),
      );
      expect(p.direction, PaymentDirection.debit);
      expect(p.account, const AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678'));
      expect(p.reference, '612345678901');
      expect(p.counterparty, 'CAFE AROMA');
    });
    test('credit to account', () {
      final p = parsed(
        sms(
          'VM-HDFCBK',
          'Rs. 5,000.00 credited to HDFC Bank A/c XX5678 on 01-01-26 by VPA friend.one@okaxis (UPI Ref No 698765432101)',
        ),
      );
      expect(p.direction, PaymentDirection.credit);
      expect(p.kind, PaymentKind.income);
      expect(p.amount, 500000);
      expect(p.reference, '698765432101');
      expect(p.counterparty, 'friend.one@okaxis');
    });
    test('card bill paid from the bank account', () {
      final p = parsed(
        sms(
          'VM-HDFCBK',
          'Rs 25,000.00 debited from A/c XX5678 towards HDFC Bank Credit Card XX4321 on 01-01-26. Ref 712345678901',
        ),
      );
      expect(p.kind, PaymentKind.cardRepayment);
      expect(p.direction, PaymentDirection.debit);
      expect(p.account?.kind, AccountKind.bank);
      expect(p.account?.last4, '5678');
    });
    test('card payment received on the card', () {
      final p = parsed(
        sms(
          'VM-HDFCBK',
          'Payment of Rs 25,000.00 received towards your HDFC Bank Credit Card ending 4321 on 01-01-26.',
        ),
      );
      expect(p.kind, PaymentKind.cardRepayment);
      expect(p.direction, PaymentDirection.credit);
      expect(p.account, const AccountHint(issuer: 'hdfc', kind: AccountKind.card, last4: '4321'));
    });
    test('refund on card', () {
      final p = parsed(
        sms('VM-HDFCBK', 'Refund of Rs.199.00 from AMAZON has been credited to your HDFC Bank Card x4321 on 01-01-26'),
      );
      expect(p.kind, PaymentKind.refund);
      expect(p.direction, PaymentDirection.credit);
      expect(p.amount, 19900);
      // Wave 38: the merchant stops before "has been credited" (the refund is matched to its purchase by it).
      expect(p.counterparty, 'AMAZON');
    });
    test('reversal', () {
      final p = parsed(sms('VM-HDFCBK', 'Rs.75.00 reversed to your A/c XX5678 for txn Ref 612345000001'));
      expect(p.kind, PaymentKind.reversal);
      expect(p.direction, PaymentDirection.credit);
    });
    test('foreign currency card spend keeps the foreign amount', () {
      final p = parsed(
        sms('VM-HDFCBK', 'USD 12.50 spent on HDFC Bank Card x4321 at SOMESTORE.COM on 01-01-26 (approx INR 1,050.00)'),
      );
      expect(p.currency, 'USD');
      expect(p.amount, 1250);
    });
    test('missing card digits gives no digits, never a guess', () {
      final p = parsed(sms('VM-HDFCBK', 'Rs.99.00 spent on your HDFC Bank Credit Card at METRO on 01-01-26'));
      expect(p.account, const AccountHint(issuer: 'hdfc', kind: AccountKind.card));
    });
  });

  group('not a payment (final)', () {
    final cases = <String, NotPaymentReason>{
      'Your OTP for txn of Rs 450.00 at SWIGGY on HDFC Bank card x4321 is 123456. Do not share': NotPaymentReason.otp,
      'Txn of Rs.450.00 on HDFC Bank Card x4321 at SWIGGY failed due to incorrect PIN': NotPaymentReason.failed,
      'Rs 900 requested by friend.one@okaxis on HDFC Bank UPI. Approve in app': NotPaymentReason.request,
      'friend.one has requested Rs 900 from you via UPI': NotPaymentReason.request,
      'Your payment of Rs 300 is pending. Amount will be credited back if not completed': NotPaymentReason.pending,
      'Avl Bal in A/c XX5678 is Rs 12,000.00 as of 01-01-26': NotPaymentReason.balanceOnly,
      'Your HDFC Bank Credit Card x4321 statement is generated. Total amount due Rs 5,400. Minimum due Rs 270':
          NotPaymentReason.billReminder,
      'Get a pre-approved loan of Rs 5,00,000 instantly! Apply now. T&C': NotPaymentReason.promo,
    };
    cases.forEach((body, reason) {
      test(reason.code, () => expect(registry.parse(sms('VM-HDFCBK', body)), NotAPayment(reason)));
    });
    test('not a payment is never rescued by the generic parser', () {
      expect(registry.parse(sms('XY-RANDOM', 'Your OTP is 998877 for Rs 10')), const NotAPayment(NotPaymentReason.otp));
    });
  });

  group('apps and wallets', () {
    test('GPay notification', () {
      final p = parsed(
        note('com.google.android.apps.nbu.paisa.user', 'You paid ₹180.00 to Cafe Aroma', title: 'Payment successful'),
      );
      expect(p.providerId, 'gpay');
      expect(p.amount, 18000);
      expect(p.account, const AccountHint(issuer: 'gpay', kind: AccountKind.upi));
      expect(p.counterparty, 'Cafe Aroma');
    });
    test('GPay received', () {
      final p = parsed(
        note('com.google.android.apps.nbu.paisa.user', 'Friend One sent you ₹250', title: 'Received ₹250'),
      );
      expect(p.direction, PaymentDirection.credit);
    });
    test('Amazon Pay wallet top-up', () {
      final p = parsed(sms('AX-AMAZON', 'Rs 1,000 added to your Amazon Pay balance. Balance is Rs 1,250'));
      expect(p.kind, PaymentKind.walletTopUp);
      expect(p.account?.kind, AccountKind.wallet);
      expect(p.amount, 100000);
    });
    test('ICICI card from SMS', () {
      final p = parsed(
        sms(
          'JD-ICICIB',
          'INR 2,340.00 spent using ICICI Bank Card XX9876 on 01-Jan-26 on AMAZON PAY IN. Avl Limit: INR 1,20,000.00.',
        ),
      );
      expect(p.providerId, 'icici');
      expect(p.account, const AccountHint(issuer: 'icici', kind: AccountKind.card, last4: '9876'));
      expect(p.amount, 234000);
    });
  });

  group('registry', () {
    test('unknown source is read review-only by the generic parser', () {
      final p = parsed(sms('XY-NEWBNK', 'Rs 120.00 debited from A/c XX1111 to SHOP ONE. Ref 612300000002'));
      expect(p.providerId, 'generic');
      expect(p.reviewOnly, isTrue);
      expect(p.account?.issuer, 'unknown');
    });
    test('unknown wording gives no match, no invented fields', () {
      expect(registry.parse(sms('VM-HDFCBK', 'Thank you for banking with us')), const NoMatch());
    });
    test('two different payment amounts are ambiguous', () {
      expect(
        registry.parse(sms('VM-HDFCBK', 'Rs 100 debited and Rs 250 debited from A/c XX5678')),
        const Ambiguous('several amounts'),
      );
    });
    test('sender codes', () {
      expect(senderCode('VM-HDFCBK-S'), 'HDFCBK');
      expect(senderCode('AD-ICICIB'), 'ICICIB');
      expect(senderCode('HDFCBK'), 'HDFCBK');
    });
    test('notification from an app with no provider is generic', () {
      final r = registry.parse(note('com.example.other', 'Rs 50 paid to Someone'));
      expect((r as Parsed).payment.reviewOnly, isTrue);
    });
  });

  group('payment key', () {
    final bankSms = sms(
      'VM-HDFCBK',
      'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901',
    );
    final gpay = note(
      'com.google.android.apps.nbu.paisa.user',
      'You paid ₹320.00 to CAFE AROMA. UPI Ref No 612345678901',
    );
    test('same message gives the same key', () {
      expect(paymentKey(parsed(bankSms)), paymentKey(parsed(bankSms)));
    });
    test('the same numeric reference from different issuers stays distinct', () {
      expect(paymentKey(parsed(bankSms)), isNot(paymentKey(parsed(gpay))));
      expect(paymentKey(parsed(bankSms)), 'ref|hdfc|612345678901|debit');
      expect(paymentKey(parsed(gpay)), 'ref|gpay|612345678901|debit');
    });
    test('same issuer, reference and direction is stable across notification and SMS', () {
      final notification = note('com.hdfcbank.android.now', bankSms.body);
      expect(paymentKey(parsed(notification)), paymentKey(parsed(bankSms)));
    });
    test('credit and debit with the same reference are different keys', () {
      final credit = sms('VM-HDFCBK', 'Rs 320.00 credited to A/c XX2222 from Example. Ref 612345678901');
      expect(paymentKey(parsed(credit)), isNot(paymentKey(parsed(bankSms))));
    });
    test('reference keys ignore arrival ordinal and normalize letter case', () {
      final lower = parsed(sms('VM-HDFCBK', 'Rs 320.00 debited from A/c XX5678. Ref abc123def456'));
      final upper = parsed(sms('VM-HDFCBK', 'Rs 320.00 debited from A/c XX5678. Ref ABC123DEF456'));
      expect(paymentKey(lower, ordinal: 7), paymentKey(upper));
      expect(paymentKey(lower), 'ref|hdfc|ABC123DEF456|debit');
    });
    test('without reference: fingerprint with ordinal keeps repeats apart', () {
      final coffee = parsed(sms('VM-HDFCBK', 'Rs.180.00 spent on HDFC Bank Card x4321 at CAFE AROMA'));
      expect(paymentKey(coffee, ordinal: 1), isNot(paymentKey(coffee, ordinal: 2)));
      expect(paymentKey(coffee), startsWith('fp|hdfc|hdfc:card:4321|debit|INR18000|'));
    });
    test('hashed key has no amount in clear', () {
      final h = hashedKey('fp|hdfc|hdfc:card:4321|debit|INR18000|29453760|1');
      expect(h, hasLength(64));
      expect(h.contains('18000'), isFalse);
    });
  });

  test('every provider package name was confirmed on a phone (owner phone session, 18 Nov 2026)', () {
    expect([
      for (final p in CaptureProviders.all)
        if (!p.packagesVerified) p.id,
    ], isEmpty);
    expect(CaptureProviders.all.firstWhere((p) => p.id == 'hdfc').packages, {
      'com.hdfcbank.android.now',
      'com.hdfcbank.payzapp',
    });
  });
}
