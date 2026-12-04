// Wave 38, D6: a refund is a negative expense in the original category, linked to its purchase when found, reviewed
// when not. Made-up messages only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_prefill.dart';
import 'package:orbit/features/capture/data/capture_proposer.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

const _t = 1767225600000;
const _day = 24 * 60 * 60 * 1000;
const _card = AccountHint(issuer: 'hdfc', kind: AccountKind.card, last4: '4321');
const _refund = 'Refund of Rs.199.00 from AMAZON has been credited to your HDFC Bank Card x4321 on 01-01-26';

void main() {
  late TestLedger l;
  late CaptureRepository repo;
  late CaptureApprovals approvals;
  late int gen;
  var n = 0;

  setUp(() async {
    l = await TestLedger.open();
    gen = l.runtime.datasetGeneration.value;
    repo = CaptureRepository(l.db, l.runtime.boundary, l.runtime.datasetGeneration, clock: () => _t);
    approvals = CaptureApprovals(l.store, repo, clock: () => _t, ids: () => 'cap${n++}');
    await repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: gen);
    await repo.mapAccount(_card, 'bank', expectedGeneration: gen);
  });
  tearDown(() => l.close());

  Future<void> purchase(
    String id,
    int amount, {
    String note = 'AMAZON order',
    int ago = 5,
    String account = 'bank',
  }) async {
    final r = await l.store.atomic(gen, (w) async {
      await w.save(
        SingleEntry(
          Tx(
            id: id,
            type: TxType.expense,
            date: _t - ago * _day,
            accountId: account,
            amount: amount,
            categoryId: 'food',
            tags: 'trip',
            note: note,
            createdAt: _t,
            updatedAt: _t,
          ),
        ),
      );
    });
    expect(r, isA<Saved>(), reason: '$r ${r is Refused ? r.message : ''}');
  }

  Future<CaptureItem> refundItem() async {
    await repo.intake([
      const CaptureMessage(
        sourceKind: CaptureSourceKind.sms,
        sourceApp: 'sms',
        sender: 'VM-HDFCBK',
        body: _refund,
        receivedAt: _t,
        deliveryKey: 'r1',
      ),
    ], expectedGeneration: gen);
    await repo.reassess(expectedGeneration: gen);
    final item = (await repo.openItems()).single;
    return item;
  }

  test('found: linked to the purchase; approve saves a negative expense in its category and tags', () async {
    await purchase('buy', 50000);
    final item = await refundItem();
    expect(item.payment.kind, PaymentKind.refund);
    expect(item.match.refundOf, 'buy');
    expect(item.match.warnings, isEmpty);
    expect(approvals.refundPurchase(item)?.id, 'buy');

    final r = await approvals.approve(item, generation: gen);
    final saved = (await l.storedTxs()).firstWhere((t) => t.id == (r as Approved).entryIds.single);
    expect(
      (saved.type, saved.accountId, saved.amount, saved.categoryId, saved.tags),
      (TxType.expense, 'bank', -19900, 'food', 'trip'),
    );
  });

  test('an exact-amount purchase wins over a larger one from the same merchant', () async {
    await purchase('big', 50000);
    await purchase('exact', 19900, note: 'Amazon  ORDER 2');
    expect((await refundItem()).match.refundOf, 'exact');
  });

  test('not found, ambiguous, too old or another account: reviewed, never one-tap', () async {
    Future<void> expectReview() async {
      final item = await refundItem();
      expect(item.match.refundOf, isNull);
      expect(item.match.warnings, contains(MatchWarning.refundUnmatched));
      expect(
        CaptureApprovals.offered(
          item,
          CaptureProposer.propose(
            item,
            rules: const [],
            targets: const RuleTargets(accounts: {}, categories: {}, tags: {}),
          ),
        ),
        isFalse,
      );
      final r = await approvals.approve(item, generation: gen);
      expect((r as NotApproved).reason, CaptureApprovals.needsReview);
      await l.db.delete(l.db.captureItems).go();
      await l.db.delete(l.db.captureEvents).go();
    }

    await expectReview(); // nothing to refund
    await purchase('old', 19900, ago: 100);
    await expectReview(); // older than 90 days
    await purchase('cash', 19900, account: 'cash');
    await expectReview(); // other account
    await purchase('a', 19900, ago: 3);
    await purchase('b', 19900, ago: 4);
    await expectReview(); // two exact purchases: ambiguous
  });

  test('Review / Save opens a matched refund in the purchase category and tags', () async {
    await purchase('buy', 50000);
    final item = await refundItem();
    final prefill = (await CapturePrefill.withRepository(repo).load(item.id))!;
    expect(
      (prefill.type, prefill.amountMinor, prefill.categoryId, prefill.tags),
      (TxType.expense, -19900, 'food', 'trip'),
    );
  });

  test('pure: merchant text must be in the purchase note; the purchase must not be after the refund', () {
    const p = ParsedPayment(
      providerId: 'hdfc',
      kind: PaymentKind.refund,
      direction: PaymentDirection.credit,
      amount: 19900,
      currency: 'INR',
      occurredAt: _t,
      counterparty: 'AMAZON',
    );
    Tx tx(String id, {String note = 'amazon', int date = _t - _day}) => Tx(
      id: id,
      type: TxType.expense,
      date: date,
      accountId: 'bank',
      amount: 19900,
      note: note,
      createdAt: _t,
      updatedAt: _t,
    );
    expect(CaptureMatcher.refundPurchase(p, 'bank', [tx('a')]), 'a');
    expect(CaptureMatcher.refundPurchase(p, 'bank', [tx('a', note: 'Flipkart')]), isNull);
    expect(CaptureMatcher.refundPurchase(p, 'bank', [tx('a', date: _t + _day)]), isNull);
  });
}
