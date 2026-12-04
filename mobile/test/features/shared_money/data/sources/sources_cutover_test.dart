// F5 D4 cutover + matching: synthetic ledger and parsed reads only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/data/sources/sources_review.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_sync.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/splitwise_parser.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../../support/ledger_fixture.dart';

const _sw = Account(id: 'sw', name: 'Splitwise', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);
final _day = LocalDate.fromEpochMs(Fx.now).epochDay - 1;

ImportedBill _bill(String id, {int day = 0, int paid = 0, int owed = 60000}) => ImportedBill(
  externalId: id,
  remoteVersion: 'v1',
  kind: BillKind.bill,
  title: 'Synthetic $id',
  date: _day + day,
  currency: 'INR',
  total: 240000,
  paid: paid,
  owed: owed,
  counterpartyExternalId: 'user:7',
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
  // Typed by hand before Orbit read Splitwise: own share 600 on the Splitwise account, bank → Splitwise 2,400.
  final typed = [
    Fx.tx('t1'),
    Fx.tx('share', amount: 60000, account: 'sw'),
    Fx.tx('pay', type: TxType.transfer, amount: 240000, account: 'bank', to: 'sw', category: null, updatedAt: 5),
    Fx.tx('other', amount: 60000, account: 'cash'),
  ];

  setUp(() async {
    final base = Fx.ledger(txs: typed);
    l = await TestLedger.open(data: base.copyWith(accounts: [...base.accounts, _sw]));
    l.store.guards = CompositeGuards([SourcesGuards(l.db)]);
    n = 0;
    repo = SourcesRepository(l.store, newId: () => 'tx${++n}', clock: () => Fx.now);
    review = SourcesReview(repo, newId: (p) => '$p${++n}');
    await repo.saveRecords(
      0,
      (s) => s.copyWith(
        bindings: const [SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
      ),
    );
  });
  tearDown(() => l.close());

  Future<ReviewItem> open(String id) async =>
      (await repo.load()).reviews.firstWhere((r) => r.incoming.externalId == id && r.state == ReviewState.open);
  Map<String, ReviewKind> kinds(SourcesSnapshot s) => {for (final r in s.reviews) r.incoming.externalId: r.kind};

  test('setting and removing the start date re-sorts open items only', () async {
    await review.recordSync(0, _read([_bill('old', day: -10), _bill('new'), _bill('done', day: -10)]));
    expect(await review.accept(0, await open('done'), const AcceptChoices(categoryId: 'food')), isA<Saved>());
    expect(await review.setCutover(0, _day - 5), isNull);
    var s = await repo.load();
    expect(kinds(s), {'old': ReviewKind.beforeCutover, 'new': ReviewKind.newBill, 'done': ReviewKind.newBill});
    expect(s.cutovers.single.date, _day - 5);
    expect(await review.setCutover(0, null), isNull);
    s = await repo.load();
    expect(kinds(s)['old'], ReviewKind.newBill);
    expect(s.cutovers, isEmpty);
  });

  test('a new sync after the start date marks older bills for matching', () async {
    await review.setCutover(0, _day - 5);
    await review.recordSync(0, _read([_bill('old', day: -10), _bill('new')]));
    expect(kinds(await repo.load()), {'old': ReviewKind.beforeCutover, 'new': ReviewKind.newBill});
  });

  test('candidates: same amount, near date, on the Splitwise account side, unlinked', () async {
    final s = await repo.load();
    final txs = await l.storedTxs();
    final b = _bill('x', paid: 240000);
    expect(SourcesEngine.matchCandidates(s, txs, b, EntryRole.ownShare, accountCurrency: 'INR').map((t) => t.id), [
      'share',
    ]);
    expect(SourcesEngine.matchCandidates(s, txs, b, EntryRole.paidTransfer, accountCurrency: 'INR').map((t) => t.id), [
      'pay',
    ]);
    expect(
      SourcesEngine.matchCandidates(s, txs, _bill('far', day: 30), EntryRole.ownShare, accountCurrency: 'INR'),
      isEmpty,
    );
    expect(SourcesEngine.matchCandidates(s, txs, b, EntryRole.ownShare, accountCurrency: 'USD'), isEmpty);
  });

  test(
    'a before-cutover bill is only matched: no new entries, typed entries linked, refused without a match',
    () async {
      await review.setCutover(0, _day + 1);
      await review.recordSync(0, _read([_bill('old', paid: 240000)]));
      final item = await open('old');
      expect(item.kind, ReviewKind.beforeCutover);
      expect(await review.accept(0, item, const AcceptChoices()), isA<Refused>());
      final before = await l.storedTxs();
      final r = await review.accept(
        0,
        item,
        const AcceptChoices(
          bankAccountId: 'bank',
          categoryId: 'food',
          adopt: {EntryRole.ownShare: 'share', EntryRole.paidTransfer: 'pay'},
        ),
        expectedUpdatedAt: const {'pay': 5, 'share': 1},
      );
      expect(r, isA<Saved>());
      final after = await l.storedTxs();
      expect(after.map((t) => t.id).toSet(), before.map((t) => t.id).toSet());
      expect(after.firstWhere((t) => t.id == 'share').amount, 60000);
      final s = await repo.load();
      expect(s.linkedTxIds, {'share', 'pay'});
      expect(s.reviews.single.state, ReviewState.accepted);
    },
  );

  test('a stale typed entry refuses the match and writes nothing', () async {
    await review.setCutover(0, _day + 1);
    await review.recordSync(0, _read([_bill('old', paid: 240000)]));
    final r = await review.accept(
      0,
      await open('old'),
      const AcceptChoices(bankAccountId: 'bank', adopt: {EntryRole.ownShare: 'share', EntryRole.paidTransfer: 'pay'}),
      expectedUpdatedAt: const {'pay': 4, 'share': 1},
    );
    expect(r, isNot(isA<Saved>()));
    expect((await repo.load()).linkedTxIds, isEmpty);
  });

  test('Splitwise says: friends balances in the account currency, exact or nothing', () {
    Map<String, dynamic> friends(List<List<String>> b) => {
      'friends': [
        for (final x in b)
          {
            'id': 7,
            'balance': [
              {'currency_code': x[0], 'amount': x[1]},
            ],
          },
      ],
    };
    expect(
      splitwiseFriendsBalance(
        friends([
          ['INR', '-600.0'],
          ['INR', '250.50'],
          ['USD', '10'],
        ]),
        'INR',
      ),
      -34950,
    );
    expect(
      splitwiseFriendsBalance(
        friends([
          ['INR', '1.234'],
        ]),
        'INR',
      ),
      isNull,
    );
    expect(splitwiseFriendsBalance(const {'friends': <Object?>[]}, 'INR'), 0);
  });
}
