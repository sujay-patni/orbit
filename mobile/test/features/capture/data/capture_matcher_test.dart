// Synthetic payments only (PLAN section 9).
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/payment_key.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const _t = 1767225600000;
const _min = 60000;

const hdfcCard = AccountHint(issuer: 'hdfc', kind: AccountKind.card, last4: '4321');
const hdfcBank = AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678');
const iciciBank = AccountHint(issuer: 'icici', kind: AccountKind.bank, last4: '2222');
const gpay = AccountHint(issuer: 'gpay', kind: AccountKind.upi);

Account acct(String id, {bool card = false, bool deleted = false, String currency = 'INR'}) => Account(
  id: id,
  name: id,
  groupId: 'g',
  currency: currency,
  hidden: false,
  sortOrder: 0,
  paymentDay: card ? 5 : null,
  deleted: deleted,
);
Tx tx(String id, String type, String account, int amount, int date, {String? to}) => Tx(
  id: id,
  type: type,
  date: date,
  accountId: account,
  toAccountId: to,
  amount: amount,
  createdAt: date,
  updatedAt: date,
);

final accounts = [acct('card', card: true), acct('bank'), acct('icici'), acct('gone', deleted: true)];
final config = CaptureConfig(
  mappings: {
    hdfcCard.code: const AccountMapping(hdfcCard, 'card'),
    hdfcBank.code: const AccountMapping(hdfcBank, 'bank'),
    iciciBank.code: const AccountMapping(iciciBank, 'icici'),
    gpay.code: const AccountMapping(gpay, 'bank'),
  },
);
final resolver = AccountResolver(config, accounts);

Evidence ev(
  String id,
  String provider,
  AccountHint? hint,
  int amount, {
  PaymentDirection dir = PaymentDirection.debit,
  String? ref,
  int at = _t,
  CaptureSourceKind kind = CaptureSourceKind.sms,
  bool reviewOnly = false,
}) {
  final p = ParsedPayment(
    providerId: provider,
    direction: dir,
    kind: dir == PaymentDirection.debit ? PaymentKind.expense : PaymentKind.income,
    amount: amount,
    account: hint,
    reference: ref,
    occurredAt: at,
    reviewOnly: reviewOnly,
  );
  return Evidence(eventId: id, sourceKind: kind, paymentKey: paymentKey(p), payment: p);
}

CaptureItem item(String id, List<Evidence> e) =>
    CaptureItem(id: id, paymentKey: e.first.paymentKey, evidence: e, createdAt: _t, updatedAt: _t);

