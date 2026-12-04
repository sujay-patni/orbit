import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_app.dart';
import 'package:orbit/core/database/table_roles.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/trading/data/trading_guard.dart';
import 'package:orbit/features/trading/data/trading_module.dart';
import 'package:orbit/features/trading/data/trading_records.dart';
import 'package:orbit/features/trading/data/trading_repository.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

const setup = TradingSetup(
  id: 'broker',
  walletAccountId: 'bank',
  profitCategoryId: 'profit',
  lossCategoryId: 'loss',
  chargesCategoryId: 'charges',
);
const categories = [
  Fx.food,
  Category(id: 'profit', name: 'Trading profit', type: TxType.income, parentId: null, sortOrder: 1, archived: false),
  Category(id: 'loss', name: 'Trading loss', type: TxType.expense, parentId: null, sortOrder: 2, archived: false),
  Category(id: 'charges', name: 'Trading charges', type: TxType.expense, parentId: null, sortOrder: 3, archived: false),
];
final equity = Contract.equity('RELIANCE');
final option = Contract.option(
  'NIFTY',
  LocalDate(2026, 11, 25),
  ExactDecimal.fromInt(25000),
  OptionType.ce,
  lotSize: 75,
);
Fill fill(
  String id,
  Side side,
  String price, {
  int charges = 0,
  int day = 2,
  int seq = 0,
  String quantity = '100',
  Contract? contract,
  Product product = Product.intraday,
}) => Fill(
  id: id,
  contract: contract ?? equity,
  side: side,
  product: product,
  quantity: ExactDecimal.parse(quantity),
  price: ExactDecimal.parse(price),
  at: DateTime(2026, 11, day, 10).millisecondsSinceEpoch,
  seq: seq,
  charges: Charges(charges),
);

class _NoGuards extends LedgerGuards {
  const _NoGuards();
}

class _RefuseCharges extends LedgerGuards {
  const _RefuseCharges();
  @override
  Future<String?> entryIssue(EntryWriteRequest request) async =>
      requestTransaction(request)?.categoryId == 'charges' ? 'Synthetic second-entry refusal' : null;
}

