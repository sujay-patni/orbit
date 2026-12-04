// F5 D5 tags on older entries and D6 private month: synthetic ledger only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/data/sources/sources_review.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_codec.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/splitwise_parser.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../../support/ledger_fixture.dart';

const _sw = Account(id: 'sw', name: 'Splitwise', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);
const _friend = Counterparty(id: 'p7', name: 'Friend A', externalId: 'user:7');
const _gone = Counterparty(id: 'p8', name: 'Old', externalId: 'user:8', archived: true);
final _day = LocalDate.fromEpochMs(Fx.now).epochDay - 1;

void main() {
  late TestLedger l;
  late SourcesRepository repo;
  var n = 0;
  final txs = [
    Fx.tx('t1'),
    Fx.tx('old1', amount: 50000, account: 'sw'), // typed expense on Splitwise: -500
    Fx.tx('old2', type: TxType.transfer, amount: 20000, account: 'bank', to: 'sw', category: null), // +200
    Fx.tx('cashx', amount: 999, account: 'cash'),
  ];

  setUp(() async {
    final base = Fx.ledger(txs: txs);
    l = await TestLedger.open(data: base.copyWith(accounts: [...base.accounts, _sw]));
    l.store.guards = CompositeGuards([SourcesGuards(l.db)]);
    n = 0;
    repo = SourcesRepository(l.store, newId: () => 'tx${++n}', clock: () => Fx.now);
    await repo.saveRecords(
      0,
      (s) => s.copyWith(
        bindings: const [SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
        counterparties: const [_friend, _gone],
      ),
    );
  });
  tearDown(() => l.close());

  Future<String> token() async => sourcesUiToken(await repo.load());
  Future<OrbitData> ledger() => l.dao.snapshot();

  test('a tag survives the codec; unknown tag fields are refused', () {
    const s = SourcesSnapshot(
      counterparties: [_friend],
      tags: [EntryTag(txId: 'old1', counterpartyId: 'p7')],
    );
    expect(SourcesCodec.decode(SourcesCodec.encode(s)), s);
    final rows = SourcesCodec.encode(s);
    rows['tag:old1'] = '{"kind":"tag","id":"old1","counterpartyId":"p7","amount":5}';
    expect(() => SourcesCodec.decode(rows), throwsFormatException);
  });

  test('tagging moves an entry from Unassigned to the person; ledger untouched; untag moves it back', () async {
    final before = await l.storedTxs();
    expect(await SourcesUiActions.tag(l.store, 0, await token(), 'old1', 'p7'), isNull);
    expect(await SourcesUiActions.tag(l.store, 0, await token(), 'old2', 'p7'), isNull);
    final s = await repo.load();
    final data = await ledger();
    expect(SourcesEngine.balances(s, ledger: data).single.amount, -30000);
    final r = SourcesEngine.reconcile(s, SourceKind.splitwise, -30000, ledger: data);
    expect((r.assigned, r.unassigned), (-30000, 0));
    expect(await l.storedTxs(), before);
    expect(await SourcesUiActions.tag(l.store, 0, await token(), 'old1', null), isNull);
    expect(SourcesEngine.balances(await repo.load(), ledger: data).single.amount, 20000);
  });

  test('tags on trashed, missing, off-account or later-linked entries are ignored, never invalid', () async {
    await SourcesUiActions.tag(l.store, 0, await token(), 'old1', 'p7');
    final s = await repo.load();
    final data = await ledger();
    expect(SourcesEngine.balances(s, ledger: data, ignore: {'old1'}), isEmpty);
    expect(
      SourcesEngine.balances(
        s,
        ledger: data.copyWith(
          txs: [
            for (final t in data.txs)
              if (t.id != 'old1') t,
          ],
        ),
      ),
      isEmpty,
    );
    final moved = data.copyWith(txs: [for (final t in data.txs) t.id == 'old1' ? t.copyWith(accountId: 'cash') : t]);
    expect(SourcesEngine.balances(s, ledger: moved), isEmpty);
    final linked = s.copyWith(
      roles: const [RoleLink(txId: 'old1', billId: 'b', role: EntryRole.ownShare)],
    );
    expect(SourcesEngine.liveTags(linked, data), isEmpty);
    expect(SourcesEngine.unassignedEntries(s, data, SourceKind.splitwise).map((t) => t.id).toSet(), {'old1', 'old2'});
  });

  test('tag refusals: archived person, stale form, unknown person in stored tags; a retry is a no-op', () async {
    final t = await token();
    expect(await SourcesUiActions.tag(l.store, 0, t, 'old1', 'p8'), isNotNull);
    expect(await SourcesUiActions.tag(l.store, 0, t, 'old1', 'p7'), isNull);
    expect(await SourcesUiActions.tag(l.store, 0, t, 'old1', 'p7'), isNull);
    expect(await SourcesUiActions.tag(l.store, 0, t, 'old2', 'p7'), SourcesUiActions.changed);
    expect(
      () => SourcesEngine.validate(
        (const SourcesSnapshot()).copyWith(
          counterparties: const [_friend],
          tags: const [EntryTag(txId: 'x', counterpartyId: 'nobody')],
        ),
        Fx.ledger(),
      ),
      throwsA(isA<RuleViolation>()),
    );
  });

  test('private month moves only the own-share date; the bill keeps its date; clearing moves it back', () async {
    final review = SourcesReview(repo, newId: (p) => '$p${++n}');
    await review.recordSync(
      0,
      SplitwiseRead(
        myUserId: '1',
        parties: const [],
        bills: [
          ImportedBill(
            externalId: 'e1',
            remoteVersion: 'v1',
            kind: BillKind.bill,
            title: 'Late trip',
            date: _day,
            currency: 'INR',
            total: 240000,
            paid: 0,
            owed: 60000,
            counterpartyExternalId: 'user:7',
          ),
        ],
        problems: const [],
      ),
    );
    final item = (await repo.load()).reviews.single;
    expect(await review.accept(0, item, const AcceptChoices(categoryId: 'food')), isA<Saved>());
    var bill = (await repo.load()).bills.single;
    final share = (await repo.load()).roles.single.txId;
    final d = LocalDate.ofEpochDay(_day), m = d.year * 12 + d.month;
    final first = LocalDate(m ~/ 12, m % 12 + 1, 1).epochDay;
    expect(await SourcesUiActions.privateMonth(l.store, 0, bill, first), isA<Saved>());
    bill = (await repo.load()).bills.single;
    expect((bill.date, bill.privateDate), (_day, first));
    var tx = (await l.storedTxs()).firstWhere((t) => t.id == share);
    expect(LocalDate.fromEpochMs(tx.date).epochDay, first);
    final stale = bill.copyWith(revision: bill.revision - 1);
    expect(await SourcesUiActions.privateMonth(l.store, 0, stale, _day), isNot(isA<Saved>()));
    expect(await SourcesUiActions.privateMonth(l.store, 0, bill, _day), isA<Saved>());
    bill = (await repo.load()).bills.single;
    expect(bill.privateDate, isNull);
    tx = (await l.storedTxs()).firstWhere((t) => t.id == share);
    expect(LocalDate.fromEpochMs(tx.date).epochDay, _day);
  });
}
