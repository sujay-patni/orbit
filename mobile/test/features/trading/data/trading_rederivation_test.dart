import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/trading/data/trading_guard.dart';
import 'package:orbit/features/trading/data/trading_module.dart';
import 'package:orbit/features/trading/data/trading_records.dart';
import 'package:orbit/features/trading/data/trading_repository.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';
import 'trading_records_test.dart' as fx show setup, categories, fill, option;

class _RefuseNewCharges extends LedgerGuards {
  @override
  Future<String?> entryIssue(EntryWriteRequest request) async =>
      requestTransaction(request)?.amount == 999 ? 'Synthetic late refusal' : null;
}

const customProfit = Category(
  id: 'custom-profit',
  name: 'Saved profit label',
  type: TxType.income,
  parentId: null,
  sortOrder: 8,
  archived: false,
);

void main() {
  late TestLedger l;
  late TradingRepository repo;
  late TradingGuards guard;
  var ids = 0;
  setUp(() async {
    ids = 0;
    l = await TestLedger.open(data: Fx.ledger(categories: [...fx.categories, customProfit]));
    guard = TradingGuards(l.db);
    l.store.guards = CompositeGuards([guard]);
    repo = TradingRepository(l.store, newId: () => 'c2_${++ids}', clock: () => Fx.now);
  });
  tearDown(() => l.close());

  Future<AtomicResult> add(Fill fill) => repo.recordFill(0, fx.setup, fill);
  Future<TradingFillRecord> record(String id) async => (await repo.load()).fills[id]!;
  Future<Tx> tx(String id) async => (await l.storedTxs()).firstWhere((t) => t.id == id);
  Future<Tx?> result(String id) async {
    final leg = (await record(id)).resultTxId;
    return leg == null ? null : tx(leg);
  }

  Future<void> consistent() async {
    final s = await repo.load();
    TradingRecords.validate(s, await l.dao.snapshot());
    expect(
      TradingCodec.decodeRows({for (final r in s.records) r.key: TradingCodec.encode(r)}).fills.keys,
      s.fills.keys,
    );
    final backup = await TradingModule(l.db).backupRows();
    final incoming = TradingModule.fromBackup(backup['trading']!);
    expect(TradingModule.staticFindings(incoming, await l.dao.snapshot()), isEmpty);
    expect(TradingRecords.ownedTxIds(s), {
      for (final t in await l.storedTxs())
        if (t.id.startsWith('c2_')) t.id,
    });
  }

  Future<void> twoCloses() async {
    await add(fx.fill('open', Side.buy, '100', quantity: '2', day: 2));
    await add(fx.fill('close-a', Side.sell, '110', quantity: '1', day: 4));
    await add(fx.fill('close-b', Side.sell, '120', quantity: '1', day: 5));
  }

  test('earlier price edit re-derives every later close and keeps surviving IDs/createdAt', () async {
    await twoCloses();
    final a = (await result('close-a'))!, b = (await result('close-b'))!;
    final original = await record('open');
    expect(
      await repo.editFill(
        0,
        expected: original,
        fill: original.fill.copyWith(price: ExactDecimal.fromInt(105)),
      ),
      isA<Saved>(),
    );
    expect((await result('close-a'))!.amount, 500);
    expect((await result('close-b'))!.amount, 1500);
    expect([(await result('close-a'))!.id, (await result('close-b'))!.id], [a.id, b.id]);
    expect([(await result('close-a'))!.createdAt, (await result('close-b'))!.createdAt], [a.createdAt, b.createdAt]);
    expect((await result('close-a'))!.updatedAt, greaterThan(a.updatedAt));
    await consistent();
  });

  test('quantity and side edits replay the whole book rather than retaining old result legs', () async {
    await twoCloses();
    var old = await record('open');
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(quantity: ExactDecimal.fromInt(1)),
      ),
      isA<Saved>(),
    );
    expect((await result('close-a'))!.amount, 1000);
    expect(await result('close-b'), isNull);
    old = await record('open');
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: fx.fill(old.id, Side.sell, '100', quantity: '1'),
      ),
      isA<Saved>(),
    );
    expect(await result('close-a'), isNull);
    expect(await result('close-b'), isNull);
    expect((await repo.load()).matched(fx.setup.id).open.single.openQuantity, ExactDecimal.fromInt(3));
    await consistent();
  });

  test('backdated insert changes multiple closes, flips earlier shorts and exact ownership', () async {
    await twoCloses();
    final a = (await result('close-a'))!, b = (await result('close-b'))!;
    // One older short closes against part of open; the original second close now opens a short.
    expect(await add(fx.fill('older-short', Side.sell, '90', quantity: '1', day: 1, charges: 7)), isA<Saved>());
    expect((await result('open'))!.amount, 1000);
    expect((await result('open'))!.type, TxType.expense);
    expect((await result('close-a'))!.id, a.id);
    expect((await result('close-a'))!.amount, 1000);
    expect(await result('close-b'), isNull);
    expect((await l.storedTxs()).any((t) => t.id == b.id), isFalse);
    final older = await record('older-short');
    expect((await tx(older.chargesTxId!)).amount, 7);
    expect((await repo.load()).matched(fx.setup.id).open.single.direction, Direction.short);
    await consistent();
  });

  test('profit/loss sign transitions retain role id and preserve labels while fixing incompatible category', () async {
    await twoCloses();
    final before = (await result('close-a'))!;
    // Read the fill, then change labels through the generic editor: re-derivation must read fresh labels.
    final expected = await record('open');
    expect(
      await l.store.submitEntry(
        SingleEntry(before.copyWith(note: 'Saved note', tags: 'trip', categoryId: customProfit.id)),
        expectedDatasetGeneration: 0,
      ),
      isA<EntrySaved>(),
    );
    // An imported/saved description is legitimate even though the C1 editor guard doesn't edit it.
    await l.dao.upsertTx((await tx(before.id)).copyWith(description: 'Imported description'));
    expect(
      await repo.editFill(
        0,
        expected: expected,
        fill: expected.fill.copyWith(price: ExactDecimal.fromInt(115)),
        note: 'Record-only note',
      ),
      isA<Saved>(),
    );
    final loss = (await result('close-a'))!;
    expect(loss.description, 'Imported description');
    expect(
      [loss.id, loss.type, loss.amount, loss.categoryId, loss.note, loss.tags],
      [before.id, TxType.expense, 500, fx.setup.lossCategoryId, 'Saved note', 'trip'],
    );
    final again = await record('open');
    expect(
      await repo.editFill(
        0,
        expected: again,
        fill: again.fill.copyWith(price: ExactDecimal.fromInt(105)),
      ),
      isA<Saved>(),
    );
    final profit = (await result('close-a'))!;
    expect(profit.description, 'Imported description');
    expect(
      [profit.id, profit.type, profit.categoryId, profit.note, profit.tags],
      [before.id, TxType.income, fx.setup.profitCategoryId, 'Saved note', 'trip'],
    );
    await consistent();
  });

  test('compatible custom category survives recalculation; clearing a category is refused', () async {
    await twoCloses();
    final a = (await result('close-a'))!, b = (await result('close-b'))!;
    await l.store.submitEntry(
      SingleEntry(a.copyWith(categoryId: customProfit.id, note: 'A')),
      expectedDatasetGeneration: 0,
    );
    // F2 category invariant: an income/expense leg can no longer be saved without a category.
    expect(
      await l.store.submitEntry(SingleEntry(b.copyWith(categoryId: null, note: 'X')), expectedDatasetGeneration: 0),
      isA<EntryFailed>(),
    );
    await l.store.submitEntry(SingleEntry(b.copyWith(note: 'B')), expectedDatasetGeneration: 0);
    final old = await record('open');
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(price: ExactDecimal.fromInt(105)),
      ),
      isA<Saved>(),
    );
    expect((await result('close-a'))!.categoryId, customProfit.id);
    expect((await result('close-b'))!.categoryId, b.categoryId);
    expect((await result('close-b'))!.note, 'B');
    await consistent();
  });

  test('zero transition removes only owned leg, leaves no bin row and new nonzero gets fresh id', () async {
    await add(fx.fill('open', Side.buy, '100', quantity: '1'));
    await add(fx.fill('close', Side.sell, '110', quantity: '1', day: 4));
    final oldId = (await result('close'))!.id;
    var old = await record('open');
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(price: ExactDecimal.fromInt(110)),
      ),
      isA<Saved>(),
    );
    expect(await result('close'), isNull);
    expect(await l.db.select(l.db.trash).get(), isEmpty);
    expect((await l.storedTxs()).map((t) => t.id), ['t1']);
    old = await record('open');
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(price: ExactDecimal.fromInt(120)),
      ),
      isA<Saved>(),
    );
    expect((await result('close'))!.id, isNot(oldId));
    expect((await result('close'))!.amount, 1000);
    await consistent();
  });

  test('charge edits create/update/remove own fee leg; opening fees are never double counted', () async {
    await twoCloses();
    var old = await record('open');
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(charges: Charges(13)),
      ),
      isA<Saved>(),
    );
    final firstId = (await record('open')).chargesTxId!;
    final first = await tx(firstId);
    old = await record('open');
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(charges: Charges(17)),
      ),
      isA<Saved>(),
    );
    expect((await record('open')).chargesTxId, firstId);
    expect([(await tx(firstId)).amount, (await tx(firstId)).createdAt], [17, first.createdAt]);
    expect((await result('close-a'))!.amount, 1000);
    expect((await result('close-b'))!.amount, 2000);
    old = await record('open');
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(charges: Charges.none),
      ),
      isA<Saved>(),
    );
    expect((await record('open')).chargesTxId, isNull);
    expect((await l.storedTxs()).any((t) => t.id == firstId), isFalse);
    await consistent();
  });

  test('execution-time/sequence edit moves FIFO order and dates of that fill own legs', () async {
    await add(fx.fill('open-a', Side.buy, '100', quantity: '1', day: 2));
    await add(fx.fill('open-b', Side.buy, '200', quantity: '1', day: 3, charges: 1));
    await add(fx.fill('close-a', Side.sell, '150', quantity: '1', day: 4));
    await add(fx.fill('close-b', Side.sell, '150', quantity: '1', day: 5));
    final old = await record('open-b');
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(at: DateTime(2026, 11, 1, 10).millisecondsSinceEpoch),
      ),
      isA<Saved>(),
    );
    expect([(await result('close-a'))!.type, (await result('close-b'))!.type], [TxType.expense, TxType.income]);
    expect((await tx(old.chargesTxId!)).date, DateTime(2026, 11, 1, 10).millisecondsSinceEpoch);
    await consistent();
  });

  test('stale/repeated edit, duplicate add and missing target refuse without a second write', () async {
    await twoCloses();
    final old = await record('open');
    final replacement = old.fill.copyWith(price: ExactDecimal.fromInt(105));
    expect(await repo.editFill(0, expected: old, fill: replacement), isA<Saved>());
    final rows = await TradingModule.readRows(l.db), ledger = await l.storedTxs();
    expect(
      (await repo.editFill(0, expected: old, fill: replacement) as Refused).message,
      TradingRepository.changedMessage,
    );
    expect(await add(replacement), isA<Refused>());
    final missing = TradingFillRecord(
      setupId: fx.setup.id,
      fill: replacement.copyWith(id: 'missing'),
    );
    expect(
      (await repo.editFill(0, expected: missing, fill: missing.fill) as Refused).message,
      TradingRepository.missingMessage,
    );
    expect(await TradingModule.readRows(l.db), rows);
    expect(await l.storedTxs(), ledger);
  });

  test('same exact edit is a no-op without stamping ledger rows', () async {
    await twoCloses();
    final old = await record('open'), ledger = await l.storedTxs();
    expect((await repo.editFill(0, expected: old, fill: old.fill) as Saved).ids, isEmpty);
    expect(await l.storedTxs(), ledger);
  });

  test('stale dataset generation refuses backdated add and edit', () async {
    await twoCloses();
    final old = await record('open'), rows = await TradingModule.readRows(l.db);
    await l.simulateRestore(await l.dao.snapshot());
    expect(
      (await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(price: ExactDecimal.fromInt(105)),
      ) as Refused).message,
      LedgerStore.replacedMessage,
    );
    expect(await add(fx.fill('older', Side.buy, '90', day: 1)), isA<Refused>());
    expect(await TradingModule.readRows(l.db), rows);
  });

  test('setup/contract/product/id movement refuses; other contract and broker rows stay unchanged', () async {
    await twoCloses();
    final other = fx.fill('other', Side.buy, '90', contract: Contract.equity('TCS'), charges: 2);
    await add(other);
    const broker = TradingSetup(
      id: 'elsewhere',
      walletAccountId: 'cash',
      profitCategoryId: 'profit',
      lossCategoryId: 'loss',
      chargesCategoryId: 'charges',
    );
    await repo.recordFill(0, broker, fx.fill('broker-fill', Side.buy, '100', charges: 3));
    final old = await record('open');
    for (final replacement in [
      old.fill.copyWith(id: 'moved'),
      fx.fill(old.id, Side.buy, '100', contract: Contract.equity('TCS')),
      fx.fill(old.id, Side.buy, '100', product: Product.carry),
    ]) {
      expect(await repo.editFill(0, expected: old, fill: replacement), isA<Refused>());
    }
    final forged = TradingFillRecord(setupId: broker.id, fill: old.fill);
    expect(await repo.editFill(0, expected: forged, fill: old.fill), isA<Refused>());
    final untouchedIds = {...(await record('other')).ownedTxIds, ...(await record('broker-fill')).ownedTxIds, 't1'};
    final untouched = {
      for (final t in await l.storedTxs())
        if (untouchedIds.contains(t.id)) t.id: t,
    };
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(price: ExactDecimal.fromInt(105)),
      ),
      isA<Saved>(),
    );
    expect({
      for (final t in await l.storedTxs())
        if (untouchedIds.contains(t.id)) t.id: t,
    }, untouched);
    await consistent();
  });

  test('downstream expiry over-close and duplicate execution slots refuse before any write', () async {
    await add(fx.fill('option-open', Side.buy, '80', contract: fx.option, product: Product.carry, quantity: '75'));
    final old = await record('option-open');
    final position = (await repo.load()).matched(fx.setup.id).open.single;
    final expiry = PositionMatcher.expiryFill(
      position,
      ExactDecimal.zero,
      id: 'expiry',
      at: DateTime(2026, 11, 25, 15).millisecondsSinceEpoch,
    );
    await add(expiry);
    final rows = await TradingModule.readRows(l.db), ledger = await l.storedTxs();
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(quantity: ExactDecimal.fromInt(50)),
      ),
      isA<Refused>(),
    );
    expect(
      await add(
        fx.fill(
          'too-early-close',
          Side.sell,
          '90',
          contract: fx.option,
          product: Product.carry,
          quantity: '75',
          day: 1,
        ),
      ),
      isA<Refused>(),
    );
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(at: expiry.at, seq: expiry.seq),
      ),
      isA<Refused>(),
    );
    expect(await TradingModule.readRows(l.db), rows);
    expect(await l.storedTxs(), ledger);
  });

  test('late other-guard refusal rolls back remove, edit, new leg, source pruning and record changes', () async {
    await twoCloses();
    final a = (await result('close-a'))!;
    await l.store.atomic(0, (w) => w.link([a.id]), source: const EntrySource('capture', 'linked', 1));
    final old = await record('open'), rows = await TradingModule.readRows(l.db), ledger = await l.storedTxs();
    l.store.guards = CompositeGuards([guard, _RefuseNewCharges()]);
    expect(
      (await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(price: ExactDecimal.fromInt(110), charges: Charges(999)),
      ) as Refused).message,
      'Synthetic late refusal',
    );
    expect(await TradingModule.readRows(l.db), rows);
    expect(await l.storedTxs(), ledger);
    expect((await l.store.sourceEntries('capture', 'linked'))!.$1.txIds, [a.id]);
    await consistent();
  });

  test('missing/damaged existing leg and malformed records refuse without re-creating ownership', () async {
    await twoCloses();
    final old = await record('open');
    final a = (await result('close-a'))!;
    await l.db.customStatement('DELETE FROM txs WHERE id = ?', [a.id]);
    final rows = await TradingModule.readRows(l.db), ledger = await l.storedTxs();
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(price: ExactDecimal.fromInt(105)),
      ),
      isA<Refused>(),
    );
    expect(await add(fx.fill('backdated', Side.buy, '90', day: 1)), isA<Refused>());
    expect(await TradingModule.readRows(l.db), rows);
    expect(await l.storedTxs(), ledger);
    await l.db.customStatement('UPDATE trading_records SET json = ? WHERE recordKey = ?', ['{}', old.key]);
    expect(await repo.editFill(0, expected: old, fill: old.fill), isA<Refused>());
  });

  test('new-id collision and enormous replacement refuse without altering saved book', () async {
    await twoCloses();
    final old = await record('open'), rows = await TradingModule.readRows(l.db), ledger = await l.storedTxs();
    repo = TradingRepository(l.store, newId: () => 't1');
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(charges: Charges(1)),
      ),
      isA<Refused>(),
    );
    expect(
      await repo.editFill(
        0,
        expected: old,
        fill: old.fill.copyWith(price: ExactDecimal.parse('999999999999999999999999')),
      ),
      isA<Refused>(),
    );
    expect(await TradingModule.readRows(l.db), rows);
    expect(await l.storedTxs(), ledger);
  });
}
