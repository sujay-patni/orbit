import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/budgets/presentation/budget_data.dart';
import 'package:orbit/features/investments/data/investment_legs.dart';
import 'package:orbit/features/review/data/monthly_review_engine.dart';
import 'package:orbit/features/review/data/review_sources.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/shared_money/data/personal_report_state.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/trading/data/trading_guard.dart';
import 'package:orbit/features/trading/data/trading_records.dart';
import 'package:orbit/features/trading/data/trading_repository.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

import '../../../support/ledger_fixture.dart';

void main() {
  late TestLedger l;
  late PersonalReportState model;
  final changes = <PersonalReport>[];
  void listen() => changes.add(model.state.value);
  Future<PersonalReady> ready() async {
    await l.settle();
    await model.refresh();
    expect(model.state.value, isA<PersonalReady>(), reason: '${model.state.value}');
    return model.state.value as PersonalReady;
  }

  setUp(() async {
    l = await TestLedger.open();
    l.store.guards = CompositeGuards([SourcesGuards(l.db), TradingGuards(l.db)]);
    model = PersonalReportState.of(l.runtime);
    changes.clear();
  });
  tearDown(() async {
    await model.dispose();
    await l.close();
  });

  test('one copy, zero reads before observation, starts once and stops after the last listener', () async {
    expect(PersonalReportState.of(l.runtime), same(model));
    expect(model.reads, 0);
    await model.refresh();
    expect(model.reads, 0);
    model.state.addListener(listen);
    final r = await ready();
    expect(SharedReports.sums(r.entries).expense, 100);
    expect(model.active, isTrue);
    void second() {}
    model.state.addListener(second);
    model.state.removeListener(listen);
    expect(model.active, isTrue);
    model.state.removeListener(second);
    expect(model.active, isFalse);
    final before = model.reads;
    await l.runtime.boundary.mutate(() => l.dao.upsertTx(Fx.tx('inactive')));
    await l.settle();
    expect(model.reads, before);
    expect(model.state.value, isA<PersonalLoading>());
    model.state.addListener(listen);
    expect(SharedReports.sums((await ready()).entries).expense, 200);
  });

  test('restore invalidates immediately, and frames from the previous dataset are refused', () async {
    model.state.addListener(listen);
    await ready();
    final oldFrame = l.store.state;
    await l.simulateRestore(Fx.ledger(txs: [Fx.tx('new', amount: 700)]));
    final r = await ready();
    expect(r.generation, 1);
    expect(r.entries.single.sourceTxId, 'new');
    expect(SharedReports.sums(r.entries).expense, 700);
    expect(changes.any((s) => s is PersonalLoading), isTrue);
    expect(model.forLedger(oldFrame), isA<PersonalLoading>());
    expect(model.forLedger(l.store.state), isA<PersonalReady>());
  });

  test('startup failure/recovery, bad owner rows and repair never reuse a ready total', () async {
    model.state.addListener(listen);
    await ready();
    l.runtime.startup.value = const StartupRecoveryFailed('synthetic');
    expect(model.state.value, isA<PersonalUnavailable>());
    l.runtime.startup.value = const StartupReady();
    await ready();
    for (final table in ['shared_records', 'shared_source_records', 'investment_records', 'trading_records']) {
      await l.runtime.boundary.mutate(
        () => l.db.customStatement('INSERT INTO $table (recordKey, json) VALUES (?, ?)', ['bad', '{']),
      );
      await model.refresh();
      expect(model.state.value, isA<PersonalUnavailable>(), reason: table);
      await l.runtime.boundary.mutate(() => l.db.customStatement('DELETE FROM $table WHERE recordKey = ?', ['bad']));
      await ready();
    }
  });

  test('in-flight reads cannot publish after stop or generation replacement', () async {
    final lock = Completer<void>();
    final entered = Completer<void>();
    final write = l.runtime.boundary.mutate(() async {
      entered.complete();
      await lock.future;
    });
    await entered.future;
    model.state.addListener(listen);
    model.state.removeListener(listen);
    l.runtime.datasetGeneration.value++;
    lock.complete();
    await write;
    await l.settle();
    expect(model.state.value, isA<PersonalLoading>());
    expect(changes.whereType<PersonalReady>(), isEmpty);
    model.state.addListener(listen);
    expect((await ready()).generation, 1);
  });

  test('source own share counted once; transfer keeps original date and private month metadata is preserved', () async {
    const sw = Account(id: 'sw', name: 'Shared source', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);
    await l.simulateRestore(Fx.ledger(txs: []).copyWith(accounts: [Fx.cash, Fx.bank, sw]));
    var id = 0;
    final repo = SourcesRepository(l.store, newId: () => 'shared${++id}', clock: () => Fx.now);
    await repo.saveRecords(
      1,
      (s) => s.copyWith(
        bindings: const [SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
      ),
    );
    final day = LocalDate.fromEpochMs(Fx.now).epochDay - 1;
    final private = LocalDate(2026, 10, 31);
    await repo.applyBill(
      1,
      SourceBill(
        id: 'bill',
        source: SourceKind.splitwise,
        externalId: 'remote',
        kind: BillKind.bill,
        counterpartyId: null,
        title: 'Dinner',
        date: day,
        privateDate: private.epochDay,
        currency: 'INR',
        total: 300000,
        paid: 300000,
        owed: 100000,
        revision: 1,
        remoteVersion: 'v1',
        bankAccountId: 'bank',
        categoryId: 'food',
      ),
    );
    model.state.addListener(listen);
    final r = await ready();
    expect(SharedReports.sums(r.entries).expense, 100000);
    expect(SharedReports.sums(r.entries).income, 0);
    final share = r.entries.singleWhere((e) => e.flow.expense != 0);
    expect(
      (share.source, share.date, share.originalDate, share.createdAt, share.addedLate),
      ('splitwise', private.startOfDayEpochMs, LocalDate.ofEpochDay(day).startOfDayEpochMs, Fx.now, true),
    );
    final transfer = r.entries.singleWhere((e) => e.flow.expense == 0);
    expect((transfer.date, transfer.originalDate), (LocalDate.ofEpochDay(day).startOfDayEpochMs, null));
  });

  test('full budget/balance context updates and old budget frames are refused', () async {
    const budget = Budget(id: 'b', categoryId: null, amount: 1000, sortOrder: 0);
    await l.simulateRestore(Fx.ledger().copyWith(budgets: [budget]));
    model.state.addListener(listen);
    final first = await ready();
    expect(first.ledger!.budgets, [budget]);
    expect(first.ledger!.balances, balances(first.ledger!.txs));
    final old = first.ledger!;
    await l.runtime.boundary.mutate(
      () => l.dao.upsertBudget(const Budget(id: 'b', categoryId: null, amount: 2000, sortOrder: 0)),
    );
    final next = await ready();
    expect(next.ledger!.budgets.single.amount, 2000);
    expect(model.forLedger(old), isA<PersonalLoading>());
    final oldSettingsFrame = next.ledger!;
    l.runtime.settings.value = l.runtime.settings.value.copyWith(
      cardDisplay: Settings.cardLumpSum,
      weekStart: DateTime.sunday,
    );
    expect(model.state.value, isA<PersonalLoading>());
    final withSettings = await ready();
    expect(withSettings.ledger!.settings.cardDisplay, Settings.cardLumpSum);
    expect(model.forLedger(oldSettingsFrame), isA<PersonalLoading>());
    expect(model.forLedger(l.store.state), isA<PersonalReady>());
  });

  test('F2 canonical exclusion facts apply to Ledger budgets, and loading owners block every basis', () async {
    const setup = TradingSetup(
      id: 'broker',
      walletAccountId: 'bank',
      profitCategoryId: 'profit',
      lossCategoryId: 'loss',
      chargesCategoryId: 'charges',
    );
    const cats = [
      Fx.food,
      Category(id: 'profit', name: 'Profit', type: TxType.income, parentId: null, sortOrder: 1, archived: false),
      Category(id: 'loss', name: 'Loss', type: TxType.expense, parentId: null, sortOrder: 2, archived: false),
      Category(id: 'charges', name: 'Charges', type: TxType.expense, parentId: null, sortOrder: 3, archived: false),
    ];
    await l.simulateRestore(
      Fx.ledger(categories: cats)
          .copyWith(budgets: const [Budget(id: 'b', categoryId: null, amount: 1000, sortOrder: 0)]),
    );
    final repo = TradingRepository(l.store, clock: () => Fx.now);
    Fill fill(String id, Side side, int price, int at) => Fill(
      id: id,
      contract: Contract.equity('SYNTHETIC'),
      side: side,
      product: Product.intraday,
      quantity: ExactDecimal.one,
      price: ExactDecimal.fromInt(price),
      at: at,
      seq: 0,
      charges: Charges(25),
    );
    expect(await repo.recordFill(1, setup, fill('buy', Side.buy, 100, Fx.now)), isA<Saved>());
    expect(await repo.recordFill(1, setup, fill('sell', Side.sell, 110, Fx.now + 1000)), isA<Saved>());
    model.state.addListener(listen);
    final r = await ready();
    expect(r.excludedTxIds, TradingRecords.ownedTxIds(await repo.load()));
    expect(r.excludedTxIds, hasLength(3));
    expect(SharedReports.sums(r.entries).expense, 100);
    final review = MonthlyReviewEngine.build(
      YearMonth(2026, 11),
      ReviewInputs(
        ledger: r.ledger!,
        personal: r,
        legs: ReviewSources.legsFromPersonal(r, ledger: r.ledger!),
        goals: null,
        budgets: const BudgetsUnavailable('Not under test.'),
        asOf: LocalDate(2026, 11, 16),
      ),
    ) as ReviewBuilt;
    final separate = (review.review.investments as SectionReady<InvestmentsSummary>).value;
    expect(separate.byKind[LeftOutKind.trading]!.minor, 950);
    expect((review.review.summary as SectionReady<ReviewSummary>).value.spending.minor, 100);
    final data = budgetDataFrom(
      ledger: r.ledger!,
      personal: r,
      legs: InvestmentLegsReady(InvestmentLegs.empty),
      records: BudgetRecords.empty,
    ) as BudgetDataReady;
    expect(data.engine.summaries(LocalDate.fromEpochMs(Fx.now)).single.used, 100);
    expect(
      budgetDataFrom(
        ledger: r.ledger!,
        personal: const PersonalLoading(),
        legs: InvestmentLegsReady(InvestmentLegs.empty),
        records: BudgetRecords.empty,
      ),
      isA<BudgetDataLoading>(),
    );
  });
}
