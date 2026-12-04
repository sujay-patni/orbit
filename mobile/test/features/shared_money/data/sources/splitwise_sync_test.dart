// F5 D1 Sync now: fake transport, fake cipher, in-memory settings; synthetic ledger only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_client.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_sync.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../../support/ledger_fixture.dart';
import '../../splitwise_fake.dart';

const _sw = Account(id: 'sw', name: 'Splitwise', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);

void main() {
  late TestLedger l;
  late SourcesRepository repo;
  late FakeSplitwise fake;
  late MemoryKeyValueStore prefs;
  late SplitwiseSync sync;

  setUp(() async {
    final base = Fx.ledger();
    l = await TestLedger.open(data: base.copyWith(accounts: [...base.accounts, _sw]));
    l.store.guards = CompositeGuards([SourcesGuards(l.db)]);
    repo = SourcesRepository(l.store);
    fake = FakeSplitwise(
      expenses: [
        fakeExpense('11'),
        fakeExpense('12', updated: '2026-11-11T08:00:00Z', owed: '300.00'),
      ],
    );
    prefs = MemoryKeyValueStore();
    sync = SplitwiseSync(keys: SplitwiseKeyStore(prefs, FakeCipher()), client: SplitwiseClient(fake));
    await repo.saveRecords(
      0,
      (s) => s.copyWith(
        bindings: const [SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
      ),
    );
  });
  tearDown(() => l.close());

  Future<List<Tx>> mine() async => [
    for (final t in await l.storedTxs())
      if (t.id != 't1') t,
  ];

  test('the key is stored only as ciphertext and can be replaced or removed', () async {
    await sync.keys.save(fakeKey);
    expect(prefs.values.values.whereType<String>().any((v) => v.contains(fakeKey)), isFalse);
    expect(await sync.keys.load(), fakeKey);
    await sync.keys.clear();
    expect(await sync.keys.hasKey(), isFalse);
  });

  test('no key: nothing fetched; an unreadable key asks to save it again', () async {
    expect((await sync.syncNow(l.store, 0)).message, SplitwiseSync.noKey);
    prefs.values['key'] = 'AAAA';
    expect((await sync.syncNow(l.store, 0)).message, SplitwiseSync.keyUnreadable);
    expect(fake.calls, isEmpty);
  });

  test('sync records review items only; the second sync uses the cursor and adds nothing', () async {
    await sync.keys.save(fakeKey);
    final first = await sync.syncNow(l.store, 0);
    expect((first.ok, first.added), (true, 2));
    expect((await repo.load()).reviews.map((r) => r.incoming.externalId), unorderedEquals(['11', '12']));
    expect(await mine(), isEmpty, reason: 'nothing reaches the ledger without accept');
    expect(fake.expenseCalls.single.queryParameters.containsKey('updated_after'), isFalse);
    final again = await sync.syncNow(l.store, 0);
    expect((again.ok, again.added), (true, 0));
    expect(fake.expenseCalls.last.queryParameters['updated_after'], '2026-11-11T08:00:00Z');
  });

  test('an edit on Splitwise after the cursor replaces the still-open older version', () async {
    await sync.keys.save(fakeKey);
    await sync.syncNow(l.store, 0);
    fake.expenses = [...fake.expenses, fakeExpense('11', updated: '2026-11-12T08:00:00Z', owed: '800.00')];
    final r = await sync.syncNow(l.store, 0);
    expect(r.added, 1);
    expect(
      (await repo.load()).reviews.where((x) => x.incoming.externalId == '11').map((x) => x.incoming.remoteVersion),
      ['2026-11-12T08:00:00Z'],
    );
  });

  test('restored data (different review history) ignores the cursor and compares everything again', () async {
    await sync.keys.save(fakeKey);
    await sync.syncNow(l.store, 0);
    await repo.saveRecords(0, (s) => s.copyWith(reviews: const []));
    final r = await sync.syncNow(l.store, 0);
    expect(fake.expenseCalls.last.queryParameters.containsKey('updated_after'), isFalse);
    expect(r.added, 2);
  });

  test('a refused key or a stale dataset writes nothing and keeps the cursor', () async {
    await sync.keys.save(fakeKey);
    fake.status = 401;
    expect((await sync.syncNow(l.store, 0)).message, SplitwiseFetchError.keyRefused.message);
    fake.status = 200;
    expect((await sync.syncNow(l.store, 99)).ok, isFalse);
    expect((await repo.load()).reviews, isEmpty);
    expect(await sync.keys.cursor(splitwiseHistoryFingerprint(await repo.load())), isNull);
  });

  test('an unreadable expense is reported and the cursor does not move past it', () async {
    await sync.keys.save(fakeKey);
    fake.expenses = [
      fakeExpense('11'),
      {...fakeExpense('13', updated: '2026-11-12T08:00:00Z'), 'cost': '1.234'},
    ];
    final r = await sync.syncNow(l.store, 0);
    expect((r.added, r.problems), (1, 1));
    await sync.syncNow(l.store, 0);
    expect(fake.expenseCalls.last.queryParameters.containsKey('updated_after'), isFalse);
  });

  test('without a Splitwise account sync refuses before fetching', () async {
    await repo.saveRecords(0, (s) => s.copyWith(bindings: const []));
    await sync.keys.save(fakeKey);
    expect((await sync.syncNow(l.store, 0)).ok, isFalse);
    expect(fake.calls, isEmpty);
  });

  test('sync keeps the Splitwise own total for the balance check; a new key forgets it', () async {
    await sync.keys.save(fakeKey);
    expect(await sync.keys.remoteBalance('INR'), isNull);
    await sync.syncNow(l.store, 0);
    expect(await sync.keys.remoteBalance('INR'), -60000);
    expect(await sync.keys.remoteBalance('USD'), isNull);
    await sync.keys.save('another-synthetic-key');
    expect(await sync.keys.remoteBalance('INR'), isNull);
  });
}
