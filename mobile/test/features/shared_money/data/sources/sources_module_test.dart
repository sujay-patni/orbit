// sharedSources backup module and store on an in-memory database with synthetic data (PLAN §5.3, §5.5).
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/shared_money/data/shared_module.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_codec.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../sources_test_kit.dart';

void main() {
  late OrbitDatabase db;
  late World world;

  setUp(() async {
    db = OrbitDatabase(NativeDatabase.memory());
    world = World(
      const SourcesSnapshot(
        bindings: bindings,
        counterparties: [Counterparty(id: 'flat', source: SourceKind.splitkaro, name: 'Flat', group: true)],
      ),
      [],
    );
    world.apply(
      SourcesEngine.plan(
        world.snapshot,
        SourcesEngine.manual(
          id: 'm1',
          source: SourceKind.splitkaro,
          kind: BillKind.bill,
          counterpartyId: 'flat',
          title: 'Electricity',
          date: day(2026, 10, 12),
          currency: 'INR',
          paid: 240000,
          owed: 80000,
          bankAccountId: 'hdfc',
        ),
        world.txs,
      ),
    );
    await OrbitDao(db).replaceAll(
      OrbitData(
        groups: const [AccountGroup(id: 'g', name: 'Test group', kind: GroupKind.bank, sortOrder: 0)],
        accounts: [hdfc, splitwise, splitkaro, borrow],
        categories: const [],
        txs: world.txs,
        recurring: const [],
        currencies: const [],
      ),
    );
  });
  tearDown(() => db.close());

  test('store round trip; module capture, backup rows and restore agree', () async {
    await SourcesStore(db).put(world.snapshot);
    final back = await SourcesStore(db).snapshot();
    expect(SourcesCodec.encode(back), SourcesCodec.encode(world.snapshot));
    final module = SourcesModule(db);
    final captured = await module.capture();
    final rows = (await module.backupRows())[SourcesCodec.name]!;
    final restored = SourcesModule.fromBackup(rows);
    expect(restored.findings, isEmpty);
    expect(restored.rows, captured.rows);
    expect(SourcesModule.staticFindings(restored, await OrbitDao(db).snapshot()), isEmpty);
    await db.transaction(() => module.replace(const {}));
    expect(await SourcesStore(db).rows(), isEmpty);
    await db.transaction(() => module.replace(restored.rows));
    expect(await SourcesStore(db).rows(), captured.rows);
  });

  test('existing With friends bills keep their account, history and ledger links on upgrade', () async {
    final legacy = <String, String>{};
    for (final row in SourcesCodec.objects(world.snapshot)) {
      if (row['kind'] == 'binding' && row['id'] == 'splitkaro') row['id'] = 'friends';
      if (row['source'] == 'splitkaro') row['source'] = 'friends';
      legacy[SourcesCodec.key(row)] = jsonEncode(row);
    }
    final store = SourcesStore(db);
    await store.replaceRows(legacy);
    final ledger = await OrbitDao(db).snapshot();
    final kind = SourceKind.account(splitkaro.id);
    final current = await store.snapshot();
    expect(current.accountOf(kind), splitkaro.id);
    expect(current.counterparty('flat')!.source, kind);
    expect(current.bill('m1')!.source, kind);
    expect(current.linkedTxIds, world.snapshot.linkedTxIds);
    expect(
      SourcesEngine.balances(current, ledger: ledger).map((balance) => balance.amount),
      SourcesEngine.balances(world.snapshot, ledger: ledger).map((balance) => balance.amount),
    );
    final capture = await SourcesModule(db).capture();
    expect(capture.rows, SourcesCodec.encode(current));
    expect(SourcesCodec.decode(capture.rows).bill('m1')!.source, kind);
    expect(await store.rows(), legacy, reason: 'a compatible read does not alter the original database');
    expect((await OrbitDao(db).snapshot()).txs, ledger.txs);
    expect(() => SourcesCodec.decode(legacy), throwsFormatException, reason: 'portable legacy input remains gated');
  });

  test('a damaged or mismatched section is refused with one blocking finding', () async {
    final rows = SourcesCodec.objects(world.snapshot)
        .map((o) => jsonDecode(jsonEncode(o)) as Map<String, dynamic>)
        .toList();
    expect(SourcesModule.fromBackup([...rows, rows.first]).findings.single.code, 'shared_sources_integrity');
    expect(
      SourcesModule.fromBackup([
        {...rows.first, 'extra': 1},
        ...rows.skip(1),
      ]).findings,
      isNotEmpty,
    );
    final ok = SourcesModule.fromBackup(rows);
    final ledger = await OrbitDao(db).snapshot();
    final missingEntry = OrbitData(
      groups: ledger.groups,
      accounts: ledger.accounts,
      categories: ledger.categories,
      txs: const [],
      recurring: const [],
      currencies: const [],
    );
    expect(SourcesModule.staticFindings(ok, missingEntry).single.code, 'shared_sources_integrity');
    await expectLater(db.transaction(() => SourcesModule(db).replace({'bill:x': '{}'})), throwsFormatException);
  });

  test('D7: an entry owned by the 0.4 People records cannot also belong to a source bill', () {
    final owned = world.expenses.single;
    final shared = SharedCodec.encode(
      SharedCodec.decode({
        'item:i': jsonEncode({
          'kind': 'item',
          'id': 'i',
          'title': 'Dinner',
          'itemKind': 'BILL',
          'date': owned.date,
          'currency': 'INR',
          'total': owned.amount,
          'ownShare': 0,
          'payerPartyId': null,
          'sourceTxId': owned.id,
          'categoryId': null,
          'claimStatus': 'DRAFT',
          'dueDate': null,
          'note': '',
          'tagId': null,
          'sourceCreatedHere': false,
        }),
      }),
    );
    expect(() => validateSources(world.snapshot, ledger(world.txs), shared: shared), throwsA(anything));
    validateSources(world.snapshot, ledger(world.txs));
  });

  test('the module is listed once, restored after sharedExpenses', () {
    final order = PortableModules.restoreOrder;
    expect(order.where((n) => n == SourcesCodec.name), hasLength(1));
    expect(order.indexOf(SourcesCodec.name), greaterThan(order.indexOf(SharedCodec.name)));
  });
}
