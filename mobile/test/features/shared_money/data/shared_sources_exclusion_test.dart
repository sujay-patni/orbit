import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/shared_drift_adapter.dart';
import 'package:orbit/features/shared_money/data/shared_module.dart';
import 'package:orbit/features/shared_money/data/shared_repository.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/shared_commands.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

// D7: synthetic runtime evidence on the real adapter and both existing write boundaries.
void main() {
  late TestLedger l;
  late SharedDriftAdapter adapter;
  late Tx claimed, other;
  const party = SharedParty(id: 'friend', name: 'Synthetic friend', kind: PartyKind.person);
  const binding = SourceBinding(kind: SourceKind.splitkaro, accountId: 'cash');
  void observe() {}

  SourceBill bill() => SourceBill(
    id: 'bill',
    source: SourceKind.splitkaro,
    externalId: 'bill',
    kind: BillKind.bill,
    counterpartyId: null,
    title: 'Shared dinner',
    date: LocalDate.fromEpochMs(claimed.date).epochDay,
    currency: 'INR',
    total: claimed.amount,
    paid: 0,
    owed: claimed.amount,
    revision: 1,
    categoryId: 'food',
  );
  SourcesSnapshot claim() => SourcesSnapshot(
    bindings: const [binding],
    bills: [bill()],
    roles: [RoleLink(txId: claimed.id, billId: 'bill', role: EntryRole.ownShare)],
  );
  Future<void> sourceRows(SourcesSnapshot value) =>
      l.runtime.boundary.mutate(() => l.db.transaction(() => SourcesStore(l.db).put(value)));
  SharedChange attach(SharedReady expected, Tx tx) => SharedCommands.attachBill(
    expected.snapshot,
    tx,
    'INR',
    'Dinner',
    {'friend': tx.amount ~/ 2},
    tx.amount - tx.amount ~/ 2,
  );
  SharedChange withNewEntry(SharedReady expected) {
    final first = attach(expected, claimed);
    final created = Fx.tx('new-payment', account: 'bank', amount: 200);
    final second = SharedCommands.attachBill(first.snapshot, created, 'INR', 'Another dinner', const {
      'friend': 100,
    }, 100);
    return SharedChange(second.snapshot, newActual: [created]);
  }

  Future<SharedReady> ready() async {
    await adapter.refresh();
    expect(adapter.repository.state.value, isA<SharedReady>());
    return adapter.repository.state.value as SharedReady;
  }

  Future<void> unchanged(OrbitData before, Map<String, String> sharedBefore) async {
    expect(await l.storedTxs(), before.txs);
    expect(SharedCodec.encode(await adapter.store.snapshot()), sharedBefore);
  }

  Future<void> observedInvalid(Future<void> Function() change) async {
    final invalid = Completer<void>();
    void changed() {
      if (adapter.repository.state.value is SharedInvalid && !invalid.isCompleted) invalid.complete();
    }

    adapter.repository.state.addListener(changed);
    try {
      await change();
      // No refresh call here: this must be driven by shared_source_records table observation alone.
      await invalid.future.timeout(const Duration(seconds: 3));
    } finally {
      adapter.repository.state.removeListener(changed);
    }
  }

  setUp(() async {
    claimed = Fx.tx('claimed');
    other = Fx.tx('other', account: 'bank', amount: 200);
    l = await TestLedger.open(data: Fx.ledger(txs: [claimed, other]));
    l.store.guards = CompositeGuards([SourcesGuards(l.db)]);
    adapter = SharedDriftAdapter.of(l.runtime);
    await l.runtime.boundary.mutate(
      () => l.db.transaction(() => adapter.store.put(const SharedSnapshot(parties: [party]))),
    );
    adapter.repository.state.addListener(observe);
    await ready();
  });
  tearDown(() async {
    await adapter.dispose();
    await l.close();
  });

  test('fresh unavailable IDs include sources AND trash; an unowned entry is still allowed', () async {
    await sourceRows(claim());
    await l.store.deleteTx('other');
    final result = await adapter.repository.transaction((tx) async {
      expect(await tx.unavailableTxIds(), {'claimed', 'other'});
      return const SharedSaved();
    });
    expect(result, isA<SharedSaved>());
    // Preserve source exclusion, but use a third live ordinary entry rather than the trashed one.
    await l.runtime.boundary.mutate(() => l.db.transaction(() => l.dao.upsertTx(Fx.tx('free', account: 'bank'))));
    final expected = await ready();
    final free = (await l.storedTxs()).singleWhere((t) => t.id == 'free');
    expect(await adapter.submit(expected, attach(expected, free)), isA<SharedSaved>());
    expect((await adapter.store.snapshot()).items.single.sourceTxId, 'free');
  });

  test('source-owned adoption is refused before any candidate ledger/shared writes', () async {
    await sourceRows(claim());
    final expected = await ready();
    final before = await l.dao.snapshot();
    final sharedBefore = SharedCodec.encode(expected.snapshot);
    final result = await adapter.submit(expected, withNewEntry(expected));
    expect(result, isA<SharedFailed>());
    expect((result as SharedFailed).message, contains('managed by another feature'));
    await unchanged(before, sharedBefore);
    expect((await SourcesStore(l.db).snapshot()).linkedTxIds, {'claimed'});
  });

  test('an old form is refused after source-only claim with identical ledger and shared revision', () async {
    final expected = await ready();
    final before = await l.dao.snapshot();
    final sharedBefore = SharedCodec.encode(expected.snapshot);
    await sourceRows(claim());
    expect(sameLedgerReferences(await l.dao.snapshot(), expected.ledger), isTrue);
    expect(SharedCodec.encode(await adapter.store.snapshot()), expected.revision);
    expect(await adapter.submit(expected, withNewEntry(expected)), isA<SharedFailed>());
    await unchanged(before, sharedBefore);
  });

  test('source-only collision invalidates observed SharedReady without a ledger edit', () async {
    final expected = await ready();
    expect(await adapter.submit(expected, attach(expected, claimed)), isA<SharedSaved>());
    final before = await l.dao.snapshot();
    await observedInvalid(() => sourceRows(claim()));
    expect(await l.storedTxs(), before.txs);
    expect(adapter.repository.state.value, isA<SharedInvalid>());
  });

  test('malformed source reads invalidate observation and refuse stale saves without writes', () async {
    final expected = await ready();
    final before = await l.dao.snapshot();
    final sharedBefore = SharedCodec.encode(expected.snapshot);
    await observedInvalid(
      () => l.runtime.boundary.mutate(() => l.db.transaction(() => SourcesStore(l.db).replaceRows({'bill:bad': '{'}))),
    );
    final result = await adapter.submit(expected, withNewEntry(expected));
    expect(result, isA<SharedFailed>());
    await unchanged(before, sharedBefore);
    final repaired = Completer<void>();
    void changed() {
      if (adapter.repository.state.value is SharedReady && !repaired.isCompleted) repaired.complete();
    }

    adapter.repository.state.addListener(changed);
    try {
      await sourceRows(SourcesSnapshot.empty);
      await repaired.future.timeout(const Duration(seconds: 3));
    } finally {
      adapter.repository.state.removeListener(changed);
    }
  });

  test('existing source writer still refuses an entry already owned by legacy SharedRepository', () async {
    await sourceRows(const SourcesSnapshot(bindings: [binding]));
    final expected = await ready();
    expect(await adapter.submit(expected, attach(expected, claimed)), isA<SharedSaved>());
    final before = await l.dao.snapshot();
    final sharedBefore = SharedCodec.encode(await adapter.store.snapshot());
    final result = await SourcesRepository(
      l.store,
    ).applyBill(0, bill(), adopt: {EntryRole.ownShare: claimed.id}, expectedUpdatedAt: {claimed.id: claimed.updatedAt});
    expect(result, isA<Refused>());
    await unchanged(before, sharedBefore);
    expect((await SourcesStore(l.db).snapshot()).roles, isEmpty);
  });
}
