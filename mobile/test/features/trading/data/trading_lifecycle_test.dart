import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_app.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/shared_money/data/personal_report_state.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/trading/data/trading_guard.dart';
import 'package:orbit/features/trading/data/trading_module.dart';
import 'package:orbit/features/trading/data/trading_records.dart';
import 'package:orbit/features/trading/data/trading_repository.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';
import 'trading_records_test.dart' as fx show setup, categories, fill, option;

class _RefuseEdits extends LedgerGuards {
  @override
  Future<String?> bulkIssue(List<Tx> updated) async => 'Synthetic lifecycle refusal';
}

void main() {
  late TestLedger l;
  late TradingRepository repo;
  late TradingGuards guard;
  late int now;
  var next = 0;
  setUp(() async {
    next = 0;
    now = DateTime(2026, 11, 15, 10).millisecondsSinceEpoch;
    l = await TestLedger.open(
      data: Fx.ledger(categories: fx.categories),
      clock: () => now,
    );
    guard = TradingGuards(l.db, clock: () => now);
    l.store.guards = CompositeGuards([guard]);
    repo = TradingRepository(l.store, newId: () => 'life${++next}', clock: () => now);
  });
  tearDown(() => l.close());
  Future<TradingFillRecord> record(String id) async => (await repo.load()).fills[id]!;
  Future<AtomicResult> add(Fill fill) => repo.recordFill(0, fx.setup, fill);
  Future<Tx> tx(String id) async => (await l.storedTxs()).firstWhere((t) => t.id == id);
  Future<void> pair({int charges = 7}) async {
    await add(fx.fill('open', Side.buy, '100', quantity: '2', charges: charges));
    await add(fx.fill('close', Side.sell, '110', quantity: '1', day: 3, charges: charges));
  }

  Future<void> validate() async {
    final s = await repo.load();
    TradingRecords.validate(s, await l.dao.snapshot(), trash: await l.dao.allTrash());
    final incoming = TradingModule.fromBackup((await TradingModule(l.db).backupRows())['trading']!);
    expect(TradingModule.staticFindings(incoming, await l.dao.snapshot()), isEmpty);
  }

  test('closing fill moves both roles together and restores exact ids/current labels', () async {
    await pair();
    final old = await record('close');
    final result = await tx(old.resultTxId!);
    await l.dao.upsertTx(
      result.copyWith(note: 'Saved note', description: 'Saved description', tags: 'trip'),
    );
    final labelled = await tx(old.resultTxId!);
    expect(await repo.trashFill(0, expected: old), isA<Saved>());
    final deleted = await record('close');
    expect(deleted.isDeleted, isTrue);
    expect(deleted.deletedGrossPaise, 1000);
    expect((await l.dao.allTrash()).map((t) => t.id).toSet(), old.ownedTxIds);
    expect(TradingRecords.ownedTxIds(await repo.load()).intersection(old.ownedTxIds), isEmpty);
    expect(TradingRecords.trashedTxIds(await repo.load()), old.ownedTxIds);
    expect((await repo.deletedFills()).single.canRestore, isTrue);
    await validate();
    expect(await repo.restoreFill(0, expected: deleted), isA<Saved>());
    expect((await record('close')).ownedTxIds, old.ownedTxIds);
    expect(await tx(old.resultTxId!), labelled);
    expect(await l.dao.allTrash(), isEmpty);
    expect(await repo.deletedFills(), isEmpty);
    await validate();
    expect(await repo.restoreFill(0, expected: deleted), isA<Refused>());
  });

  test('zero-leg fill has retained deleted identity independent of bin transactions', () async {
    await add(fx.fill('zero', Side.buy, '100', charges: 0));
    final old = await record('zero');
    expect(old.ownedTxIds, isEmpty);
    expect(await repo.trashFill(0, expected: old), isA<Saved>());
    expect(await l.dao.allTrash(), isEmpty);
    final deleted = (await repo.deletedFills()).single;
    expect(deleted.record.id, 'zero');
    expect(deleted.canRestore, isTrue);
    expect(await repo.restoreFill(0, expected: deleted.record), isA<Saved>());
    expect((await record('zero')).isDeleted, isFalse);
    await validate();
  });

  test('opening deletion and return rederive later closes, sign/zero transitions and charges', () async {
    await pair();
    final open = await record('open'), close = await record('close');
    expect(await repo.trashFill(0, expected: open), isA<Saved>());
    expect((await record('close')).resultTxId, isNull); // sell becomes an opening short
    expect((await record('close')).chargesTxId, close.chargesTxId);
    expect((await l.dao.allTrash()).map((t) => t.id), [open.chargesTxId]);
    final deleted = await record('open');
    await add(fx.fill('other-buy', Side.buy, '120', quantity: '1', day: 4));
    expect(await repo.restoreFill(0, expected: deleted), isA<Saved>());
    expect((await record('open')).chargesTxId, open.chargesTxId);
    expect((await tx((await record('close')).resultTxId!)).amount, 1000);
    expect((await record('other-buy')).resultTxId, isNull);
    await validate();
  });

  test('restored result becoming obsolete is restored then removed, never left in bin', () async {
    await pair();
    final close = await record('close');
    await repo.trashFill(0, expected: close);
    final deleted = await record('close'), open = await record('open');
    await repo.editFill(
      0,
      expected: open,
      fill: open.fill.copyWith(price: ExactDecimal.fromInt(110)),
    );
    expect(await repo.restoreFill(0, expected: deleted), isA<Saved>());
    expect((await record('close')).resultTxId, isNull);
    expect((await l.storedTxs()).any((t) => t.id == close.resultTxId), isFalse);
    expect(await l.dao.allTrash(), isEmpty);
    await validate();
  });

  test('invalid downstream expiry deletion rolls back all target bin movement', () async {
    await add(
      fx.fill('option', Side.buy, '80', quantity: '75', contract: fx.option, product: Product.carry, charges: 9),
    );
    final old = await record('option');
    final p = (await repo.load()).matched(fx.setup.id).open.single;
    await add(
      PositionMatcher.expiryFill(
        p,
        ExactDecimal.zero,
        id: 'expiry',
        at: DateTime(2026, 11, 25, 15).millisecondsSinceEpoch,
      ),
    );
    final rows = await TradingModule.readRows(l.db), ledger = await l.storedTxs();
    expect(await repo.trashFill(0, expected: old), isA<Refused>());
    expect(await TradingModule.readRows(l.db), rows);
    expect(await l.storedTxs(), ledger);
    expect(await l.dao.allTrash(), isEmpty);
  });

  test('invalid return chronology refuses after complete bin validation without partial restore', () async {
    await add(
      fx.fill('option', Side.buy, '80', quantity: '75', contract: fx.option, product: Product.carry, charges: 9),
    );
    final p = (await repo.load()).matched(fx.setup.id).open.single;
    await add(
      PositionMatcher.expiryFill(
        p,
        ExactDecimal.zero,
        id: 'expiry',
        at: DateTime(2026, 11, 25, 15).millisecondsSinceEpoch,
      ),
    );
    await repo.trashFill(0, expected: await record('expiry'));
    final deleted = await record('expiry'), open = await record('option');
    await repo.editFill(
      0,
      expected: open,
      fill: open.fill.copyWith(quantity: ExactDecimal.fromInt(50)),
    );
    final rows = await TradingModule.readRows(l.db), bin = await l.dao.allTrash();
    expect((await repo.deletedFills()).single.canRestore, isFalse);
    expect(await repo.restoreFill(0, expected: deleted), isA<Refused>());
    expect(await TradingModule.readRows(l.db), rows);
    expect((await l.dao.allTrash()).map((r) => r.json), bin.map((r) => r.json));
  });

  test('generic bin restore skips owned legs, partial purge refuses, complete purge cleans identity', () async {
    await pair();
    final old = await record('close');
    await repo.trashFill(0, expected: old);
    expect(await guard.purgeIssue([old.resultTxId!]), TradingGuards.purgeMessage);
    final result = await l.store.atomic(0, (w) => w.restore([old.resultTxId!]));
    expect(result, isA<Refused>());
    expect(await l.dao.allTrash(), hasLength(2));
    await l.store.deleteForever(old.ownedTxIds, expectedDatasetGeneration: 0);
    expect((await repo.load()).fills.containsKey(old.id), isFalse);
    expect(await l.dao.allTrash(), isEmpty);
    expect((await repo.load()).fills.containsKey('open'), isTrue);
  });

  test('generic restore stays fail-closed for active ownership unexpectedly in the bin', () async {
    await pair();
    final old = await record('close');
    // Deliberately construct incomplete state using the canonical writer, without changing the record.
    await l.store.atomic(0, (w) => w.trash([old.resultTxId!]), owner: TradingGuards.key);
    final rows = await TradingModule.readRows(l.db), ledger = await l.storedTxs();
    final bin = {for (final r in await l.dao.allTrash()) r.id: r.json};
    expect(await l.store.atomic(0, (w) => w.restore([old.resultTxId!])), isA<Refused>());
    await l.store.restoreFromTrash([old.resultTxId!], expectedDatasetGeneration: 0);
    expect(await TradingModule.readRows(l.db), rows);
    expect(await l.storedTxs(), ledger);
    expect({for (final r in await l.dao.allTrash()) r.id: r.json}, bin);
  });

  test('empty bin cleanup forgets binned tombstones but retains zero-leg identity until expiry', () async {
    await pair();
    await repo.trashFill(0, expected: await record('close'));
    await add(fx.fill('zero', Side.buy, '90', quantity: '1', day: 5));
    await repo.trashFill(0, expected: await record('zero'));
    await l.store.emptyTrash(expectedDatasetGeneration: 0);
    expect((await repo.load()).fills.containsKey('close'), isFalse);
    expect((await repo.load()).fills.containsKey('zero'), isTrue);
    now += TradingRepository.retentionMs;
    expect((await repo.deletedFills()).single.canRestore, isFalse);
    await guard.onStartupLocked();
    expect((await repo.load()).fills.containsKey('zero'), isFalse);
  });

  test('partial missing bins quarantine restore/backup and cleanup cannot make a half-fill usable', () async {
    await pair();
    final old = await record('close');
    await repo.trashFill(0, expected: old);
    final deleted = await record('close');
    await l.db.customStatement('DELETE FROM trash WHERE id = ?', [old.resultTxId]);
    await guard.onStartupLocked();
    expect((await repo.load()).fills.containsKey('close'), isTrue);
    expect((await repo.deletedFills()).single.canRestore, isFalse);
    expect(await repo.restoreFill(0, expected: deleted), isA<Refused>());
    expect((await TradingModule(l.db).capture()).findings, isNotEmpty);
    TradingRecords.validate(await repo.load(), await l.dao.snapshot()); // public live-only consumer remains coherent
    await l.db.customStatement('DELETE FROM trash WHERE id = ?', [old.chargesTxId]);
    await guard.onStartupLocked();
    expect((await repo.load()).fills.containsKey('close'), isFalse);
  });

  test('legacy/current codec and portable backup keep deleted identity without inventing bin entries', () async {
    await pair();
    final old = await record('close');
    expect(TradingCodec.encode(TradingCodec.decode(TradingCodec.encode(old))), TradingCodec.encode(old));
    expect(old.toJson().containsKey('deletedAt'), isFalse);
    for (final bad in [
      {...old.toJson(), 'deletedAt': now},
      {...old.toJson(), 'deletedGrossPaise': 1000},
      {...old.toJson(), 'deletedAt': 'bad', 'deletedGrossPaise': 1000},
    ]) {
      expect(() => TradingCodec.fromJson(bad), throwsFormatException);
    }
    await repo.trashFill(0, expected: old);
    final exported = await TradingModule(l.db).backupRows();
    final incoming = TradingModule.fromBackup(exported['trading']!);
    expect(TradingModule.staticFindings(incoming, await l.dao.snapshot()), isEmpty);
    await l.db.customStatement('DELETE FROM trash'); // a portable replacement has no bin rows
    await TradingModule(l.db).replace(incoming.rows);
    expect((await repo.deletedFills()).single.canRestore, isFalse);
    await guard.onStartupLocked();
    expect((await repo.load()).fills.containsKey('close'), isFalse);
  });

  test('live/bin id collisions, wallet changes and damaged bin numbers refuse safely', () async {
    await pair();
    final old = await record('close'), saved = await tx((await record('close')).resultTxId!);
    await repo.trashFill(0, expected: old);
    final deleted = await record('close');
    await l.dao.upsertTx(saved);
    expect(await repo.restoreFill(0, expected: deleted), isA<Refused>());
    // Cleanup must never forget retained ownership just to hide a live/bin collision.
    await guard.onStartupLocked();
    expect((await repo.load()).fills.containsKey('close'), isTrue);
    await l.db.customStatement('DELETE FROM txs WHERE id = ?', [saved.id]);
    await l.dao.upsertAccounts([Fx.bank.copyWith(deleted: true)]);
    expect(await repo.restoreFill(0, expected: deleted), isA<Refused>());
    await l.dao.upsertAccounts([Fx.bank]);
    final bad = {...Backup.txJson(saved), 'amount': 1000.5};
    await l.db.customStatement('UPDATE trash SET json = ? WHERE id = ?', [jsonEncode(bad), saved.id]);
    expect(await repo.restoreFill(0, expected: deleted), isA<Refused>());
    expect((await repo.deletedFills()).single.canRestore, isFalse);
  });

  test('stale target, repeat Trash/restore, generation change and edit of deleted fill refuse', () async {
    await pair();
    final old = await record('close');
    await repo.trashFill(0, expected: old);
    final deleted = await record('close'), rows = await TradingModule.readRows(l.db);
    expect(await repo.trashFill(0, expected: old), isA<Refused>());
    expect(await repo.editFill(0, expected: deleted, fill: deleted.fill), isA<Refused>());
    await l.simulateRestore(await l.dao.snapshot());
    expect(await repo.restoreFill(0, expected: deleted), isA<Refused>());
    expect(await TradingModule.readRows(l.db), rows);
    // A real replacement clears the recycle bin; a new generation cannot invent its missing legs.
    expect(await repo.restoreFill(1, expected: deleted), isA<Refused>());
  });

  test('other guard failure after target bin move rolls back records, all money and bin', () async {
    await pair();
    final old = await record('open');
    // Add a second lot so removing the first changes a close result after target moved.
    await add(fx.fill('second-open', Side.buy, '120', quantity: '1', day: 2, seq: 1));
    final savedRows = await TradingModule.readRows(l.db), savedLedger = await l.storedTxs();
    l.store.guards = CompositeGuards([guard, _RefuseEdits()]);
    expect(await repo.trashFill(0, expected: old), isA<Refused>());
    expect(await TradingModule.readRows(l.db), savedRows);
    expect(await l.storedTxs(), savedLedger);
    expect(await l.dao.allTrash(), isEmpty);
  });

  test('restore failure after w.restore rolls back original bin payloads and active ledger', () async {
    await pair();
    await repo.trashFill(0, expected: await record('close'));
    final deleted = await record('close'), open = await record('open');
    await repo.editFill(
      0,
      expected: open,
      fill: open.fill.copyWith(price: ExactDecimal.fromInt(105)),
    );
    final rows = await TradingModule.readRows(l.db), ledger = await l.storedTxs(), bin = await l.dao.allTrash();
    l.store.guards = CompositeGuards([guard, _RefuseEdits()]);
    expect(await repo.restoreFill(0, expected: deleted), isA<Refused>());
    expect(await TradingModule.readRows(l.db), rows);
    expect(await l.storedTxs(), ledger);
    expect({for (final r in await l.dao.allTrash()) r.id: r.json}, {for (final r in bin) r.id: r.json});
  });

  test('orphan cleanup retains a live id collision instead of silently dropping ownership', () async {
    await pair();
    final old = await record('close'), saved = await tx((await record('close')).resultTxId!);
    await repo.trashFill(0, expected: old);
    await l.db.customStatement('DELETE FROM trash');
    await l.dao.upsertTx(saved);
    await guard.onStartupLocked();
    expect((await repo.load()).fills.containsKey(old.id), isTrue);
    expect(repo.deletedFills(), throwsFormatException);
    expect((await TradingModule(l.db).capture()).findings, isNotEmpty);
  });

  test('independent contract ledger legs remain byte-identical through trash and restore', () async {
    await pair();
    final unrelated = fx.fill('unrelated', Side.buy, '90', quantity: '1', day: 5, charges: 11);
    // A separate setup is an independent broker book even with the same instrument.
    const other = TradingSetup(
      id: 'other',
      walletAccountId: 'cash',
      profitCategoryId: 'profit',
      lossCategoryId: 'loss',
      chargesCategoryId: 'charges',
    );
    await repo.recordFill(0, other, unrelated);
    final ids = (await record('unrelated')).ownedTxIds;
    final before = {
      for (final t in await l.storedTxs())
        if (ids.contains(t.id) || t.id == 't1') t.id: t,
    };
    await repo.trashFill(0, expected: await record('close'));
    await repo.restoreFill(0, expected: await record('close'));
    expect({
      for (final t in await l.storedTxs())
        if (ids.contains(t.id) || t.id == 't1') t.id: t,
    }, before);
    await validate();
  });

  test('allocated app startup order preserves existing hooks and runs real trading cleanup', () async {
    await pair();
    await repo.trashFill(0, expected: await record('close'));
    await l.db.customStatement('DELETE FROM trash');
    final events = <String>[];
    final composite = appLedgerGuards(
      investments: _OrderGuard('investments', events),
      more: _OrderGuard('more', events),
      trading: _OrderedTradingGuard(l.db, events, clock: () => now),
    );
    await composite.onStartupLocked();
    expect(events, ['investments', 'more', 'trading']);
    expect((await repo.load()).fills.containsKey('close'), isFalse);
    await add(fx.fill('zero-expired', Side.buy, '90', quantity: '1', day: 6));
    await repo.trashFill(0, expected: await record('zero-expired'));
    now += TradingRepository.retentionMs;
    await composite.onStartupLocked();
    expect((await repo.load()).fills.containsKey('zero-expired'), isFalse);
    expect(events, ['investments', 'more', 'trading', 'investments', 'more', 'trading']);
  });

  test('canonical F5 personal report stays Ready/live-only across whole-fill Trash and restore', () async {
    final model = PersonalReportState.of(l.runtime);
    void listener() {}
    model.state.addListener(listener);
    try {
      await pair();
      Future<PersonalReady> ready() async {
        await l.settle();
        await model.refresh();
        expect(model.state.value, isA<PersonalReady>());
        return model.state.value as PersonalReady;
      }

      final before = await ready(), old = await record('close');
      expect(before.tradingTxIds.containsAll(old.ownedTxIds), isTrue);
      await repo.trashFill(0, expected: old);
      final deleted = await ready();
      expect(deleted.tradingTxIds.intersection(old.ownedTxIds), isEmpty);
      expect(SharedReports.sums(deleted.entries).expense, 100);
      await repo.restoreFill(0, expected: await record('close'));
      final restored = await ready();
      expect(restored.tradingTxIds.containsAll(old.ownedTxIds), isTrue);
      expect(SharedReports.sums(restored.entries).expense, 100);
    } finally {
      model.state.removeListener(listener);
      await model.dispose();
    }
  });
}

class _OrderGuard extends LedgerGuards {
  _OrderGuard(this.label, this.events);
  final String label;
  final List<String> events;
  @override
  Future<void> onStartupLocked() async {
    events.add(label);
  }
}

class _OrderedTradingGuard extends TradingGuards {
  _OrderedTradingGuard(super.db, this.events, {super.clock});
  final List<String> events;
  @override
  Future<void> onStartupLocked() async {
    events.add('trading');
    await super.onStartupLocked();
  }
}
