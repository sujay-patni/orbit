// F2 phase B: practice portfolios saved through their own rows. Synthetic data only.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/paper/data/paper_module.dart';
import 'package:orbit/features/paper/data/paper_repository.dart';
import 'package:orbit/features/paper/domain/paper_engine.dart';
import 'package:orbit/features/paper/domain/paper_model.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List value) async => value;
  @override
  Future<Uint8List> seal(Uint8List value) async => value;
}

ExactDecimal d(String s) => ExactDecimal.parse(s);
int at(int day, [int hour = 10]) => DateTime(2026, 11, day, hour).millisecondsSinceEpoch;

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late PaperRepository repo;
  var ids = 0;

  setUp(() async {
    ids = 0;
    tmp = Directory.systemTemp.createTempSync('orbit_paper_test');
    db = OrbitDatabase(NativeDatabase.memory());
    runtime = await OrbitRuntime.create(
      db,
      tmp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
    repo = PaperRepository(runtime, clock: () => at(1), newId: () => 'id${ids++}');
  });
  tearDown(() async {
    await repo.dispose();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  /// Every real table F2 must never touch (PLAN §3).
  Future<Map<String, List<Map<String, Object?>>>> realTables() async => {
    for (final t in ['txs', 'accounts', 'trash', 'investment_records', 'categories', 'budgets', 'recurring'])
      t: [for (final r in await db.customSelect('SELECT * FROM $t ORDER BY 1').get()) r.data],
  };

  Future<String> create({PaperPortfolioKind kind = PaperPortfolioKind.investing, int cash = 100000000}) async {
    final r = await repo.createPortfolio(
      name: ' Long-term practice ',
      kind: kind,
      startingCashPaise: cash,
      defaultMarginPercent: d('20.0'),
      expectedDatasetGeneration: 0,
    );
    return (r as PaperSaved).id;
  }

  PaperOrderRecord buy(
    String portfolio,
    String id,
    String qty,
    String price,
    int time, {
    Contract? c,
    Product? product,
  }) {
    final unpriced = Fill(
      id: id,
      contract: c ?? Contract.equity('TCS'),
      product: product ?? Product.carry,
      side: Side.buy,
      at: time,
      quantity: d(qty),
      price: d(price),
    );
    final estimated = PaperCodec.chargeTable().estimate(unpriced);
    return PaperOrderRecord(
      portfolioId: portfolio,
      fill: unpriced.copyWith(charges: estimated),
      estimatedCharges: estimated,
    );
  }

  test('Example D: create, buy, type a price, value; real tables untouched', () async {
    final before = await realTables();
    final ledgerBefore = await OrbitDao(db).snapshot();
    final p = await create();
    final o = buy(p, 'o1', '20', '3900', at(2));
    expect(await repo.saveOrder(o, expectedDatasetGeneration: 0), isA<PaperSaved>());
    expect(
      await repo.setMark(p, Contract.equity('TCS').key, d('4100'), expectedDatasetGeneration: 0),
      isA<PaperSaved>(),
    );
    final s = await repo.load();
    final portfolio = s.portfolios[p]!;
    expect(portfolio.name, 'Long-term practice');
    expect(portfolio.defaultMarginPercent, d('20'));
    final b = s.evaluate(p) as PaperBalance;
    final charges = o.fill.charges.total;
    expect(b.cashPaise, 100000000 - 7800000 - charges);
    final position = b.matched.open.single;
    expect(position.unrealisedGrossPaise(s.marksOf(p)[Contract.equity('TCS').key]!), 400000);
    expect(b.valueAt(s.marksOf(p)), 100000000 - charges + 400000);
    expect(await realTables(), before);
    final ledgerAfter = await OrbitDao(db).snapshot();
    expect(ledgerAfter.txs, ledgerBefore.txs);
    expect(ledgerAfter.accounts, ledgerBefore.accounts);
  });

  test('an order the portfolio cannot pay for is refused and nothing is saved', () async {
    final p = await create(cash: 1000000);
    final r = await repo.saveOrder(buy(p, 'o1', '20', '3900', at(2)), expectedDatasetGeneration: 0);
    expect(r, isA<PaperNotSaved>());
    expect((r as PaperNotSaved).message, contains('Not enough available virtual cash'));
    expect((await repo.load()).orders, isEmpty);
  });

  test('investing portfolios refuse F&O; trading portfolios refuse delivery', () async {
    final inv = await create();
    final fut = Contract.future('NIFTY', LocalDate(2026, 11, 25), lotSize: 75);
    final r = await repo.saveOrder(buy(inv, 'o1', '75', '25000', at(2), c: fut), expectedDatasetGeneration: 0);
    expect((r as PaperNotSaved).message, contains('investing'));
    final trading = await create(kind: PaperPortfolioKind.trading);
    final r2 = await repo.saveOrder(buy(trading, 'o2', '1', '100', at(2)), expectedDatasetGeneration: 0);
    expect((r2 as PaperNotSaved).message, contains('delivery'));
  });

  test('cash top-up and withdrawal; deleting an order that later orders need is refused', () async {
    final p = await create(cash: 8000000);
    await repo.saveOrder(buy(p, 'o1', '20', '3900', at(2)), expectedDatasetGeneration: 0);
    final w = await repo.saveCash(
      PaperCash(id: 'w1', portfolioId: p, at: at(3), amountPaise: -1000000),
      expectedDatasetGeneration: 0,
    );
    expect((w as PaperNotSaved).message, contains('withdraw'));
    final top = await repo.saveCash(
      PaperCash(id: 't1', portfolioId: p, at: at(1, 9), amountPaise: 10000000),
      expectedDatasetGeneration: 0,
    );
    expect(top, isA<PaperSaved>());
    // A top-up before the order pays for it; removing it would break the replay.
    await repo.saveOrder(buy(p, 'o2', '20', '3900', at(4)), expectedDatasetGeneration: 0);
    final del = await repo.deleteCash('t1', expectedDatasetGeneration: 0);
    expect(del, isA<PaperNotSaved>());
    expect((await repo.load()).cash.keys, ['t1']);
    expect(await repo.deleteOrder('o2', expectedDatasetGeneration: 0), isA<PaperSaved>());
    expect(await repo.deleteOrder('o2', expectedDatasetGeneration: 0), isA<PaperNotSaved>());
  });

  test('reset archives the old portfolio and starts a new one; archived ones refuse orders', () async {
    final p = await create();
    await repo.saveOrder(buy(p, 'o1', '1', '3900', at(2)), expectedDatasetGeneration: 0);
    final r = await repo.resetPortfolio(p, startingCashPaise: 50000000, expectedDatasetGeneration: 0);
    final fresh = (r as PaperSaved).id;
    final s = await repo.load();
    expect(s.portfolios[p]!.archived, isTrue);
    expect(s.ordersOf(p), hasLength(1), reason: 'history is kept');
    expect(s.portfolios[fresh]!.startingCashPaise, 50000000);
    expect(s.portfolios[fresh]!.name, s.portfolios[p]!.name);
    final refused = await repo.saveOrder(buy(p, 'o2', '1', '3900', at(3)), expectedDatasetGeneration: 0);
    expect((refused as PaperNotSaved).message, contains('archived'));
    expect(await repo.setArchived(p, false, expectedDatasetGeneration: 0), isA<PaperSaved>());
  });

  test('journal save, edit and clear', () async {
    final p = await create();
    await repo.saveOrder(buy(p, 'o1', '1', '3900', at(2)), expectedDatasetGeneration: 0);
    await repo.saveJournal(
      p,
      'o1',
      plan: 'Breakout over 3,950',
      tags: {' breakout ', ''},
      review: '',
      expectedDatasetGeneration: 0,
    );
    expect((await repo.load()).journals['o1']!.tags, {'breakout'});
    await repo.saveJournal(p, 'o1', plan: '', tags: {}, review: '', expectedDatasetGeneration: 0);
    expect((await repo.load()).journals, isEmpty);
    final long = await repo.saveJournal(p, 'o1', plan: 'x' * 2001, tags: {}, review: '', expectedDatasetGeneration: 0);
    expect(long, isA<PaperNotSaved>());
  });

  test('bad portfolio input is refused before saving', () async {
    Future<PaperOutcome> make(String name, int cash, String margin) => repo.createPortfolio(
      name: name,
      kind: PaperPortfolioKind.trading,
      startingCashPaise: cash,
      defaultMarginPercent: d(margin),
      expectedDatasetGeneration: 0,
    );
    expect(await make('  ', 1, '20'), isA<PaperNotSaved>());
    expect(await make('x' * 61, 1, '20'), isA<PaperNotSaved>());
    expect(await make('ok', -1, '20'), isA<PaperNotSaved>());
    expect(await make('ok', 1, '0'), isA<PaperNotSaved>());
    expect(await make('ok', 1, '100.5'), isA<PaperNotSaved>());
    expect((await repo.load()).portfolios, isEmpty);
  });

  test('a save queued behind a restore rechecks the generation and writes nothing', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final replacing = runtime.boundary.mutate(() async {
      entered.complete();
      await release.future;
      runtime.datasetGeneration.value++;
    });
    await entered.future;
    final save = repo.createPortfolio(
      name: 'Stale',
      kind: PaperPortfolioKind.trading,
      startingCashPaise: 1,
      defaultMarginPercent: d('20'),
      expectedDatasetGeneration: 0,
    );
    final refusal = expectLater(
      save,
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('replaced'))),
    );
    release.complete();
    await replacing;
    await refusal;
    expect((await repo.load()).portfolios, isEmpty);
  });

  test('damaged rows show an error, never an empty list; module round trip', () async {
    final p = await create();
    await repo.saveOrder(buy(p, 'o1', '1', '3900', at(2)), expectedDatasetGeneration: 0);
    final module = PaperModule(db);
    final captured = await module.capture();
    expect(captured.findings, isEmpty);
    final backup = await module.backupRows();
    expect(backup['paper'], hasLength(2));
    await module.replace(PaperModule.fromBackup(backup['paper']!).rows);
    expect((await repo.load()).orders.keys, ['o1']);

    await db.customStatement("INSERT INTO paper_records (recordKey, json) VALUES ('cash:bad', '{}')");
    expect((await module.capture()).findings.single.code, 'paper_integrity');
    await expectLater(module.backupRows(), throwsStateError);
    await expectLater(repo.load(), throwsFormatException);

    void listener() {}
    repo.state.addListener(listener);
    final limit = DateTime.now().add(const Duration(seconds: 5));
    while (repo.state.value.error == null) {
      if (DateTime.now().isAfter(limit)) fail('no error state');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(repo.state.value.snapshot, isNull);
    repo.state.removeListener(listener);
  });

  test('startup gate refuses commands', () async {
    runtime.startup.value = const StartupRecovering();
    await expectLater(repo.load(), throwsStateError);
    await expectLater(
      repo.createPortfolio(
        name: 'No',
        kind: PaperPortfolioKind.trading,
        startingCashPaise: 1,
        defaultMarginPercent: d('20'),
        expectedDatasetGeneration: 0,
      ),
      throwsStateError,
    );
  });
}
