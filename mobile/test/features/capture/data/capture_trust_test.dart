// Phase C: trusted auto-save (D3, ruling 34) and "Use this next time", through the real store. Synthetic SMS only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_learning.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_proposer.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/rules/data/rule_store.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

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
const _big = 'Sent Rs.2500.00 From HDFC Bank A/C *5678 To CAFE AROMA On 01/01/26 Ref 612345678904';
// Unmapped account: a warning, never saved automatically.
const _unknown = 'Sent Rs.75.00 From HDFC Bank A/C *9999 To CAFE AROMA On 01/01/26 Ref 612345678903';

const _cafe = CategorisationRule(
  id: 'cafe',
  name: 'Cafe',
  conditions: RuleConditions(type: 'expense', text: 'cafe aroma', textField: RuleTextField.merchant, source: 'capture'),
  actions: RuleActions(categoryId: 'food'),
);

void main() {
  late TestLedger l;
  late CaptureRepository repo;
  late CaptureApprovals approvals;
  late RuleStore rules;
  late int gen;
  var n = 0;

  setUp(() async {
    l = await TestLedger.open();
    gen = l.runtime.datasetGeneration.value;
    repo = CaptureRepository(l.db, l.runtime.boundary, l.runtime.datasetGeneration, clock: () => _t);
    approvals = CaptureApprovals(l.store, repo, clock: () => _t, ids: () => 'cap${n++}');
    rules = RuleStore(l.runtime, expectedDatasetGeneration: gen);
    await repo.saveSettings(const CaptureSettings(enabled: true), expectedGeneration: gen);
    await repo.intake([
      _sms(_lunch, 's1'),
      _sms(_books, 's2'),
      _sms(_unknown, 's3'),
      _sms(_big, 's4'),
    ], expectedGeneration: gen);
    await repo.mapAccount(_bank, 'cash', expectedGeneration: gen);
    await rules.save(_cafe, null);
  });
  tearDown(() => l.close());

  Future<CaptureItem> item(String ref) async => (await repo.openItems()).firstWhere((i) => i.payment.reference == ref);
  // The fixture ledger starts with one seed entry, t1.
  Future<List<String>> txIds() async => [
    for (final t in await l.storedTxs())
      if (t.id != 't1') t.id,
  ];
  Future<void> trust({int revision = 1, int cap = 200000}) =>
      repo.trust(TrustedRule('cafe', revision, cap), expectedGeneration: gen);

  test('off by default: a matching rule alone saves nothing', () async {
    expect((await repo.config()).trusted, isEmpty);
    expect((await approvals.autoSave(generation: gen)).outcomes, isEmpty);
    expect(await txIds(), isEmpty);
  });

  test('a trusted rule saves only eligible items, under capture/<payment key>/1, once', () async {
    final lunch = await item('612345678901');
    await trust();
    final run = await approvals.autoSave(generation: gen);
    expect(run.approved.map((o) => o.itemId), [lunch.id]);
    final saved = (await l.storedTxs()).singleWhere((t) => t.id != 't1');
    expect((saved.type, saved.accountId, saved.amount, saved.categoryId), (TxType.expense, 'cash', 32000, 'food'));
    final (record, states) = (await l.store.sourceEntries('capture', lunch.paymentKey))!;
    expect(record.revision, 1);
    expect(states, [(saved.id, SourceEntryState.active)]);
    expect((await repo.item(lunch.id))!.state, ItemState.autoSaved);
    expect([for (final i in await repo.autoSavedSince(0)) i.id], [lunch.id]);
    // No rule (BOOK HUT), unmapped account, over the ₹2,000 cap: all still open for review.
    expect(
      {for (final i in await repo.openItems()) i.payment.reference},
      {'612345678902', '612345678903', '612345678904'},
    );
    // A second pass writes nothing.
    expect((await approvals.autoSave(generation: gen)).outcomes, isEmpty);
    expect(await txIds(), [saved.id]);
  });

  test('a due repeat defers trusted auto-save until the original occurrence posts', () async {
    final lunch = await item('612345678901');
    await trust();
    await l.dao.upsertRecurring(
      const Recurring(
        id: 'cafe-repeat',
        type: TxType.expense,
        accountId: 'cash',
        amount: 32000,
        categoryId: 'food',
        note: 'Cafe Aroma',
        frequency: 'monthly',
        nextDate: _t,
      ),
    );

    await approvals.autoSave(generation: gen);
    expect(await txIds(), isEmpty);
    expect((await repo.item(lunch.id))!.state, ItemState.open);

    await l.dao.generateDueRecurring(_t, _t);
    final generated = (await l.storedTxs()).singleWhere((t) => t.recurringId == 'cafe-repeat');
    expect((await approvals.autoSave(generation: gen)).entryIds, isEmpty);
    expect(await txIds(), [generated.id]);
    expect(await repo.entriesLinkedTo(lunch), {generated.id});
    expect((await repo.item(lunch.id))!.state, ItemState.saved);
  });

  test('Features Off preserves a trusted item and its rule until Capture is back On', () async {
    final lunch = await item('612345678901');
    await trust();
    final config = await repo.config();
    await l.store.updateSettings(l.runtime.settings.value.copyWith(modules: 'capture:off'));
    expect((await approvals.autoSave(generation: gen)).outcomes, isEmpty);
    expect(await txIds(), isEmpty);
    expect((await repo.item(lunch.id))!.state, ItemState.open);
    expect((await repo.config()).trusted, config.trusted);

    await l.store.updateSettings(l.runtime.settings.value.copyWith(modules: 'capture:on'));
    expect((await approvals.autoSave(generation: gen)).approved.single.itemId, lunch.id);
    expect(await txIds(), hasLength(1));
  });

  test('trusted save rechecks Capture after eligibility but before writing to the ledger', () async {
    final lunch = await item('612345678901');
    await trust();
    final racing = CaptureApprovals(
      l.store,
      repo,
      clock: () => _t,
      ids: () {
        l.runtime.settings.value = l.runtime.settings.value.copyWith(modules: 'capture:off');
        return 'racing-trusted-payment';
      },
    );
    expect((await racing.autoSave(generation: gen)).refused.single.itemId, lunch.id);
    expect(await l.store.sourceEntries('capture', lunch.paymentKey), isNull);
    expect(await txIds(), isEmpty);
    expect((await repo.item(lunch.id))!.state, ItemState.open);
  });

  test('the per-rule cap and the settings cap both limit; the smaller wins', () async {
    await trust(cap: 30000);
    expect((await approvals.autoSave(generation: gen)).approved, isEmpty);
    await repo.saveSettings(const CaptureSettings(enabled: true, autoSaveCap: 30000), expectedGeneration: gen);
    await trust(cap: 500000);
    expect((await approvals.autoSave(generation: gen)).approved, isEmpty);
    expect(await txIds(), isEmpty);
  });

  test('editing the rule switches trust off; trusting a stale revision is refused', () async {
    await trust();
    await rules.save(_cafe.copyWith(name: 'Cafe edited'), 1);
    expect((await approvals.autoSave(generation: gen)).outcomes, isEmpty);
    expect(await txIds(), isEmpty);
    await expectLater(trust(revision: 1), throwsStateError);
    await trust(revision: 2);
    expect((await approvals.autoSave(generation: gen)).approved, hasLength(1));
  });

  test('capture switched off: nothing is saved even with trust', () async {
    await trust();
    await repo.saveSettings(const CaptureSettings(), expectedGeneration: gen);
    expect((await approvals.autoSave(generation: gen)).outcomes, isEmpty);
  });

  test('untrust removes the switch', () async {
    await trust();
    await repo.untrust('cafe', expectedGeneration: gen);
    expect((await repo.config()).trusted, isEmpty);
    expect((await approvals.autoSave(generation: gen)).outcomes, isEmpty);
  });

  test('a typed entry with the same amount and day is never saved automatically', () async {
    await l.store.atomic(gen, (w) async {
      await w.save(
        const SingleEntry(
          Tx(
            id: 'typed',
            type: TxType.expense,
            date: _t,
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
    await trust();
    expect((await approvals.autoSave(generation: gen)).approved, isEmpty);
    expect(await txIds(), ['typed']);
  });

  test('Undo moves the entry to the bin; the item stays saved and is not saved again', () async {
    final lunch = await item('612345678901');
    await trust();
    await approvals.autoSave(generation: gen);
    final saved = await repo.item(lunch.id);
    final ids = await approvals.activeEntries(saved!);
    expect(ids, hasLength(1));
    expect(await approvals.undo(ids, generation: gen), isA<Saved>());
    expect(await approvals.activeEntries(saved), isEmpty);
    expect((await repo.item(lunch.id))!.state, ItemState.autoSaved);
    expect((await approvals.autoSave(generation: gen)).outcomes, isEmpty);
  });

  test('a dataset generation change refuses without writing', () async {
    await trust();
    final run = await approvals.autoSave(generation: gen + 1);
    expect(run.approved, isEmpty);
    expect(await txIds(), isEmpty);
  });

  test('only rules with a capture source are listed for trust', () async {
    await rules.save(
      const CategorisationRule(
        id: 'manual',
        name: 'Typed only',
        conditions: RuleConditions(type: 'expense', text: 'rent'),
        actions: RuleActions(categoryId: 'food'),
      ),
      null,
    );
    expect([for (final r in await repo.captureRules()) r.id], ['cafe']);
  });

  group('"Use this next time"', () {
    setUp(() => rules.delete('cafe', 1));

    Tx tx(String? category, {String type = TxType.expense}) => Tx(
      id: 'x',
      type: type,
      date: _t,
      accountId: 'cash',
      amount: 45000,
      categoryId: category,
      createdAt: _t,
      updatedAt: _t,
    );

    test('offered when you chose a category Orbit did not propose; never for generic text or a matched rule', () async {
      final books = await item('612345678902');
      final learner = CaptureLearner(l.store, repo, rules);
      final before = await learner.proposal(books);
      expect(before.categoryId, isNull);
      final s = CaptureLearning.suggest(books, before, tx('food'))!;
      expect((s.merchant, s.type, s.categoryId), ('BOOK HUT', 'expense', 'food'));
      expect(s.source, startsWith('capture:'));
      expect(CaptureLearning.suggest(books, before, tx(null)), isNull);
      expect(CaptureLearning.suggest(books, before, tx('food', type: TxType.transfer)), isNull);
      expect(CaptureProposer.usableRuleText('UPI'), isFalse);
    });

    test('the rule name is unique', () {
      const s = LearnSuggestion(merchant: 'BOOK HUT', source: 'capture:hdfc', type: 'expense', categoryId: 'food');
      expect(CaptureLearning.rule(s, id: 'a', takenNames: ['Book hut', 'BOOK HUT (2)']).name, 'BOOK HUT (3)');
    });

    test('after Review saves a corrected entry: the offer creates a normal rule the next payment uses', () async {
      final books = await item('612345678902');
      final learner = CaptureLearner(l.store, repo, rules, ids: () => 'learned');
      final before = await learner.proposal(books);
      // What the editor's atomic save does (prefill onSaved): entry + capture source + item saved.
      await l.store.atomic(gen, (w) async {
        await w.save(
          SingleEntry(
            Tx(
              id: 'reviewed',
              type: TxType.expense,
              date: books.occurredAt,
              accountId: 'cash',
              amount: 45000,
              categoryId: 'food',
              note: 'BOOK HUT',
              createdAt: _t,
              updatedAt: _t,
            ),
          ),
        );
        await repo.markSavedInTransaction(books.id);
      }, source: CaptureApprovals.sourceFor(books));
      final offer = (await learner.afterReview(books, before))!;
      final rule = await learner.create(offer);
      expect((rule.id, rule.revision, rule.conditions.textField), ('learned', 1, RuleTextField.merchant));
      expect(rule.conditions.source, CaptureProposer.ruleSource(books.payment));
      expect((await repo.config()).trusted, isEmpty, reason: 'a learned rule is never trusted by itself');
      // A later identical-merchant payment now gets the category.
      final next = await learner.proposal(books.copyWith(state: ItemState.open));
      expect(next.categoryId, 'food');
      // Nothing offered when the item was not saved through Review.
      expect(await learner.afterReview(await item('612345678904'), before), isNull);
    });
  });
}
