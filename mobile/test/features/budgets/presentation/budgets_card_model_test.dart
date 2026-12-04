import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_database.dart' show BudgetRecordRow;
import 'package:orbit/features/budgets/presentation/budgets_home_card.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/shared_money/data/personal_report_state.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

void main() {
  late TestLedger l;
  late BudgetsCardModel model;
  late DateTime now;
  late void Function() day;
  final timers = <Timer>[];
  void listener() {}
  Future<HomeCardReady> ready() async {
    for (var i = 0; i < 100; i++) {
      if (model.state.value is HomeCardReady) {
        return model.state.value as HomeCardReady;
      }
      await l.settle();
    }
    fail('Budget card did not become ready: ${model.state.value}');
  }

  int spending() => ((model.state.value as HomeCardReady).lines.first.value as HomeAmount).minor;
  setUp(() async {
    now = DateTime(2026, 11, 10, 23, 59, 59);
    l = await TestLedger.open(
      data:
          Fx.ledger(
            txs: [
              Fx.tx('old', amount: 1000).copyWith(
                type: TxType.expense,
                date: DateTime(2026, 11, 10).millisecondsSinceEpoch,
              ),
              Fx.tx('new', amount: 2000).copyWith(
                type: TxType.expense,
                date: DateTime(2026, 11, 11).millisecondsSinceEpoch,
              ),
            ],
          ).copyWith(
            budgets: const [
              Budget(id: 'b', categoryId: null, amount: 10000, sortOrder: 0),
            ],
          ),
    );
    l.runtime.settings.value = l.runtime.settings.value.copyWith(
      monthStartDay: 11,
    );
    model = BudgetsCardModel(
      l.runtime,
      now: () => now,
      schedule: (d, cb) {
        day = cb;
        final t = Timer(const Duration(days: 2), () {});
        timers.add(t);
        return t;
      },
    );
  });
  tearDown(() async {
    await model.dispose();
    await PersonalReportState.disposeFor(l.runtime);
    await l.close();
  });
  test(
    'lazy shared model, day/settings/ledger changes and last-listener teardown',
    () async {
      expect(
        identical(
          BudgetsCardModel.of(l.runtime),
          BudgetsCardModel.of(l.runtime),
        ),
        isTrue,
      );
      expect(model.reads, 0);
      expect(model.active, isFalse);
      expect(timers, isEmpty);
      model.state.addListener(listener);
      await ready();
      expect(spending(), 1000);
      now = DateTime(2026, 11, 11, 0, 0, 1);
      day();
      await ready();
      expect(spending(), 2000);
      l.runtime.settings.value = l.runtime.settings.value.copyWith(
        monthStartDay: 1,
      );
      await ready();
      expect(spending(), 3000);
      await l.store.saveBudget(
        const Budget(id: 'b', categoryId: null, amount: 20000, sortOrder: 0),
      );
      await l.settle();
      final updated = await ready();
      expect((updated.lines[1].value as HomeAmountRatio).ofMinor, 20000);
      model.state.removeListener(listener);
      final reads = model.reads;
      await l.settle();
      expect(model.active, isFalse);
      expect(timers.every((t) => !t.isActive), isTrue);
      expect(model.reads, reads);
      await BudgetsCardModel.disposeFor(l.runtime);
    },
  );
  test('corrupt budget records retain known spending but never publish guessed budget figures', () async {
    model.state.addListener(listener);
    await ready();
    await l.runtime.boundary.mutate(
      () => l.db.into(l.db.budgetRecords).insert(const BudgetRecordRow(recordKey: 'bad', json: '{}')),
    );
    await l.settle();
    final card = await ready();
    expect(card.lines.first.value, isA<HomeAmount>());
    expect(card.lines[1].label, 'Budgets unavailable');
    expect(card.attention, isEmpty);
  });
  test('replacement/startup invalidate synchronously and queued stale results cannot publish', () async {
    model.state.addListener(listener);
    await ready();
    final entered = Completer<void>(), unlock = Completer<void>();
    final lock = l.runtime.boundary.mutate(() async {
      entered.complete();
      await unlock.future;
    });
    await entered.future;
    final pending = model.refresh();
    l.runtime.datasetGeneration.value++;
    expect(model.state.value, isA<HomeCardLoading>());
    l.runtime.startup.value = const StartupRecovering();
    expect(model.state.value, isA<HomeCardLoading>());
    unlock.complete();
    await lock;
    await pending;
    await l.settle();
    expect(model.state.value, isA<HomeCardLoading>());
    l.runtime.startup.value = const StartupReady();
    await ready();
    expect(spending(), 1000);
    await l.simulateRestore(Fx.ledger(txs: []));
    await ready();
    expect(
      (model.state.value as HomeCardReady).lines[1].label,
      'No budget yet',
    );
    expect(spending(), 0);
    expect(
      ((model.state.value as HomeCardReady).open as PushRoute).route,
      'budgetSetup',
    );
  });
}
