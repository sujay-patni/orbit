import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/trading/data/trading_guard.dart';
import 'package:orbit/features/trading/data/trading_repository.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';

import '../../../support/ledger_fixture.dart';
import 'trading_records_test.dart' as fx;

void main() {
  late TestLedger l;
  late TradingRepository repo;
  setUp(() async {
    l = await TestLedger.open(data: Fx.ledger(categories: fx.categories));
    l.store.guards = CompositeGuards([TradingGuards(l.db)]);
    repo = TradingRepository(l.store);
  });
  tearDown(() => l.close());
  test('setup persistence is generation checked, exact observed and unused only', () async {
    expect(await repo.saveSetup(1, fx.setup), isA<Refused>());
    expect((await repo.load()).setups, isEmpty);
    expect(await repo.saveSetup(0, fx.setup), isA<Saved>());
    const changed = TradingSetup(
      id: 'broker',
      walletAccountId: 'cash',
      profitCategoryId: 'profit',
      lossCategoryId: 'loss',
      chargesCategoryId: 'charges',
    );
    expect(await repo.saveSetup(0, changed), isA<Refused>());
    expect(await repo.saveSetup(0, changed, expected: fx.setup), isA<Saved>());
    expect(await repo.saveSetup(0, fx.setup, expected: fx.setup), isA<Refused>());
    expect(await repo.recordFill(0, changed, fx.fill('buy', Side.buy, '100')), isA<Saved>());
    expect(await repo.saveSetup(0, fx.setup, expected: changed), isA<Refused>());
    final read = await repo.readScreen();
    expect(read.snapshot.setups['broker']!.walletAccountId, 'cash');
    expect(read.snapshot.activeFills.single.id, 'buy');
    expect(read.generation, 0);
  });
  test('invalid categories refuse atomically and queued screen read respects readiness', () async {
    const bad = TradingSetup(
      id: 'bad',
      walletAccountId: 'bank',
      profitCategoryId: 'loss',
      lossCategoryId: 'profit',
      chargesCategoryId: 'charges',
    );
    expect(await repo.saveSetup(0, bad), isA<Refused>());
    expect((await repo.load()).records, isEmpty);
    final started = Completer<void>(), release = Completer<void>();
    final held = l.runtime.boundary.mutate(() async {
      started.complete();
      await release.future;
    });
    await started.future;
    final read = repo.readScreen();
    final expectation = expectLater(read, throwsFormatException);
    l.runtime.startup.value = const StartupRecovering();
    release.complete();
    await held;
    await expectation;
    l.runtime.startup.value = const StartupReady();
    expect((await repo.readScreen()).snapshot.setups, isEmpty);
  });
}
