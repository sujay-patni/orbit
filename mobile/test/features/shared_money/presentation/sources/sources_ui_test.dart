import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/personal_report_state.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../../support/ledger_fixture.dart';

const sk = Account(id: 'sk', name: 'Splitkaro account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);
const borrow = Account(
  id: 'borrow',
  name: 'Borrow account',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 3,
);
const friend = Counterparty(id: 'sk-person', name: 'Same name');
const borrower = Counterparty(id: 'borrow-person', name: 'Same name');

void main() {
  late TestLedger l;
  late SourcesUiAdapter model;
  void listen() {}
  Future<SourcesUiReady> ready() async {
    await l.settle();
    await model.refresh();
    expect(model.state.value, isA<SourcesUiReady>());
    return model.state.value as SourcesUiReady;
  }

  Future<void> setup(SourceKind source, String account, Counterparty person) async {
    final read = await ready();
    expect(await SourcesUiActions.setup(l.store, read.generation, read.token, source, account, person: person), isNull);
  }

  setUp(() async {
    final base = Fx.ledger(
      txs: [Fx.tx('older', type: TxType.income, category: null, account: 'sk', amount: 10000)],
    );
    l = await TestLedger.open(data: base.copyWith(accounts: [...base.accounts, sk, borrow]));
    l.store.guards = CompositeGuards([SourcesGuards(l.db)]);
    model = SourcesUiAdapter.of(l.runtime);
    model.state.addListener(listen);
  });
  tearDown(() async {
    await PersonalReportState.disposeFor(l.runtime);
    await model.dispose();
    await l.close();
  });
  SourceBill bill(String id, SourceKind source, String person, BillKind kind, int paid, int owed) =>
      SourcesEngine.manual(
        id: id,
        source: source,
        kind: kind,
        counterpartyId: person,
        title: id,
        date: LocalDate.fromEpochMs(Fx.now).epochDay,
        currency: 'INR',
        paid: paid,
        owed: owed,
        total: kind == BillKind.bill ? paid : null,
        categoryId: kind == BillKind.bill ? 'food' : null,
        bankAccountId: 'bank',
      );
  Future<AtomicResult> record(SourceBill bill) async {
    final read = await ready();
    return SourcesUiActions.record(l.store, read.generation, read.token, bill);
  }

  test(
    'offline setup, I paid, retry and two receipts keep one own share and canonical Unassigned; Borrow stays separate',
    () async {
      final accounts = (await l.dao.snapshot()).accounts;
      await setup(SourceKind.splitkaro, 'sk', friend);
      await setup(SourceKind.borrow, 'borrow', borrower);
      expect((await l.dao.snapshot()).accounts, accounts); // No opening balance or account mutation invented.
      final first = await ready();
      expect(first.reconciliations[SourceKind.splitkaro]!.unassigned, 10000);
      final purchase = bill('dinner', SourceKind.splitkaro, friend.id, BillKind.bill, 300000, 100000);
      expect(await SourcesUiActions.record(l.store, first.generation, first.token, purchase), isA<Saved>());
      expect(await SourcesUiActions.record(l.store, first.generation, first.token, purchase), isA<AlreadySaved>());
      for (final id in ['receipt1', 'receipt2']) {
        expect(await record(bill(id, SourceKind.splitkaro, friend.id, BillKind.money, 0, 100000)), isA<Saved>());
      }
      expect(await record(bill('loan', SourceKind.borrow, borrower.id, BillKind.money, 500000, 0)), isA<Saved>());
      expect(await record(bill('return', SourceKind.borrow, borrower.id, BillKind.money, 0, 100000)), isA<Saved>());
      final current = await ready();
      expect(current.reconciliations[SourceKind.splitkaro]!.unassigned, 10000);
      expect(current.reconciliations[SourceKind.splitkaro]!.assigned, 0);
      expect(current.balances.single.amount, 400000);
      expect(current.balances.single.source, SourceKind.borrow);
      expect(current.snapshot.people, hasLength(2)); // Identical names never merge people.
      expect(balanceBefore(current.ledger.txs, 'bank', 9223372036854775807), -500000);
      final report = PersonalReportState.of(l.runtime);
      report.state.addListener(listen);
      await report.refresh();
      final personal = report.state.value as PersonalReady;
      expect(SharedReports.sums(personal.entries).expense, 100000);
      final own = personal.entries.singleWhere((e) => e.flow.expense != 0);
      expect(own.itemId, 'dinner');
      expect(own.sourceTxId, current.snapshot.rolesOf('dinner').singleWhere((r) => r.role == EntryRole.ownShare).txId);
      expect(own.id, 'actual:${own.sourceTxId}');
      report.state.removeListener(listen);
    },
  );

  test(
    'source-only stale setup/manual and dataset replacement refuse without losing original operation identity',
    () async {
      await setup(SourceKind.splitkaro, 'sk', friend);
      final old = await ready();
      final purchase = bill('stable-operation', SourceKind.splitkaro, friend.id, BillKind.bill, 300000, 100000);
      await setup(SourceKind.borrow, 'borrow', borrower);
      final before = await l.dao.snapshot();
      expect(
        (await SourcesUiActions.record(l.store, old.generation, old.token, purchase) as Refused).message,
        SourcesUiActions.changed,
      );
      expect(
        await SourcesUiActions.setup(
          l.store,
          old.generation,
          old.token,
          SourceKind.splitkaro,
          'sk',
          person: const Counterparty(id: 'later', name: 'Later'),
        ),
        SourcesUiActions.changed,
      );
      expect((await l.dao.snapshot()).txs, before.txs);
      expect((await SourcesStore(l.db).snapshot()).bills, isEmpty);
      final fresh = await ready();
      await l.simulateRestore(before);
      expect(
        (await SourcesUiActions.record(l.store, fresh.generation, fresh.token, purchase) as Refused).message,
        LedgerStore.replacedMessage,
      );
      expect((await SourcesStore(l.db).snapshot()).bills, isEmpty);
    },
  );

  test('an orphan source with no bills can be reviewed and repaired explicitly', () async {
    await ready();
    await l.runtime.boundary.mutate(
      () => l.db.transaction(
        () => SourcesStore(l.db).put(
          const SourcesSnapshot(
            bindings: [SourceBinding(kind: SourceKind.splitkaro, accountId: 'missing-account')],
          ),
        ),
      ),
    );
    final before = await ready();
    expect(before.snapshot.accountOf(SourceKind.splitkaro), 'missing-account');
    expect(before.reconciliations, isNot(contains(SourceKind.splitkaro)));
    final repository = SourcesRepository(l.store);
    final (result, account) = await repository.createSourceAccount(
      before.generation,
      SourceKind.splitkaro,
      currency: 'INR',
      expectedBinding: 'missing-account',
    );
    expect(result, isA<Saved>());
    expect((await ready()).snapshot.accountOf(SourceKind.splitkaro), account?.id);
  });

  test('empty, loading and damaged reads stay distinct and original source tokens survive repair', () async {
    expect((await ready()).snapshot, SourcesSnapshot.empty);
    await setup(SourceKind.borrow, 'borrow', borrower);
    final token = (await ready()).token;
    await l.runtime.boundary.mutate(() => l.db.transaction(() => SourcesStore(l.db).replaceRows({'bad': '{'})));
    await l.settle();
    await model.refresh();
    expect(model.state.value, isA<SourcesUnavailable>());
    await l.runtime.boundary.mutate(
      () => l.db.transaction(
        () => SourcesStore(l.db).put(
          const SourcesSnapshot(
            bindings: [SourceBinding(kind: SourceKind.borrow, accountId: 'borrow')],
            counterparties: [borrower],
          ),
        ),
      ),
    );
    expect((await ready()).token, token);
    model.state.removeListener(listen);
    expect(model.state.value, isA<SourcesLoading>());
  });
}
