// Wave 37: "Already entered" link, retention for saved items, stale trust cleanup. Made-up messages only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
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
const _day = 24 * 60 * 60 * 1000;
const _bank = AccountHint(issuer: 'hdfc', kind: AccountKind.bank, last4: '5678');
const _lunch = 'Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678901';
const _books = 'Sent Rs.450.00 From HDFC Bank A/C *5678 To BOOK HUT On 01/01/26 Ref 612345678902';

CaptureMessage _sms(String body, String key) => CaptureMessage(
  sourceKind: CaptureSourceKind.sms,
  sourceApp: 'sms',
  sender: 'VM-HDFCBK',
  body: body,
  receivedAt: _t,
  deliveryKey: key,
);

void main() {
  late TestLedger l;
  late CaptureRepository repo;
  late CaptureApprovals approvals;
  late int gen;
  var now = _t;

  setUp(() async {
    now = _t;
    l = await TestLedger.open(data: Fx.ledger(categories: [Fx.food, Fx.salary]));
    gen = l.runtime.datasetGeneration.value;
    repo = CaptureRepository(l.db, l.runtime.boundary, l.runtime.datasetGeneration, clock: () => now);
    approvals = CaptureApprovals(l.store, repo, clock: () => now);
    await repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: gen);
    await repo.intake([_sms(_lunch, 's1'), _sms(_books, 's2')], expectedGeneration: gen);
    await repo.mapAccount(_bank, 'cash', expectedGeneration: gen);
  });
  tearDown(() => l.close());

  // The fixture ledger starts with one seed entry, t1.
  Future<List<String>> txIds() async => [
    for (final t in await l.storedTxs())
      if (t.id != 't1') t.id,
  ];
  Future<CaptureItem> item(String merchant) async =>
      (await repo.openItems()).firstWhere((i) => i.payment.counterparty == merchant);
  Future<void> typed(String id, int amount) => l.store.atomic(gen, (w) async {
    await w.save(
      SingleEntry(
        Tx(
          id: id,
          type: TxType.expense,
          date: _t,
          accountId: 'cash',
          amount: amount,
          categoryId: Fx.food.id,
          createdAt: _t,
          updatedAt: _t,
        ),
      ),
    );
  });

  group('"Already entered"', () {
    test(
      'links the typed entry under the payment key, closes the item, saves nothing new; a retry writes nothing',
      () async {
        await typed('typed', 32000);
        await repo.reassess(expectedGeneration: gen);
        final lunch = await item('CAFE AROMA');
        expect(lunch.match.typedCandidates, ['typed']);
        expect(approvals.typedCandidates(lunch).map((t) => t.id), ['typed']);

        expect(await approvals.linkTyped(lunch, 'typed', generation: gen), isA<Approved>());
        expect(await txIds(), ['typed']);
        expect((await repo.item(lunch.id))!.state, ItemState.saved);
        expect((await l.store.sourceEntries('capture', lunch.paymentKey))!.$2, [('typed', SourceEntryState.active)]);

        expect(await approvals.linkTyped(lunch, 'typed', generation: gen), isA<ApprovedEarlier>());
        expect(await txIds(), ['typed']);
      },
    );

    test('an existing uncategorised entry can still be linked without editing it', () async {
      final legacy = Fx.tx('legacy', amount: 32000, category: null).copyWith(date: _t);
      await l.db.into(l.db.txs).insert(OrbitDao.txRow(legacy));
      await repo.reassess(expectedGeneration: gen);
      final lunch = await item('CAFE AROMA');

      expect(lunch.match.typedCandidates, [legacy.id]);
      expect(await approvals.linkTyped(lunch, legacy.id, generation: gen), isA<Approved>());
      expect((await l.dao.txsByIds([legacy.id])).single, legacy);
      expect((await l.store.sourceEntries('capture', lunch.paymentKey))!.$2, [(legacy.id, SourceEntryState.active)]);
    });

    test('an entry that is not a candidate (other amount) is refused; nothing linked', () async {
      await typed('typed', 32000);
      await typed('other', 99900);
      await repo.reassess(expectedGeneration: gen);
      final lunch = await item('CAFE AROMA');
      final r = await approvals.linkTyped(lunch, 'other', generation: gen);
      expect((r as NotApproved).reason, CaptureApprovals.notCandidate);
      expect(await l.store.sourceEntries('capture', lunch.paymentKey), isNull);
      expect((await repo.item(lunch.id))!.state, ItemState.open);
    });

    test('a changed item or a replaced dataset is refused without writing', () async {
      await typed('typed', 32000);
      await repo.reassess(expectedGeneration: gen);
      final lunch = await item('CAFE AROMA');
      expect(await approvals.linkTyped(lunch, 'typed', generation: gen + 1), isA<NotApproved>());
      await repo.dismiss(lunch.id, expectedRevision: lunch.revision, expectedGeneration: gen);
      final r = await approvals.linkTyped(lunch, 'typed', generation: gen);
      expect((r as NotApproved).reason, CaptureApprovals.changed);
      expect(await l.store.sourceEntries('capture', lunch.paymentKey), isNull);
    });

    test('once linked, the typed entry is no longer a candidate for an identical payment', () async {
      await typed('typed', 32000);
      await repo.reassess(expectedGeneration: gen);
      await approvals.linkTyped(await item('CAFE AROMA'), 'typed', generation: gen);
      await repo.intake([
        _sms('Sent Rs.320.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678909', 's3'),
      ], expectedGeneration: gen);
      await repo.reassess(expectedGeneration: gen);
      expect((await item('CAFE AROMA')).match.typedCandidates, isEmpty);
    });
  });

  group('automatic recurring link', () {
    Future<Tx> seed(
      String id, {
      bool recurring = true,
      int amount = 32000,
      int date = _t,
      String account = 'cash',
      String type = TxType.expense,
      String note = 'Cafe Aroma',
    }) async {
      final tx = Fx.tx(id, amount: amount, account: account, type: type, category: Fx.categoryFor(type)).copyWith(
        date: date,
        note: note,
        recurringId: recurring ? 'schedule-$id' : null,
      );
      await l.dao.upsertTx(tx);
      return tx;
    }

    test('links the existing occurrence once, without offering ledger Undo', () async {
      final recurring = await seed('recurring');
      final lunch = await item('CAFE AROMA');
      final runs = await Future.wait([approvals.autoSave(generation: gen), approvals.autoSave(generation: gen)]);
      expect(runs.expand((run) => run.entryIds), isEmpty);
      expect((await repo.item(lunch.id))!.state, ItemState.saved);
      expect(await repo.entriesLinkedTo(lunch), {recurring.id});
      expect(await repo.autoSavedSince(0), isEmpty);

      await repo.intake([_sms(_lunch, 's1')], expectedGeneration: gen);
      await approvals.autoSave(generation: gen);
      expect(await txIds(), [recurring.id]);
      expect((await l.dao.txsByIds([recurring.id])).single, recurring);
      expect(await repo.entriesLinkedTo(lunch), {recurring.id});
    });

    test('two independent exact payments leave the repeating entry in review', () async {
      await seed('recurring');
      final lunch = await item('CAFE AROMA');
      await repo.intake([
        _sms(_lunch.replaceFirst('612345678901', '612345678999'), 'other-payment'),
      ], expectedGeneration: gen);
      await approvals.autoSave(generation: gen);
      expect(await repo.entriesLinkedTo(lunch), isEmpty);
      expect((await repo.openItems()).where((i) => i.payment.amount == 32000), hasLength(2));
      expect(await txIds(), ['recurring']);
    });

    for (final recurring in [false, true]) {
      test('a competing ${recurring ? 'recurring' : 'manual'} entry keeps the item open', () async {
        await seed('primary');
        await seed('competing', recurring: recurring);
        final lunch = await item('CAFE AROMA');
        await approvals.autoSave(generation: gen);
        expect((await repo.item(lunch.id))!.state, ItemState.open);
        expect(await repo.entriesLinkedTo(lunch), isEmpty);
      });
    }

    for (final (label, create) in <(String, Future<Tx> Function())>[
      ('amount', () => seed('compare', amount: 32001)),
      ('date', () => seed('compare', date: _t - _day)),
      ('account', () => seed('compare', account: 'bank')),
      ('direction', () => seed('compare', type: TxType.income)),
      ('merchant', () => seed('compare', note: 'Different vendor')),
    ]) {
      test('a different $label leaves the payment open', () async {
        await create();
        final lunch = await item('CAFE AROMA');
        await approvals.autoSave(generation: gen);
        expect((await repo.item(lunch.id))!.state, ItemState.open);
        expect(await repo.entriesLinkedTo(lunch), isEmpty);
      });
    }

    test('a stale generation does not link a payment', () async {
      await seed('recurring');
      final lunch = await item('CAFE AROMA');
      await approvals.autoSave(generation: gen + 1);
      expect((await repo.item(lunch.id))!.state, ItemState.open);
      expect(await repo.entriesLinkedTo(lunch), isEmpty);
    });
  });

  test('retention (run by the after-capture step) clears text of saved items too, 30 days on', () async {
    await categoriseCapturedMerchants(l, ['CAFE AROMA']);
    expect(await approvals.approve(await item('CAFE AROMA'), generation: gen), isA<Approved>());
    Future<int> withText() async => (await l.db.select(l.db.captureEvents).get()).where((e) => e.body != null).length;
    expect(await withText(), 2);
    now = _t + 29 * _day;
    await approvals.autoSave(generation: gen);
    expect(await withText(), 2, reason: 'not yet 30 days');
    now = _t + 31 * _day;
    await approvals.autoSave(generation: gen);
    expect(await withText(), 1, reason: 'the saved payment lost its text; the open one keeps it');
    final rows = await l.db.select(l.db.captureEvents).get();
    expect(rows.every((r) => r.bodyHash.isNotEmpty), isTrue);
  });

  test('trust whose rule is gone is dropped by the after-capture step; an edited rule keeps its record', () async {
    final rules = RuleStore(l.runtime, expectedDatasetGeneration: gen);
    CategorisationRule rule(String id) => CategorisationRule(
      id: id,
      name: id,
      conditions: const RuleConditions(type: 'expense', text: 'cafe', source: 'capture'),
      actions: const RuleActions(categoryId: 'food'),
    );
    await rules.save(rule('kept'), null);
    await rules.save(rule('gone'), null);
    await repo.trust(const TrustedRule('kept', 1, 200000), expectedGeneration: gen);
    await repo.trust(const TrustedRule('gone', 1, 200000), expectedGeneration: gen);
    await rules.save(rule('kept').copyWith(name: 'kept edited'), 1);
    await rules.delete('gone', 1);
    await approvals.autoSave(generation: gen);
    expect((await repo.config()).trusted.keys, ['kept']);
    expect(await repo.dropStaleTrust(expectedGeneration: gen), 0);
  });
}