void main() {
  group('decide', () {
    test('the same payment key again is the same item', () {
      final a = ev('e1', 'hdfc', hdfcBank, 32000, ref: '612345678901');
      final again = ev('e2', 'hdfc', hdfcBank, 32000, ref: '612345678901', kind: CaptureSourceKind.notification);
      expect(
        CaptureMatcher.decide(again, [
          item('i1', [a]),
        ], resolver),
        isA<SameItem>(),
      );
    });

    test('same issuer and reference with a different amount gets a separate, stable review key', () {
      const reference = '612345678901';
      final first = item('first', [ev('old', 'hdfc', hdfcBank, 50000, ref: reference)]);
      final second = ev('new', 'hdfc', hdfcBank, 50100, ref: reference, kind: CaptureSourceKind.notification);
      final decision = CaptureMatcher.decide(second, [first], resolver) as NewItem;
      expect(decision.duplicateOf, 'first');
      expect(decision.paymentKey, isNot(first.paymentKey));
    });
    test('same reference from another issuer merges, keeping its own key', () {
      final bank = ev('e1', 'hdfc', hdfcBank, 32000, ref: '612345678901');
      final app = ev('e2', 'gpay', gpay, 32000, ref: '612345678901', kind: CaptureSourceKind.notification);
      final d = CaptureMatcher.decide(app, [
        item('i1', [bank]),
      ], resolver) as MergeInto;
      expect(d.itemId, 'i1');
      expect(d.reason, 'same_reference');
      expect(d.paymentKey, 'ref|gpay|612345678901|debit');
    });

    test('three sources, one payment, one item', () {
      final sms = ev('e1', 'hdfc', hdfcCard, 45000);
      final appNote = ev('e2', 'hdfc', hdfcCard, 45000, kind: CaptureSourceKind.notification, at: _t + _min);
      final i = item('i1', [sms]);
      expect(CaptureMatcher.decide(appNote, [i], resolver), isA<MergeInto>());
      final merged = i.copyWith(evidence: [sms, appNote]);
      final gpayNote = ev('e3', 'gpay', gpay, 45000, kind: CaptureSourceKind.notification, at: _t + 2 * _min);
      // GPay is mapped to the bank, not the card: amount and time alone do not merge across accounts.
      expect(CaptureMatcher.decide(gpayNote, [merged], resolver), isA<NewItem>());
    });

    test('two identical coffees from the same source stay two', () {
      final first = ev('e1', 'hdfc', hdfcCard, 18000);
      final second = ev('e2', 'hdfc', hdfcCard, 18000, at: _t + 20 * _min);
      expect(
        CaptureMatcher.decide(second, [
          item('i1', [first]),
        ], resolver),
        isA<NewItem>(),
      );
      final sameMinute = ev('e3', 'hdfc', hdfcCard, 18000, at: _t + 5000);
      final d = CaptureMatcher.decide(sameMinute, [
        item('i1', [first]),
      ], resolver) as NewItem;
      expect(d.paymentKey, endsWith('|2'));
    });

    test('unmapped account never merges by amount and time', () {
      const other = AccountHint(issuer: 'hsbc', kind: AccountKind.card, last4: '1111');
      final a = ev('e1', 'hsbc', other, 9900);
      final b = ev('e2', 'hsbc', other, 9900, kind: CaptureSourceKind.notification, at: _t + _min);
      expect(
        CaptureMatcher.decide(b, [
          item('i1', [a]),
        ], resolver),
        isA<NewItem>(),
      );
    });

    test('outside ten minutes is a new item', () {
      final a = ev('e1', 'hdfc', hdfcCard, 45000);
      final b = ev('e2', 'hdfc', hdfcCard, 45000, kind: CaptureSourceKind.notification, at: _t + 11 * _min);
      expect(
        CaptureMatcher.decide(b, [
          item('i1', [a]),
        ], resolver),
        isA<NewItem>(),
      );
    });

    test('two candidates is ambiguous: new item, no guess', () {
      final a = item('i1', [ev('e1', 'hdfc', hdfcCard, 45000)]);
      final b = item('i2', [ev('e2', 'scapia', hdfcCard, 45000, at: _t + _min)]);
      final c = ev('e3', 'hdfc', hdfcCard, 45000, kind: CaptureSourceKind.notification, at: _t + 2 * _min);
      expect(CaptureMatcher.decide(c, [a, b], resolver), isA<NewItem>());
    });
  });

  group('assess', () {
    test('typed entry on the same account within a day is a candidate, never automatic', () {
      final i = item('i1', [ev('e1', 'hdfc', hdfcBank, 32000, at: _t + 60 * _min)]);
      final m = CaptureMatcher.assess(
        i,
        [i],
        [tx('lunch', TxType.expense, 'bank', 32000, _t), tx('other', TxType.expense, 'card', 32000, _t)],
        resolver,
      );
      expect(m.accountId, 'bank');
      expect(m.typedCandidates, ['lunch']);
      expect(m.warnings, {MatchWarning.typedCandidate});
    });

    test('debits and credits rank exact first and apply the inclusive 200 minor-unit boundary', () {
      for (final (direction, type) in [
        (PaymentDirection.debit, TxType.expense),
        (PaymentDirection.credit, TxType.income),
      ]) {
        final pay = item('payment', [ev('event', 'hdfc', hdfcBank, 50000, dir: direction)]);
        final amounts = {
          'exact': 50000,
          'up': 50100,
          'down': 49900,
          'edge': 50200,
          'low': 49800,
          'over': 50201,
          'under': 49799,
          'far': 50300,
        };
        final candidates = [
          for (final e in amounts.entries) tx(e.key, type, 'bank', e.value, _t),
        ];
        final match = CaptureMatcher.assess(pay, [pay], candidates, resolver);
        expect(match.typedCandidates, ['exact', 'down', 'up', 'edge', 'low']);
        expect(match.typedDeltas, {'down': 100, 'up': 100, 'edge': 200, 'low': 200});
        expect(match.warnings, contains(MatchWarning.typedCandidate));

        final exactOwner = item('other', [ev('other-event', 'hdfc', hdfcBank, 50100, dir: direction)]);
        final shared = CaptureMatcher.assess(pay, [pay, exactOwner], candidates, resolver);
        expect(shared.typedCandidates, isNot(contains('up')));
      }
    });

    test('an approximate transfer with a shared reference still requires review', () {
      final out = item('out', [ev('out-event', 'hdfc', hdfcBank, 50000, ref: '612345678901')]);
      final inn = item('in', [
        ev('in-event', 'icici', iciciBank, 50150, dir: PaymentDirection.credit, ref: '612345678901'),
      ]);
      final match = CaptureMatcher.assess(out, [out, inn], const [], resolver);
      expect(match.transferWith, isNull);
      expect(match.possibleTransferWith, 'in');
    });
    test('an entry already saved from capture is not a typed candidate; a typed one still is', () {
      final i = item('i1', [ev('e1', 'hdfc', hdfcBank, 32000, at: _t + 60 * _min)]);
      final txs = [tx('captured', TxType.expense, 'bank', 32000, _t), tx('typed', TxType.expense, 'bank', 32000, _t)];
      final m = CaptureMatcher.assess(i, [i], txs, resolver, capturedTxIds: {'captured'});
      expect(m.typedCandidates, ['typed']);
      final only = CaptureMatcher.assess(i, [i], txs.take(1).toList(), resolver, capturedTxIds: {'captured'});
      expect(only.typedCandidates, isEmpty);
      expect(only.warnings, isEmpty);
    });

    test('cards look three days back', () {
      final i = item('i1', [ev('e1', 'hdfc', hdfcCard, 32000, at: _t + 2 * 24 * 60 * _min)]);
      expect(CaptureMatcher.assess(i, [i], [tx('t', TxType.expense, 'card', 32000, _t)], resolver).typedCandidates, [
        't',
      ]);
    });

    test('late credit after a typed transfer links to the transfer', () {
      final i = item('i1', [ev('e1', 'icici', iciciBank, 500000, dir: PaymentDirection.credit)]);
      final m = CaptureMatcher.assess(i, [i], [tx('t', TxType.transfer, 'bank', 500000, _t, to: 'icici')], resolver);
      expect(m.typedCandidates, ['t']);
    });

    test('shared reference pairs a debit and a credit between own accounts', () {
      final out = item('i1', [ev('e1', 'hdfc', hdfcBank, 500000, ref: '612345678901')]);
      final inn = item('i2', [ev('e2', 'icici', iciciBank, 500000, dir: PaymentDirection.credit, ref: '612345678901')]);
      final m = CaptureMatcher.assess(out, [out, inn], const [], resolver);
      expect(m.transferWith, 'i2');
      expect(m.warnings, contains(MatchWarning.transferPair));
    });

    test('amount and time only is a possible transfer', () {
      final out = item('i1', [ev('e1', 'hdfc', hdfcBank, 500000)]);
      final inn = item('i2', [ev('e2', 'icici', iciciBank, 500000, dir: PaymentDirection.credit, at: _t + 2 * _min)]);
      final m = CaptureMatcher.assess(out, [out, inn], const [], resolver);
      expect(m.transferWith, isNull);
      expect(m.possibleTransferWith, 'i2');
    });

    test('missing digits, unmapped or deleted account: no guessed account', () {
      const noDigits = AccountHint(issuer: 'hdfc', kind: AccountKind.card);
      final a = item('i1', [ev('e1', 'hdfc', noDigits, 100)]);
      expect(CaptureMatcher.assess(a, [a], const [], resolver).warnings, {MatchWarning.noAccount});
      const deletedHint = AccountHint(issuer: 'hsbc', kind: AccountKind.bank, last4: '9999');
      final r = AccountResolver(
        CaptureConfig(mappings: {deletedHint.code: const AccountMapping(deletedHint, 'gone')}),
        accounts,
      );
      final b = item('i2', [ev('e2', 'hsbc', deletedHint, 100)]);
      final m = CaptureMatcher.assess(b, [b], const [], r);
      expect(m.accountId, isNull);
      expect(m.warnings, {MatchWarning.accountMissing});
    });

    test('generic-only items are review only', () {
      final a = item('i1', [ev('e1', 'generic', hdfcBank, 100, reviewOnly: true)]);
      expect(CaptureMatcher.assess(a, [a], const [], resolver).warnings, {MatchWarning.reviewOnly});
    });

    test('best evidence: provider reading with digits wins', () {
      final i = item('i1', [
        ev('e1', 'gpay', gpay, 100, kind: CaptureSourceKind.notification),
        ev('e2', 'hdfc', hdfcBank, 100),
      ]);
      expect(i.payment.providerId, 'hdfc');
      expect(CaptureItem.evidenceFromJson(i.proposalJson).length, 2);
      expect(
        MatchInfo.fromJson(const MatchInfo(accountId: 'a', warnings: {MatchWarning.noAccount}).toJson()),
        const MatchInfo(accountId: 'a', warnings: {MatchWarning.noAccount}),
      );
    });
  });
}
