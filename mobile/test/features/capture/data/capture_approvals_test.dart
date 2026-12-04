// One-tap / batch approve and Undo through the real store (saving contract items 1, 4, 6). Synthetic SMS only.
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
const _bank = AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678');

CaptureMessage _sms(String body, String key) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: 'VM-HDFCBK',
  body: body,
  receivedAt: _t,
  deliveryKey: key,
);

const _lunch = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901';
const _books = 'Sent Rs.450.00 From HDFC Bank A/C *5678 To BOOK HUT On 01/01/26 Ref 612345678902';
// Unmapped account: a warning, never in one-tap or batch.
const _unknown = 'Sent Rs.75.00 From HDFC Bank A/C *9999 To TEA STALL On 01/01/26 Ref 612345678903';

void main() {
  late TestLedger l;
  late CaptureRepository repo;
  late CaptureApprovals approvals;
  late int gen;
  var n = 0;

  setUp(() async {
    l = await TestLedger.open();
    await categoriseCapturedMerchants(l, ['CAFE AROMA', 'BOOK HUT']);
    gen = l.runtime.datasetGeneration.value;
    repo = CaptureRepository(l.db, l.runtime.boundary, l.runtime.datasetGeneration, clock: () => _t);
    approvals = CaptureApprovals(l.store, repo, clock: () => _t, ids: () => 'cap${n++}');
    await repo.intake([_sms(_lunch, 's1'), _sms(_books, 's2'), _sms(_unknown, 's3')], expectedGeneration: gen);
    await repo.mapAccount(_bank, 'cash', expectedGeneration: gen);
    await repo.reassess(expectedGeneration: gen);
  });
  tearDown(() => l.close());

  Future<CaptureItem> byNote(String merchant) async =>
      (await repo.openItems()).firstWhere((i) => i.payment.counterparty == merchant);
  Future<List<String>> txIds() async => [for (final t in await l.storedTxs()) t.id];

  test('an ordinary capture needs an available category and no warnings for one-tap approval', () async {
    final lunch = await byNote('CAFE AROMA');
    final unknown = await byNote('TEA STALL');
    expect(unknown.match.warnings, isNotEmpty);
    expect(await approvals.offeredIds([lunch, unknown]), {lunch.id});

    await RuleStore(l.runtime, expectedDatasetGeneration: gen).delete('capture-fixture-CAFE AROMA', 1);
    expect(await approvals.offeredIds([lunch]), isEmpty);
    final before = await txIds();
    final result = await approvals.approve(lunch, generation: gen);
    expect((result as NotApproved).reason, CaptureApprovals.needsReview);
    expect(await txIds(), before);
    expect((await repo.item(lunch.id))!.state, ItemState.open);
  });

  test('approve saves once under capture/<payment key>; a retry is AlreadySaved and writes nothing', () async {
    final lunch = await byNote('CAFE AROMA');
    final first = await approvals.approve(lunch, generation: gen);
    expect(first, isA<Approved>());
    final ids = (first as Approved).entryIds;
    expect(ids, hasLength(1));
    final saved = (await l.storedTxs()).firstWhere((t) => t.id == ids.single);
    expect(
      (saved.type, saved.accountId, saved.amount, saved.note, saved.date),
      (TxType.expense, 'cash', 32000, 'CAFE AROMA', lunch.occurredAt),
    );
    expect((await repo.item(lunch.id))!.state, ItemState.saved);
    final (record, states) = (await l.store.sourceEntries('capture', lunch.paymentKey))!;
    expect(record.revision, 1);
    expect(states, [(ids.single, SourceEntryState.active)]);

    final before = await txIds();
    final retry = await approvals.approve(lunch, generation: gen);
    expect(retry, isA<ApprovedEarlier>());
    expect(await txIds(), before);
  });

  test('replay after the inbox is lost (restore + re-scan): same key, nothing new, item closed', () async {
    final lunch = await byNote('CAFE AROMA');
    await approvals.approve(lunch, generation: gen);
    final before = await txIds();
    await l.db.delete(l.db.captureItems).go();
    await l.db.delete(l.db.captureEvents).go();
    await repo.intake([_sms(_lunch, 's1-again')], expectedGeneration: gen);
    final again = await byNote('CAFE AROMA');
    expect(again.paymentKey, lunch.paymentKey);
    expect(await approvals.approve(again, generation: gen), isA<ApprovedEarlier>());
    expect(await txIds(), before);
    expect((await repo.item(again.id))!.state, ItemState.saved);
  });

  test('batch: dry run lists refusals with reasons before any write, then one atomic per item', () async {
    final selected = [await byNote('CAFE AROMA'), await byNote('BOOK HUT'), await byNote('TEA STALL')];
    final before = await txIds();
    final forecast = await approvals.check(selected, generation: gen);
    expect(forecast.approved.map((a) => a.itemId), [selected[0].id, selected[1].id]);
    expect(forecast.refused.single.itemId, selected[2].id);
    expect(forecast.refused.single.reason, CaptureApprovals.needsReview);
    expect(await txIds(), before, reason: 'the dry run writes nothing');
    expect((await repo.openItems()).length, 3);
    expect(await l.store.sourceEntries('capture', selected[0].paymentKey), isNull);

    final ok = {for (final a in forecast.approved) a.itemId};
    final run = await approvals.approveAll([
      for (final s in selected)
        if (ok.contains(s.id)) s,
    ], generation: gen);
    expect(run.approved, hasLength(2));
    expect(run.entryIds, hasLength(2));
    expect((await repo.openItems()).single.id, selected[2].id);
  });

  test('a stale item (changed after the dry run) is refused at write time, others still save', () async {
    final lunch = await byNote('CAFE AROMA'), books = await byNote('BOOK HUT');
    await repo.dismiss(books.id, expectedRevision: books.revision, expectedGeneration: gen);
    final run = await approvals.approveAll([lunch, books], generation: gen);
    expect(run.approved.single.itemId, lunch.id);
    expect(run.refused.single.reason, CaptureApprovals.changed);
  });

  test(
    'undo trashes the saved entries; items stay saved and are not re-offered; approve again writes nothing',
    () async {
      final lunch = await byNote('CAFE AROMA'), books = await byNote('BOOK HUT');
      final before = await txIds();
      final run = await approvals.approveAll([lunch, books], generation: gen);
      final undo = await approvals.undo(run.entryIds, generation: gen);
      expect(undo, isA<Saved>());
      expect(await txIds(), before);
      expect((await repo.openItems()).map((i) => i.payment.counterparty), ['TEA STALL']);
      final (_, states) = (await l.store.sourceEntries('capture', lunch.paymentKey))!;
      expect(states.single.$2, SourceEntryState.inBin);
      expect(await approvals.approve(lunch, generation: gen), isA<ApprovedEarlier>());
      expect(await txIds(), before);
    },
  );

  test('a dataset generation change refuses without writing', () async {
    final lunch = await byNote('CAFE AROMA');
    final before = await txIds();
    final r = await approvals.approve(lunch, generation: gen + 1);
    expect((r as NotApproved).reason, CaptureApprovals.replaced);
    expect(await approvals.undo(['t1'], generation: gen + 1), isNot(isA<Saved>()));
    expect(await txIds(), before);
    expect((await repo.item(lunch.id))!.state, ItemState.open);
  });

  test('refusal reasons never contain an amount', () {
    for (final r in [
      CaptureApprovals.changed,
      CaptureApprovals.needsReview,
      CaptureApprovals.transfer,
      CaptureApprovals.replaced,
    ]) {
      expect(r, isNot(matches(RegExp(r'\d'))));
    }
  });

  test('one-tap approve applies a merchant rule (rules loaded inside the block)', () async {
    final rules = RuleStore(l.runtime, expectedDatasetGeneration: gen);
    await rules.delete('capture-fixture-CAFE AROMA', 1);
    await rules.save(
      const CategorisationRule(
        id: 'r',
        name: 'Cafe rule',
        enabled: true,
        conditions: RuleConditions(type: 'expense', text: 'cafe aroma', textField: RuleTextField.merchant),
        actions: RuleActions(categoryId: 'food', tagIds: {'trip'}),
      ),
      null,
    );
    final r = await approvals.approve(await byNote('CAFE AROMA'), generation: gen);
    final saved = (await l.storedTxs()).firstWhere((t) => t.id == (r as Approved).entryIds.single);
    expect((saved.categoryId, saved.tags), ('food', 'trip'));
  });

  // R1 wave 29: an entry saved from capture is not a typed-entry candidate, so identical payments all approve.
  test('two identical captured payments: dry run and write agree, two entries, two sources', () async {
    const again = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678909';
    await repo.intake([_sms(again, 's9')], expectedGeneration: gen);
    await repo.reassess(expectedGeneration: gen);
    final both = (await repo.openItems()).where((i) => i.payment.counterparty == 'CAFE AROMA').toList();
    expect(both, hasLength(2));
    final forecast = await approvals.check(both, generation: gen);
    expect(forecast.approved, hasLength(2));
    final before = (await txIds()).length;
    final run = await approvals.approveAll(both, generation: gen);
    expect(run.approved.map((a) => a.itemId), forecast.approved.map((a) => a.itemId));
    expect((await txIds()).length, before + 2);
    for (final i in both) {
      final (_, states) = (await l.store.sourceEntries('capture', i.paymentKey))!;
      expect(states, hasLength(1));
    }
    expect((await repo.openItems()).where((i) => i.payment.counterparty == 'CAFE AROMA'), isEmpty);
  });

  test('second identical payment approved alone after the first: no "Needs a look"', () async {
    const again = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678909';
    await repo.intake([_sms(again, 's9')], expectedGeneration: gen);
    final both = (await repo.openItems()).where((i) => i.payment.counterparty == 'CAFE AROMA').toList();
    expect(await approvals.approve(both[0], generation: gen), isA<Approved>());
    await repo.reassess(expectedGeneration: gen);
    final second = await repo.item(both[1].id);
    expect(second!.match.warnings, isEmpty);
    expect(await approvals.approve(second, generation: gen), isA<Approved>());
  });

  test('a typed entry + an identical capture still needs a look (no double save)', () async {
    await l.store.atomic(gen, (w) async {
      final lunch = await byNote('CAFE AROMA');
      await w.save(
        SingleEntry(
          Tx(
            id: 'typed',
            type: TxType.expense,
            date: lunch.occurredAt,
            accountId: 'cash',
            amount: 32000,
            categoryId: 'food',
            createdAt: _t,
            updatedAt: _t,
          ),
        ),
      );
    });
    await repo.reassess(expectedGeneration: gen);
    final lunch = await byNote('CAFE AROMA');
    expect(lunch.match.warnings, contains(MatchWarning.typedCandidate));
    final forecast = await approvals.check([lunch], generation: gen);
    expect(forecast.refused.single.reason, CaptureApprovals.needsReview);
    final before = await txIds();
    expect(await approvals.approve(lunch, generation: gen), isA<NotApproved>());
    expect(await txIds(), before);
  });
}
