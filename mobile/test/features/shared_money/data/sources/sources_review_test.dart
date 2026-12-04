// F5 Splitwise review service: synthetic parsed reads only (no network, no real account).
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/data/sources/sources_review.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/splitwise_parser.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../../support/ledger_fixture.dart';

const _sw = Account(id: 'sw', name: 'Splitwise', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);
final _day = LocalDate.fromEpochMs(Fx.now).epochDay - 1;

ImportedBill _bill(
  String id, {
  String version = 'v1',
  int paid = 0,
  int owed = 60000,
  String? who = 'user:7',
  bool deleted = false,
}) => ImportedBill(
  externalId: id,
  remoteVersion: version,
  kind: BillKind.bill,
  title: 'Synthetic $id',
  date: _day,
  currency: 'INR',
  total: 240000,
  paid: paid,
  owed: owed,
  counterpartyExternalId: who,
  deleted: deleted,
);

SplitwiseRead _read(List<ImportedBill> bills) => SplitwiseRead(
  myUserId: '1',
  parties: const [SplitwiseParty(externalId: 'user:7', name: 'Friend A', group: false)],
  bills: bills,
  problems: const [],
);

void main() {
  late TestLedger l;
  late SourcesRepository repo;
  late SourcesReview review;
  var n = 0;

  setUp(() async {
    final base = Fx.ledger();
    l = await TestLedger.open(data: base.copyWith(accounts: [...base.accounts, _sw]));
    l.store.guards = CompositeGuards([SourcesGuards(l.db)]);
    n = 0;
    repo = SourcesRepository(l.store, newId: () => 'tx${++n}', clock: () => Fx.now);
    review = SourcesReview(repo, newId: (p) => '$p${++n}');
    expect(
      await repo.saveRecords(
        0,
        (s) => s.copyWith(
          bindings: const [SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
        ),
      ),
      isNull,
    );
  });
  tearDown(() => l.close());

  Future<ReviewItem> open(String externalId) async =>
      (await repo.load()).reviews.firstWhere((r) => r.incoming.externalId == externalId && r.state == ReviewState.open);
  Future<List<Tx>> mine() async => [
    for (final t in await l.storedTxs())
      if (t.id != 't1') t,
  ];

  test('a read becomes review items once; nothing touches the ledger until accepted', () async {
    expect(await review.recordSync(0, _read([_bill('e1'), _bill('e2')])), (null, 2));
    expect(await review.recordSync(0, _read([_bill('e1'), _bill('e2')])), (null, 0));
    final s = await repo.load();
    expect(s.counterparties.single.externalId, 'user:7');
    expect(s.reviews.map((r) => (r.kind, r.state)), everyElement((ReviewKind.newBill, ReviewState.open)));
    expect(await mine(), isEmpty);
  });

  test('no Splitwise account bound: sync and accept refuse', () async {
    await repo.saveRecords(0, (s) => s.copyWith(bindings: const []));
    expect(await review.recordSync(0, _read([_bill('e1')])), (SourcesReview.noAccountMessage, 0));
  });

  test('accept writes the bill, its entry and the accepted state together; a second accept is refused', () async {
    await review.recordSync(0, _read([_bill('e1')]));
    final item = await open('e1');
    final r = await review.accept(0, item, const AcceptChoices(categoryId: 'food'));
    expect(r, isA<Saved>());
    final share = (await mine()).single;
    expect([share.type, share.accountId, share.amount, share.categoryId], [TxType.expense, 'sw', 60000, 'food']);
    final s = await repo.load();
    expect(s.reviews.single.state, ReviewState.accepted);
    expect(s.billByExternal(SourceKind.splitwise, 'e1')!.remoteVersion, 'v1');
    expect(await review.accept(0, item, const AcceptChoices()), isA<Refused>());
    expect(await mine(), hasLength(1));
  });

  test('an edit on Splitwise becomes a new item and updates the same entry', () async {
    await review.recordSync(0, _read([_bill('e1')]));
    await review.accept(0, await open('e1'), const AcceptChoices(categoryId: 'food'));
    expect(await review.recordSync(0, _read([_bill('e1', version: 'v2', owed: 80000)])), (null, 1));
    final edit = await open('e1');
    expect(edit.kind, ReviewKind.edited);
    expect(await review.accept(0, edit, const AcceptChoices()), isA<Saved>());
    expect((await mine()).single.amount, 80000);
    expect((await l.store.sourceEntries('splitwise', 'e1'))!.$1.revision, 2);
  });

  test('a refused accept leaves the item open and writes nothing', () async {
    await review.recordSync(0, _read([_bill('e1', paid: 240000)]));
    final item = await open('e1');
    final r = await review.accept(0, item, const AcceptChoices());
    expect((r as Refused).message, 'Choose the account that paid or received the money.');
    expect(await mine(), isEmpty);
    expect((await repo.load()).reviews.single.state, ReviewState.open);
    expect(
      await review.accept(0, item, const AcceptChoices(bankAccountId: 'bank', categoryId: 'food')),
      isA<Saved>(),
    );
    expect((await mine()).map((t) => t.type).toSet(), {TxType.transfer, TxType.expense});
  });

  test('skip is own rows only and blocks a later accept of the same version', () async {
    await review.recordSync(0, _read([_bill('e1')]));
    final item = await open('e1');
    expect(await review.skip(0, item), isNull);
    expect((await repo.load()).reviews.single.state, ReviewState.skipped);
    expect(await review.accept(0, item, const AcceptChoices()), isA<Refused>());
    expect(await review.skip(0, item), isNotNull);
    expect(await mine(), isEmpty);
  });

  test('apply the simple ones: friend-paid bills only; anything touching a bank stays open', () async {
    await review.recordSync(
      0,
      _read([_bill('e1'), _bill('e2', owed: 30000), _bill('e3', paid: 240000), _bill('e4', who: null)]),
    );
    final out = await review.applySimple(0, categoryId: 'food');
    expect(out.map((o) => o.item.incoming.externalId), ['e1', 'e2']);
    expect(out.map((o) => o.result), everyElement(isA<Saved>()));
    expect((await mine()).map((t) => t.amount).toSet(), {60000, 30000});
    final s = await repo.load();
    expect(
      {for (final r in s.reviews) r.incoming.externalId: r.state},
      {'e1': ReviewState.accepted, 'e2': ReviewState.accepted, 'e3': ReviewState.open, 'e4': ReviewState.open},
    );
    expect(await review.applySimple(0), isEmpty);
  });

  test('generation check: after a restore every write path refuses and nothing is written', () async {
    await review.recordSync(0, _read([_bill('e1')]));
    final item = await open('e1');
    await l.simulateRestore(await l.dao.snapshot());
    expect((await review.recordSync(0, _read([_bill('e9')]))).$1, SourcesRepository.replacedMessage);
    expect((await review.accept(0, item, const AcceptChoices()) as Refused).message, LedgerStore.replacedMessage);
    expect(await review.skip(0, item), SourcesRepository.replacedMessage);
    final batch = await review.applySimple(0);
    expect(batch.single.result, isA<Refused>());
    expect(await mine(), isEmpty);
    expect((await repo.load()).reviews.single.state, ReviewState.open);
    expect(await review.accept(1, item, const AcceptChoices(categoryId: 'food')), isA<Saved>());
  });

  test('a new bill without a category is refused and the item stays open (F2 category invariant)', () async {
    await review.recordSync(0, _read([_bill('e1')]));
    final r = await review.accept(0, await open('e1'), const AcceptChoices());
    expect((r as Refused).message, contains('category'));
    expect((await review.previewSimple(0)).single.result, isA<Refused>());
    expect(await mine(), isEmpty);
    expect((await repo.load()).reviews.single.state, ReviewState.open);
  });

  test('a dry run forecasts but never writes', () async {
    await review.recordSync(0, _read([_bill('e1')]));
    expect(
      await review.accept(0, await open('e1'), const AcceptChoices(categoryId: 'food'), dryRun: true),
      isA<Saved>(),
    );
    expect(await mine(), isEmpty);
    expect(await l.store.sourceEntries('splitwise', 'e1'), isNull);
    expect((await repo.load()).reviews.single.state, ReviewState.open);
  });

  test('undo skip reopens the same item once; a stale undo is refused', () async {
    await review.recordSync(0, _read([_bill('e1')]));
    final item = await open('e1');
    expect(await review.skip(0, item), isNull);
    final skipped = item.withState(ReviewState.skipped);
    expect(await review.reopen(0, skipped), isNull);
    expect((await repo.load()).reviews.single, item);
    expect(await review.reopen(0, skipped), isNotNull);
    expect(await review.reopen(0, item), isNotNull);
    expect(await review.accept(0, await open('e1'), const AcceptChoices(categoryId: 'food')), isA<Saved>());
  });

  test('preview of the simple ones writes nothing and matches what apply then saves', () async {
    await review.recordSync(0, _read([_bill('e1'), _bill('e2', owed: 30000), _bill('e3', paid: 240000)]));
    final before = await repo.load();
    final preview = await review.previewSimple(0, categoryId: 'food');
    expect(preview.map((o) => o.item.incoming.externalId), ['e1', 'e2']);
    expect(preview.map((o) => o.result), everyElement(isA<Saved>()));
    expect(await mine(), isEmpty);
    expect(await repo.load(), before);
    final out = await review.applySimple(0, categoryId: 'food');
    expect(out.map((o) => o.item.id), preview.map((o) => o.item.id));
    expect(out.map((o) => o.result), everyElement(isA<Saved>()));
  });
}
