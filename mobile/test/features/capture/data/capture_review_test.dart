import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/rules/data/rule_store.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/capture_category_fixture.dart';
import '../../../support/ledger_fixture.dart';

const _t = 1767225600000;
const _from = AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678');
const _to = AccountHint(issuer: 'icici', kind: AccountKind.bank, last4: '1234');

CaptureMessage _debit({String value = '100.00', String ref = '', String extra = ''}) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: 'VM-HDFCBK',
  body: 'Sent Rs.$value From HDFC Bank A/C *5678 To DEMO PAYER On 01/01/26 $ref $extra',
  receivedAt: _t,
  deliveryKey: 'out-$value-$ref-$extra',
);

CaptureMessage _credit({String value = '100.00', String ref = '', String key = 'in', int minutes = 2}) =>
    CaptureMessage(
      sourceKind: CaptureSourceKind.sms,
      sourceApp: 'sms',
      sender: 'AD-ICICIB',
      body: 'Rs.$value credited to A/c XX1234 from DEMO PAYER. $ref',
      receivedAt: _t + minutes * 60000,
      deliveryKey: key,
    );

void main() {
  late TestLedger ledger;
  late CaptureRepository repo;
  late CaptureApprovals approvals;
  late int generation;

  setUp(() async {
    ledger = await TestLedger.open(
      data: Fx.ledger(txs: [], categories: [Fx.food, Fx.salary]),
    );
    generation = ledger.runtime.datasetGeneration.value;
    repo = CaptureRepository(ledger.db, ledger.runtime.boundary, ledger.runtime.datasetGeneration);
    approvals = CaptureApprovals(ledger.store, repo);
    await repo.mapAccount(_from, Fx.cash.id, expectedGeneration: generation);
    await repo.mapAccount(_to, Fx.bank.id, expectedGeneration: generation);
  });

  tearDown(() => ledger.close());

  Future<void> intake(List<CaptureMessage> messages) async {
    final result = await repo.intake(messages, expectedGeneration: generation);
    expect(result.unread, 0);
    await repo.reassess(expectedGeneration: generation);
  }

  Future<CaptureItem> bySide(PaymentDirection direction) async =>
      (await repo.openItems()).firstWhere((item) => item.payment.direction == direction);

  test('either side can confirm a transfer once; the two source keys survive undo and a rescan', () async {
    const ref = 'UPI Ref 612345678912';
    await intake([_debit(ref: ref), _credit(ref: ref)]);
    final debit = await bySide(PaymentDirection.debit);
    final credit = await bySide(PaymentDirection.credit);
    final out = await approvals.prepareReview(credit, pair: true);
    expect(out.canSave, isTrue, reason: out.problem);
    expect(out.other?.id, debit.id);
    expect(await ledger.storedTxs(), isEmpty, reason: 'review does not write');
    final saved = await approvals.saveReview(out, generation: generation);
    expect(saved, isA<Saved>());
    final tx = (await ledger.storedTxs()).single;
    expect((tx.type, tx.accountId, tx.toAccountId, tx.amount), (TxType.transfer, Fx.cash.id, Fx.bank.id, 10000));
    expect(await repo.openItems(), isEmpty);
    for (final item in [debit, credit]) {
      expect((await ledger.store.sourceEntries('capture', item.paymentKey))!.$2, [(tx.id, SourceEntryState.active)]);
    }
    expect(await approvals.saveReview(out, generation: generation), isA<AlreadySaved>());
    expect(await approvals.undo([tx.id], generation: generation), isA<Saved>());
    await ledger.db.delete(ledger.db.captureItems).go();
    await ledger.db.delete(ledger.db.captureEvents).go();
    await intake([_credit(ref: ref)]);
    final replay = await bySide(PaymentDirection.credit);
    expect(replay.paymentKey, credit.paymentKey);
    expect(await approvals.approve(replay, generation: generation), isA<ApprovedEarlier>());
    expect(await ledger.storedTxs(), isEmpty);
  });

  test('time and exact amounts pair; fees require explicit and matching arithmetic', () async {
    await intake([_debit(value: '103.00', extra: 'Transfer fee: Rs.3.00.'), _credit()]);
    final debit = await bySide(PaymentDirection.debit);
    expect(debit.payment.explicitFee, 300);
    final review = await approvals.prepareReview(debit, pair: true);
    expect(review.canSave, isTrue, reason: review.problem);
    expect((review.proposal?.amount, review.fee), (10000, 300));
    expect(await approvals.saveReview(review, generation: generation), isA<Saved>());
    final rows = await ledger.storedTxs();
    expect(rows.where((row) => row.type == TxType.transfer).single.amount, 10000);
    expect(rows.where((row) => row.type == TxType.expense).single.amount, 300);
  });

  test('stale mapping or generation refuses the reviewed transfer without writing', () async {
    await intake([_debit(), _credit()]);
    final review = await approvals.prepareReview(await bySide(PaymentDirection.debit), pair: true);
    expect(review.canSave, isTrue, reason: review.problem);
    expect(await approvals.saveReview(review, generation: generation + 1), isA<Refused>());
    await repo.unmapAccount(_to, expectedGeneration: generation);
    expect(await approvals.saveReview(review, generation: generation), isA<Refused>());
    expect(await ledger.storedTxs(), isEmpty);
    expect(await repo.openItems(), hasLength(2));
  });

  test('competing credits do not produce a confirmable pair', () async {
    await intake([
      _debit(),
      _credit(ref: 'UPI Ref 612345678913'),
      _credit(ref: 'UPI Ref 612345678914', key: 'second-in', minutes: 3),
    ]);
    final review = await approvals.prepareReview(await bySide(PaymentDirection.debit), pair: true);
    expect(review.canSave, isFalse);
    expect(review.problem, contains('no unique'));
  });

  test('a separately recorded debit is shown without replacing it or saving a second transfer', () async {
    await categoriseCapturedMerchants(ledger, ['DEMO PAYER']);
    await intake([_debit()]);
    final debit = await bySide(PaymentDirection.debit);
    expect(await approvals.approve(debit, generation: generation), isA<Approved>());
    await intake([_credit()]);
    final credit = await bySide(PaymentDirection.credit);
    expect(await approvals.transferReviewIds([credit]), {credit.id});
    final preview = await approvals.prepareReview(credit, pair: true);
    expect(preview.existing?.type, TxType.expense);
    expect(preview.canSave, isFalse);
    expect(preview.canLinkExisting, isFalse);
    expect(await approvals.saveReview(preview, generation: generation), isA<Refused>());
    expect(await ledger.storedTxs(), hasLength(1));
    expect((await repo.item(credit.id))!.state, ItemState.open);
  });

  for (final (description, debit, credit) in [
    ('different amounts without a fee', _debit(value: '102.00'), _credit()),
    ('an explicit fee that does not add up', _debit(value: '103.00', extra: 'Fee: Rs.2.00'), _credit()),
    ('conflicting references', _debit(ref: 'UPI Ref 612345678912'), _credit(ref: 'UPI Ref 612345678913')),
    ('a time-only match outside the window', _debit(), _credit(minutes: 11)),
  ]) {
    test('no transfer suggestion for $description', () async {
      await intake([debit, credit]);
      final open = await repo.openItems();
      expect(open, hasLength(2));
      expect(await approvals.transferReviewIds(open), isEmpty);
      expect((await approvals.prepareReview(open.first, pair: true)).canSave, isFalse);
    });
  }

  test('an existing transfer links one capture on each side without a second ledger entry', () async {
    final tx = Fx.tx(
      'entered',
      type: TxType.transfer,
      category: null,
      amount: 10000,
      to: Fx.bank.id,
    ).copyWith(date: _t);
    expect(
      await ledger.store.atomic(generation, (writer) => writer.save(TransferEntry(tx, null)).then((_) {})),
      isA<Saved>(),
    );
    await intake([_debit(), _credit()]);
    for (final direction in PaymentDirection.values) {
      final item = await bySide(direction);
      final preview = await approvals.prepareReview(item, pair: true);
      expect(preview.existing?.id, tx.id);
      expect(preview.canLinkExisting, isTrue);
      expect(await approvals.linkTyped(item, tx.id, generation: generation), isA<Approved>());
      await repo.reassess(expectedGeneration: generation);
    }
    expect(await repo.openItems(), isEmpty);
    expect(await ledger.storedTxs(), hasLength(1));
  });

  test('expense and income defaults use their categories; retry or rule changes cannot double-save', () async {
    await categoriseCapturedMerchants(ledger, ['DEMO PAYER']);
    final rules = RuleStore(ledger.runtime, expectedDatasetGeneration: generation);
    await rules.save(
      const CategorisationRule(
        id: 'incoming',
        name: 'Incoming credit',
        conditions: RuleConditions(type: 'income', text: 'DEMO PAYER', textField: RuleTextField.merchant),
        actions: RuleActions(categoryId: 'salary'),
      ),
      null,
    );
    await intake([_debit(), _credit(value: '230.00')]);
    for (final (direction, category) in [(PaymentDirection.debit, 'food'), (PaymentDirection.credit, 'salary')]) {
      final item = await bySide(direction);
      final preview = await approvals.prepareReview(item);
      expect(preview.proposal?.categoryId, category, reason: preview.problem);
      expect(await approvals.saveReview(preview, generation: generation), isA<Saved>());
      expect(await approvals.saveReview(preview, generation: generation), isA<AlreadySaved>());
    }
    expect((await ledger.storedTxs()).map((row) => row.categoryId), unorderedEquals(['food', 'salary']));
  });

  test('create-account mapping verifies the original hint, currency, group, and generation', () async {
    await repo.unmapAccount(_from, expectedGeneration: generation);
    await intake([_debit()]);
    final item = await bySide(PaymentDirection.debit);
    expect(
      await repo.mapCreatedAccount(item, Fx.cash.id, groupKind: GroupKind.card, expectedGeneration: generation),
      isFalse,
    );
    await expectLater(
      repo.mapCreatedAccount(item, Fx.cash.id, groupKind: GroupKind.bank, expectedGeneration: generation + 1),
      throwsStateError,
    );
    expect(
      await repo.mapCreatedAccount(item, Fx.cash.id, groupKind: GroupKind.bank, expectedGeneration: generation),
      isTrue,
    );
    expect(
      await repo.mapCreatedAccount(item, Fx.bank.id, groupKind: GroupKind.bank, expectedGeneration: generation),
      isFalse,
    );
    expect((await repo.item(item.id))!.match.accountId, Fx.cash.id);
  });
}
