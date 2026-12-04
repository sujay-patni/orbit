import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, InvestmentRecordRow;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/data/investments_module.dart';
import 'package:orbit/features/investments/domain/investment_guard.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/sip.dart';
import 'package:orbit/features/investments/presentation/investments_guards.dart';
import 'package:orbit/features/investments/presentation/investments_routes.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show Tx;
import 'package:sqlite3/sqlite3.dart';

import '../fixture.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late InvestmentRepository repo;
  late LedgerGuards guards;
  final today = LocalDate(2026, 11, 5);
  final now = today.startOfDayEpochMs;
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('orbit_m3');
    final raw = sqlite3.open('${tmp.path}/orbit.db');
    for (final line in File(
      'test/fixtures/legacy-schema-v13.sql',
    ).readAsLinesSync()) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) {
        raw.execute(line);
      }
    }
    raw.execute('PRAGMA user_version = 13');
    raw.close();
    db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
    await OrbitDao(db).replaceAll(Fixture().data);
    runtime = await OrbitRuntime.create(
      db,
      tmp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
    repo = InvestmentRepository.of(runtime);
    guards = investmentsGuards(runtime);
    await runtime.boundary.mutate(
      () => db.transaction(() => repo.store.save(Fixture().empty)),
    );
  });
  tearDown(() async {
    await repo.dispose();
    await db.close();
    tmp.deleteSync(recursive: true);
  });
  Future<Trade> buy() async => (await repo.recordTrade(
    Fixture.units(TradeSide.buy, now, '10', '100', fee: 50),
  ) as InvestmentSaved).trade!;
  Future<void> locked(Future<void> Function() f) => runtime.boundary.mutate(f);

  test(
    'runtime has one eager repository; loaded lookup resolves the whole trade',
    () async {
      expect(identical(repo, InvestmentRepository.of(runtime)), isTrue);
      expect(investmentEntryRoute(runtime, 'unknown'), isNull);
      final trade = await buy();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.view.value.ready, isTrue);
      expect(
        investmentEntryRoute(runtime, trade.legs.first.txId),
        'investments/trade/${trade.id}',
      );
      expect(
        InvestmentLedger.validate(
          await repo.snapshot(),
          await repo.ledger.snapshot(),
        ),
        isEmpty,
      );
    },
  );
  test('failed trade leaves investment and ledger rows untouched', () async {
    final before = InvestmentCodec.encode(await repo.snapshot());
    expect(
      await repo.recordTrade(Fixture.units(TradeSide.sell, now, '1', '100')),
      isA<InvestmentFailed>(),
    );
    expect(InvestmentCodec.encode(await repo.snapshot()), before);
    expect((await repo.ledger.snapshot()).txs, isEmpty);
  });
  test('a charge on a platform without categories is refused clearly and writes nothing (F2 invariant)', () async {
    final bare = Fixture().empty.copyWith(
      platforms: [Fixture.platform.copyWith(chargesCategoryId: null)],
    );
    await runtime.boundary.mutate(() => db.transaction(() => repo.store.save(bare)));
    final before = InvestmentCodec.encode(await repo.snapshot());
    final result = await repo.recordTrade(Fixture.units(TradeSide.buy, now, '10', '100', fee: 50));
    expect(result, isA<InvestmentFailed>());
    expect((result as InvestmentFailed).reason, contains('charges, gain and loss categories'));
    expect(InvestmentCodec.encode(await repo.snapshot()), before);
    expect((await repo.ledger.snapshot()).txs, isEmpty);
  });
  test(
    'database failure rolls back ledger entries and records together',
    () async {
      await db.customStatement(
        "CREATE TRIGGER refuse_trade BEFORE INSERT ON investment_records WHEN NEW.recordKey LIKE 'trade:%' BEGIN SELECT RAISE(ABORT, 'synthetic refusal'); END",
      );
      await expectLater(buy(), throwsA(anything));
      expect((await repo.ledger.snapshot()).txs, isEmpty);
      expect((await repo.snapshot()).trades, isEmpty);
    },
  );
  test('whole trade delete and restore move every leg atomically', () async {
    final t = await buy();
    expect(await repo.deleteTrade(t.id), isA<InvestmentSaved>());
    expect((await repo.ledger.snapshot()).txs, isEmpty);
    expect(
      (await repo.ledger.allTrash()).map((r) => r.id).toSet(),
      t.legs.map((l) => l.txId).toSet(),
    );
    expect(
      await guards.restoreOnlyAsWhole(),
      t.legs.map((l) => l.txId).toSet(),
    );
    expect(await repo.restoreTrade(t.id), isA<InvestmentSaved>());
    expect(await repo.ledger.allTrash(), isEmpty);
    expect(
      InvestmentLedger.validate(
        await repo.snapshot(),
        await repo.ledger.snapshot(),
      ),
      isEmpty,
    );
  });
  test(
    'generic guard allows notes but refuses money changes and single-leg purge',
    () async {
      final t = await buy();
      final tx = (await repo.ledger.snapshot()).txs.first;
      await locked(() async {
        expect(await guards.trashIssue([tx.id]), InvestmentGuard.deleteMessage);
        expect(
          await guards.entryIssue(SingleEntry(tx.copyWith(note: 'Memo'))),
          isNull,
        );
        expect(
          await guards.bulkIssue([tx.copyWith(amount: tx.amount + 1)]),
          InvestmentGuard.message,
        );
        expect(
          await guards.accountIssue([Fixture.account('wallet', 'USD')]),
          InvestmentGuard.accountMessage,
        );
        expect(await guards.usesCategory('fees'), isTrue);
      });
      await repo.deleteTrade(t.id);
      await locked(() async {
        expect(
          await guards.purgeIssue([t.legs.first.txId]),
          InvestmentGuard.purgeMessage,
        );
        final ids = t.legs.map((l) => l.txId).toList();
        expect(await guards.purgeIssue(ids), isNull);
        await repo.ledger.deleteFromTrash(ids);
        await guards.afterPurge(ids);
      });
      expect((await repo.snapshot()).trades, isEmpty);
    },
  );
  test(
    'cash account changes update all linked money and the trade mapping',
    () async {
      final t = await buy();
      expect(
        await repo.changeCashAccount(t.id, 'bank'),
        isA<InvestmentSaved>(),
      );
      expect((await repo.snapshot()).trades.single.cashAccountId, 'bank');
      expect(
        InvestmentLedger.validate(
          await repo.snapshot(),
          await repo.ledger.snapshot(),
        ),
        isEmpty,
      );
      expect(
        (await repo.ledger.snapshot()).txs.any((t) => t.accountId == 'wallet'),
        isFalse,
      );
    },
  );
  test('instrument kind cannot change after a trade; renaming can', () async {
    await buy();
    expect(
      await repo.saveInstrument(Fixture.stock.copyWith(kind: AssetKind.mf)),
      isA<InvestmentFailed>(),
    );
    expect(
      await repo.saveInstrument(Fixture.stock.copyWith(name: 'Renamed')),
      isNull,
    );
    expect(
      (await repo.snapshot()).instruments.firstWhere((i) => i.id == 'x').name,
      'Renamed',
    );
  });
  test(
    'SIP save catches up once, confirm and reverse keep ledger consistent',
    () async {
      final sip = SipSchedule(
        id: 'sip',
        instrumentId: 'f',
        frequency: SipFrequency.monthly,
        start: today.toString(),
        amountPaise: 10000,
      );
      expect(await repo.saveSip(sip, today), isA<InvestmentSaved>());
      final t = (await repo.snapshot()).trades.single;
      expect(t.confirmed, isFalse);
      expect(
        (await repo.recordDueSips(today) as InvestmentSaved).saleCostPaise,
        0,
      );
      expect(
        await repo.confirmSip(t.id, now, 12000, 50),
        isA<InvestmentSaved>(),
      );
      expect((await repo.snapshot()).trades.single.confirmed, isTrue);
      expect(await repo.reverseSip(t.id), isA<InvestmentSaved>());
      expect((await repo.snapshot()).trades, isEmpty);
      expect((await repo.ledger.snapshot()).txs, isEmpty);
      expect(
        (await repo.recordDueSips(today) as InvestmentSaved).saleCostPaise,
        0,
      );
    },
  );
  test(
    'IPO event lookup handles events and ignores unknown transaction ids',
    () async {
      expect(
        await repo.ipoApply('x', 'wallet', 10000, now),
        isA<InvestmentSaved>(),
      );
      final ipo = (await repo.snapshot()).ipos.single;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        investmentEntryRoute(runtime, ipo.events.first.txId!),
        'investments/ipo/${ipo.id}',
      );
      expect(await repo.ipoRefund(ipo.id, now, 10000), isA<InvestmentSaved>());
      expect(await repo.ipoClose(ipo.id), isA<InvestmentSaved>());
      expect((await repo.snapshot()).ipos.single.closed, isTrue);
    },
  );
  test('empty bin drops only orphaned trashed trades', () async {
    final t = await buy();
    await repo.deleteTrade(t.id);
    await locked(() async {
      await repo.ledger.emptyTrash();
      await guards.afterEmptyTrash();
    });
    expect((await repo.snapshot()).trades, isEmpty);
  });
  test('damaged table publishes attention error rather than an empty portfolio', () async {
    await repo.store.upsert([const InvestmentRecordRow(recordKey: 'platform:p', json: '{}')]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(repo.view.value.ready, isTrue);
    expect(
      repo.view.value.error,
      'Investment records need attention. Restore a backup or contact support.',
    );
    await expectLater(repo.snapshot(), throwsFormatException);
  });
  test(
    'queued commands replan after earlier writes under one boundary',
    () async {
      final results = await Future.wait([buy(), buy()]);
      expect(results.map((t) => t.seq).toSet(), {0, 1});
      expect(
        InvestmentLedger.validate(
          await repo.snapshot(),
          await repo.ledger.snapshot(),
        ),
        isEmpty,
      );
    },
  );

  test('a new holding is saved with its first trade, in one write (F5 D3)', () async {
    const fresh = Instrument(id: 'n', platformId: 'p', name: 'New Co', kind: AssetKind.stock, mode: HoldingMode.units);
    final draft = TradeDraft(
      instrumentId: 'n',
      side: TradeSide.buy,
      at: now,
      quantity: ExactDecimal.parse('3'),
      price: ExactDecimal.parse('10'),
    );
    final saved = await repo.recordTrade(draft, newInstrument: fresh);
    expect(saved, isA<InvestmentSaved>());
    final s = await repo.snapshot();
    expect(s.instruments.where((i) => i.id == 'n').single, fresh);
    expect(s.trades.where((t) => t.instrumentId == 'n'), hasLength(1));
  });

  test('a refused first trade saves no holding; an existing id is refused (F5 D3)', () async {
    const fresh = Instrument(id: 'n', platformId: 'p', name: 'New Co', kind: AssetKind.stock, mode: HoldingMode.units);
    final sell = TradeDraft(
      instrumentId: 'n',
      side: TradeSide.sell,
      at: now,
      quantity: ExactDecimal.parse('3'),
      price: ExactDecimal.parse('10'),
    );
    expect(await repo.recordTrade(sell, newInstrument: fresh), isA<InvestmentFailed>());
    expect((await repo.snapshot()).instruments.any((i) => i.id == 'n'), isFalse);
    final again = await repo.recordTrade(
      Fixture.units(TradeSide.buy, now, '1', '1'),
      newInstrument: Fixture.stock,
    );
    expect((again as InvestmentFailed).reason, 'This holding already exists');
  });

  group('edit a recorded trade (0.6 F5 B1)', () {
    final later = LocalDate(2026, 11, 6).startOfDayEpochMs;
    Future<(Trade, Trade)> buyAndSell() async {
      final b = await buy();
      final s = (await repo.recordTrade(Fixture.units(TradeSide.sell, later, '5', '120')) as InvestmentSaved).trade!;
      return (b, s);
    }

    Future<Map<String, Tx>> txs() async => {for (final t in (await repo.ledger.snapshot()).txs) t.id: t};

    test('editTrade writes the trade and the re-planned sale together; undo puts both back exactly', () async {
      final (b, s) = await buyAndSell();
      final before = InvestmentCodec.encode(await repo.snapshot());
      final ledgerBefore = await txs();
      final r = await repo.editTrade(b.id, Fixture.units(TradeSide.buy, now, '10', '130', fee: 50));
      expect(r, isA<InvestmentEdited>());
      final edited = r as InvestmentEdited;
      expect(edited.replanned.single.sale.id, s.id);
      final snap = await repo.snapshot();
      expect(InvestmentLedger.validate(snap, await repo.ledger.snapshot()), isEmpty);
      final sale = snap.trades.firstWhere((t) => t.id == s.id);
      expect(sale.legs.map((l) => l.role), contains(PostingRole.realisedLoss));
      expect(snap.trades.firstWhere((t) => t.id == b.id).grossPaise, 130000);

      expect(await repo.undoEdit(edited.undo), isA<InvestmentSaved>());
      expect(InvestmentCodec.encode(await repo.snapshot()), before);
      expect(await txs(), ledgerBefore);
    });

    test('undo is refused once the trade has changed again', () async {
      final (b, _) = await buyAndSell();
      final first = await repo.editTrade(b.id, Fixture.units(TradeSide.buy, now, '10', '110', fee: 50));
      await repo.editTrade(b.id, Fixture.units(TradeSide.buy, now, '10', '115', fee: 50));
      final after = InvestmentCodec.encode(await repo.snapshot());
      final undo = await repo.undoEdit((first as InvestmentEdited).undo);
      expect((undo as InvestmentFailed).reason, 'This trade changed again. Edit it instead.');
      expect(InvestmentCodec.encode(await repo.snapshot()), after);
    });

    test('an edit that would over-sell a later sale writes nothing', () async {
      final (b, _) = await buyAndSell();
      final before = InvestmentCodec.encode(await repo.snapshot());
      final ledgerBefore = await txs();
      final r = await repo.editTrade(b.id, Fixture.units(TradeSide.buy, now, '4', '100', fee: 50));
      expect((r as InvestmentFailed).reason, contains('selling more Example than you held then'));
      expect(InvestmentCodec.encode(await repo.snapshot()), before);
      expect(await txs(), ledgerBefore);
    });

    test('the generic entry editor still refuses money changes to an edited trade', () async {
      final t = await buy();
      await repo.editTrade(t.id, Fixture.units(TradeSide.buy, now, '12', '100', fee: 50));
      final s = await repo.snapshot();
      final purchase = (await txs())[s.trades.single.legs.first.txId]!;
      final issue = await InvestmentGuard.bulkIssue(s, [purchase.copyWith(amount: 1)], (id) async => (await txs())[id]);
      expect(issue, InvestmentGuard.message);
    });
  });
}