void main() {
  late TestLedger l;
  late TradingRepository repo;
  late TradingGuards guard;
  var ids = 0;
  setUp(() async {
    ids = 0;
    l = await TestLedger.open(data: Fx.ledger(categories: categories));
    guard = TradingGuards(l.db);
    l.store.guards = appLedgerGuards(investments: const _NoGuards(), more: const _NoGuards(), trading: guard);
    repo = TradingRepository(l.store, newId: () => 'trading${++ids}', clock: () => Fx.now);
  });
  tearDown(() => l.close());
  Future<AtomicResult> record(Fill f) => repo.recordFill(0, setup, f);
  Future<List<Tx>> trades() async => (await l.storedTxs()).where((t) => t.id.startsWith('trading')).toList();

  test('Example A: only gross result and each fill own charges affect the wallet', () async {
    expect(await record(fill('buy', Side.buy, '2500', charges: 2000)), isA<Saved>());
    expect((await trades()).single.amount, 2000);
    expect(await record(fill('sell', Side.sell, '2520', day: 3, charges: 2500)), isA<Saved>());
    final txs = await trades();
    expect(txs.map((t) => [t.type, t.amount, t.accountId, t.categoryId]), [
      [TxType.expense, 2000, 'bank', 'charges'],
      [TxType.income, 200000, 'bank', 'profit'],
      [TxType.expense, 2500, 'bank', 'charges'],
    ]);
    expect(txs.fold(0, (sum, t) => sum + (t.type == TxType.income ? t.amount : -t.amount)), 195500);
    final snapshot = await repo.load();
    expect(TradingRecords.ownedTxIds(snapshot), {'trading1', 'trading2', 'trading3'});
    TradingRecords.validate(snapshot, await l.dao.snapshot());
    expect(await l.store.entrySources('trading1'), isEmpty);
  });

  test('opening or break-even without charges creates no zero entry', () async {
    expect((await record(fill('buy', Side.buy, '100')) as Saved).ids, isEmpty);
    expect((await record(fill('sell', Side.sell, '100', day: 3)) as Saved).ids, isEmpty);
    expect(await trades(), isEmpty);
    expect((await repo.load()).fills, hasLength(2));
  });

  test('partial closes, flips and loss use FIFO gross, never allocated charges twice', () async {
    await record(fill('buy', Side.buy, '100', quantity: '3', charges: 7));
    await record(fill('partial', Side.sell, '110', quantity: '1', day: 3));
    await record(fill('flip', Side.sell, '90', quantity: '3', day: 4));
    await record(fill('close-short', Side.buy, '80', quantity: '1', day: 5));
    expect((await trades()).map((t) => [t.type, t.amount]), [
      [TxType.expense, 7],
      [TxType.income, 1000],
      [TxType.expense, 2000],
      [TxType.income, 1000],
    ]);
  });

  test('Example B options sale and worthless expiry post their actual results', () async {
    await record(fill('option-buy', Side.buy, '80', quantity: '75', contract: option, product: Product.carry));
    final position = (await repo.load()).matched(setup.id).open.single;
    final expiry = PositionMatcher.expiryFill(
      position,
      ExactDecimal.zero,
      id: 'expiry',
      at: DateTime(2026, 11, 25, 15).millisecondsSinceEpoch,
    );
    expect(await record(expiry), isA<Saved>());
    expect((await trades()).single.amount, 600000);
    expect((await trades()).single.categoryId, 'loss');
  });

  test('backdated same-contract additions replay; duplicate execution slot refuses without change', () async {
    final original = fill('buy', Side.buy, '100', day: 3, seq: 1);
    await record(original);
    expect(await record(fill('earlier', Side.buy, '100')), isA<Saved>());
    final before = await TradingModule.readRows(l.db);
    expect(await record(fill('same', Side.buy, '100', day: 3, seq: 1)), isA<Refused>());
    expect(await TradingModule.readRows(l.db), before);
    expect(await record(fill('sell', Side.sell, '110', day: 3, seq: 2)), isA<Saved>());
    expect((await repo.load()).fills, hasLength(3));
  });

  test('backdated different contract can append and duplicate fill IDs cannot edit', () async {
    final f = fill('buy', Side.buy, '100', day: 3);
    await record(f);
    expect(
      (await record(f.copyWith(price: ExactDecimal.fromInt(200))) as Refused).message,
      TradingRepository.duplicateMessage,
    );
    expect(await record(fill('other', Side.buy, '100', contract: Contract.equity('TCS'), day: 1)), isA<Saved>());
    expect((await repo.load()).fills['buy']!.fill.price, ExactDecimal.fromInt(100));
  });

  test('books at different broker setups remain separate', () async {
    await record(fill('buy', Side.buy, '100'));
    const other = TradingSetup(
      id: 'other',
      walletAccountId: 'cash',
      profitCategoryId: 'profit',
      lossCategoryId: 'loss',
      chargesCategoryId: 'charges',
    );
    expect(await repo.recordFill(0, other, fill('short', Side.sell, '110', day: 1)), isA<Saved>());
    expect(await trades(), isEmpty);
    expect((await repo.load()).matched('other').open.single.direction, Direction.short);
  });

  test('other guard refusal rolls back both a first entry and already-written trading rows', () async {
    await record(fill('buy', Side.buy, '100'));
    final before = await TradingModule.readRows(l.db);
    l.store.guards = CompositeGuards([guard, const _RefuseCharges()]);
    final result = await record(fill('sell', Side.sell, '110', day: 3, charges: 1));
    expect((result as Refused).message, 'Synthetic second-entry refusal');
    expect(await TradingModule.readRows(l.db), before);
    expect(await trades(), isEmpty);
  });

  test('stale generation refuses the record and entries together', () async {
    await l.simulateRestore(await l.dao.snapshot());
    expect((await record(fill('buy', Side.buy, '100', charges: 10)) as Refused).message, LedgerStore.replacedMessage);
    expect((await repo.load()).records, isEmpty);
    expect(await trades(), isEmpty);
  });

  test('delivery, missing/non-INR wallet and missing/wrong categories refuse atomically', () async {
    expect(
      (await record(fill('delivery', Side.buy, '100', product: Product.carry)) as Refused).message,
      contains('Holdings'),
    );
    await l.dao.upsertAccounts([Fx.bank.copyWith(currency: 'USD')]);
    expect(await record(fill('fx', Side.buy, '100')), isA<Refused>());
    await l.dao.upsertAccounts([Fx.bank]);
    const missing = TradingSetup(
      id: 'missing',
      walletAccountId: 'bank',
      profitCategoryId: 'missing',
      lossCategoryId: 'loss',
      chargesCategoryId: 'charges',
    );
    expect(await repo.recordFill(0, missing, fill('bad-categories', Side.buy, '100')), isA<Refused>());
    expect((await repo.load()).records, isEmpty);
  });

  test('existing setup cannot be rewritten by appending another fill', () async {
    await record(fill('buy', Side.buy, '100'));
    const changed = TradingSetup(
      id: 'broker',
      walletAccountId: 'cash',
      profitCategoryId: 'profit',
      lossCategoryId: 'loss',
      chargesCategoryId: 'charges',
    );
    expect(await repo.recordFill(0, changed, fill('sell', Side.sell, '110', day: 3)), isA<Refused>());
    expect((await repo.load()).fills, hasLength(1));
    expect(await trades(), isEmpty);
  });

  test('backup refuses a live ledger mismatch rather than exporting unbacked ownership', () async {
    await record(fill('buy', Side.buy, '100', charges: 100));
    await l.db.customStatement('UPDATE txs SET amount = 999 WHERE id = ?', ['trading1']);
    expect((await TradingModule(l.db).capture()).findings, isNotEmpty);
    expect(TradingModule(l.db).backupRows(), throwsStateError);
    expect(await record(fill('sell', Side.sell, '110', day: 3)), isA<Refused>());
    expect((await repo.load()).fills, hasLength(1));
  });

  test('generated entry ID collision cannot overwrite an unrelated ledger entry', () async {
    repo = TradingRepository(l.store, newId: () => 't1');
    final before = await l.storedTxs();
    expect(await record(fill('buy', Side.buy, '100', charges: 1)), isA<Refused>());
    expect(await l.storedTxs(), before);
    expect((await repo.load()).records, isEmpty);
  });

  test('owned entries allow only note/category/tags through generic paths', () async {
    await record(fill('buy', Side.buy, '100', charges: 100));
    final tx = (await trades()).single;
    expect(
      await l.store.submitEntry(
        SingleEntry(tx.copyWith(note: 'Journal', categoryId: 'food', tags: 'trip')),
        expectedDatasetGeneration: 0,
      ),
      isA<EntrySaved>(),
    );
    for (final changed in [
      tx.copyWith(amount: 1),
      tx.copyWith(date: tx.date + 1),
      tx.copyWith(accountId: 'cash'),
      tx.copyWith(description: 'changed'),
      tx.copyWith(type: TxType.income),
      tx.copyWith(splitTotal: 2),
      tx.copyWith(feeId: 'fee'),
    ]) {
      expect(await l.store.submitEntry(SingleEntry(changed), expectedDatasetGeneration: 0), isA<EntryFailed>());
      expect((await l.store.atomic(0, (w) => w.edit([changed])) as Refused).message, TradingGuards.message);
    }
    expect(await l.store.submitEntry(InstallmentEntry(tx, 2), expectedDatasetGeneration: 0), isA<EntryFailed>());
    expect((await l.store.atomic(0, (w) => w.trash([tx.id])) as Refused).message, TradingGuards.deleteMessage);
    expect(await guard.purgeIssue([tx.id]), TradingGuards.deleteMessage);
    expect(await guard.accountIssue([Fx.bank.copyWith(currency: 'USD')]), TradingGuards.accountMessage);
    expect(await guard.accountIssue([Fx.bank.copyWith(deleted: true)]), TradingGuards.accountMessage);
    expect(await guard.usesCategory('profit'), isTrue);
    expect(await guard.usesCategory('food'), isFalse);
    expect(await l.store.atomic(0, (w) => w.edit([Fx.tx('t1', amount: 200)])), isA<Saved>());
  });

  test('backup round trip checks incoming ledger and old empty section clears records', () async {
    await record(fill('buy', Side.buy, '100', charges: 100));
    final module = TradingModule(l.db);
    final backup = await module.backupRows();
    final incoming = TradingModule.fromBackup(backup['trading']!);
    expect(TradingModule.staticFindings(incoming, await l.dao.snapshot()), isEmpty);
    final ledger = await l.dao.snapshot();
    expect(TradingModule.staticFindings(incoming, ledger.copyWith(txs: [])), isNotEmpty);
    expect(
      TradingModule.staticFindings(
        incoming,
        ledger.copyWith(txs: [for (final t in ledger.txs) t.copyWith(amount: 999)]),
      ),
      isNotEmpty,
    );
    await module.replace(incoming.rows);
    expect((await repo.load()).fills, hasLength(1));
    await module.replace({});
    expect((await repo.load()).records, isEmpty);
    expect(
      PortableModules.restoreOrder.indexOf('trading'),
      greaterThan(PortableModules.restoreOrder.indexOf('investments')),
    );
    expect(TableRoles.of('trading_records'), const TableRole.module('trading'));
  });

  test('damaged stored rows cannot become empty data or partially write', () async {
    await l.db.customStatement('INSERT INTO trading_records (recordKey,json) VALUES (?,?)', ['fill:bad', '{}']);
    expect(repo.load(), throwsFormatException);
    expect(await record(fill('buy', Side.buy, '100', charges: 100)), isA<Refused>());
    expect((await TradingModule(l.db).capture()).findings, isNotEmpty);
    expect(await guard.bulkIssue([Fx.tx('t1')]), TradingGuards.damagedMessage);
    expect(await trades(), isEmpty);
  });

  group('strict codec', () {
    test('round trip preserves setup, fill, charges and owned entry links', () async {
      await record(fill('buy', Side.buy, '100', charges: 100));
      final snapshot = await repo.load();
      final rows = {for (final r in snapshot.records) r.key: TradingCodec.encode(r)};
      expect(TradingCodec.decodeRows(rows).fills['buy']!.chargesTxId, 'trading1');
      expect(TradingCodec.decodeRows(rows).setups['broker']!.walletAccountId, 'bank');
    });
    test('rejects extra/missing fields, wrong keys, types, references, duplicates and ownership shape', () {
      final record = TradingFillRecord(setupId: setup.id, fill: fill('b', Side.buy, '100'));
      for (final bad in [
        {...setup.toJson(), 'unknown': 1},
        {...setup.toJson()}..remove('walletAccountId'),
        {...record.toJson(), 'at': '123'},
        {...record.toJson(), 'quantity': '1.0'},
        {
          ...record.toJson(),
          'charges': {'total': -1},
        },
        {...setup.toJson(), 'chargesCategoryId': 'loss'},
      ]) {
        expect(() => TradingCodec.fromJson(bad), throwsFormatException);
      }
      expect(() => TradingCodec.decodeRows({'wrong': TradingCodec.encode(setup)}), throwsFormatException);
      expect(() => TradingCodec.build([record]), throwsFormatException);
      expect(() => TradingCodec.build([setup, setup]), throwsFormatException);
      expect(
        () => TradingCodec.build([
          setup,
          TradingFillRecord(setupId: setup.id, fill: fill('b', Side.buy, '100'), resultTxId: 'zero'),
        ]),
        throwsFormatException,
      );
      final charged = fill('b', Side.buy, '100', charges: 1);
      expect(
        () => TradingCodec.build([setup, TradingFillRecord(setupId: setup.id, fill: charged)]),
        throwsFormatException,
      );
      expect(
        () => TradingCodec.build([
          setup,
          TradingFillRecord(setupId: setup.id, fill: charged, chargesTxId: 'same'),
          TradingFillRecord(
            setupId: setup.id,
            fill: charged.copyWith(id: 'c', seq: 1),
            chargesTxId: 'same',
          ),
        ]),
        throwsFormatException,
      );
      final damaged = TradingModule.fromBackup([
        {'kind': 'unknown'},
      ]);
      expect(damaged.findings, isNotEmpty);
      expect((jsonDecode(TradingCodec.encode(setup)) as Map<String, Object?>)['kind'], 'setup');
    });
  });
}
