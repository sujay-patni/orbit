import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart' show RestoreReceipt;
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Tests restore orchestration with fake storage. Verify real
/// journal/fsync/database crash recovery (see the runtime tests).
OrbitData data(String id) => OrbitData(
  groups: const [AccountGroup(id: 'g', name: 'Synthetic group', kind: GroupKind.bank, sortOrder: 0)],
  accounts: const [
    Account(id: 'a', name: 'Synthetic account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0),
  ],
  categories: const [],
  txs: [Tx(id: id, type: TxType.income, date: 1000, accountId: 'a', amount: 100, createdAt: 1, updatedAt: 1)],
  recurring: const [],
  currencies: const [Currency(code: 'INR', name: 'Rupee', symbol: 'INR ', rate: 1, main: true)],
);
RestoreSnapshot snapshot(String id, [Settings settings = const Settings()]) => RestoreSnapshot(data(id), settings, 0);
RestoreCandidate candidate([String id = 'incoming']) => RestoreCandidate('Synthetic backup', snapshot(id), true);

class FakeStorage implements RestoreStorage {
  @override
  final boundary = RestoreMutationBoundary();
  RestoreSnapshot current = snapshot('baseline');
  RestoreSnapshot? staged, undo;
  RestoreReceipt? receipt, oldReceipt;
  bool failSettings = false, failRollback = false, failEffects = false, race = false, rolledBack = false;
  int stageCount = 0, expansionCount = 0;
  String cutoff = 'fixed-zone-date';
  Completer<void>? stageEntered, continueStage;

  @override
  Future<RestoreSnapshot> capture() async => current;
  @override
  Future<EffectiveRestore> expand(RestoreSnapshot candidate) async {
    expansionCount++;
    return EffectiveRestore(candidate, 0, cutoff);
  }

  @override
  String cutoffIdentity(Settings settings) => cutoff;
  @override
  Map<String, int> ledgerBalances(OrbitData data) => {'a': 100};
  @override
  List<Finding> moduleFindings(RestoreModuleSnapshot module, OrbitData data) => module.findings;
  @override
  Future<RestoreJournalHandle> stage(String operationId, RestoreSnapshot baseline, RestoreSnapshot incoming) async {
    stageCount++;
    staged = baseline;
    oldReceipt = receipt;
    stageEntered?.complete();
    await continueStage?.future;
    return RestoreJournalHandle(operationId);
  }

  @override
  Future<bool> replaceIfUnchanged(String expectedFingerprint, RestoreSnapshot incoming, RestoreReceipt receipt) async {
    if (race) current = snapshot('racing-edit');
    if (RestorePreviewService.fingerprint(current) != expectedFingerprint) return false;
    current = incoming;
    this.receipt = receipt;
    return true;
  }

  @override
  Future<void> savePortableSettings(Settings settings) async {
    if (failSettings) throw StateError('synthetic write failure');
  }

  @override
  Future<void> rollback(RestoreJournalHandle journal) async {
    if (failRollback) throw StateError('synthetic rollback failure');
    current = staged!;
    receipt = oldReceipt;
    staged = null;
    rolledBack = true;
  }

  @override
  Future<void> discardUnapplied(RestoreJournalHandle journal) async => staged = null;
  @override
  Future<void> afterReplacement(String operationId) async {
    if (failEffects) throw StateError('synthetic side effect failure');
  }

  @override
  Future<void> complete(RestoreJournalHandle journal) async {
    undo = staged;
    staged = null;
  }

  @override
  Future<void> recoverBeforeStartup() => throw StateError('Real startup recovery is not under test');
}

void main() {
  test('prepare and cancel are non-mutating', () async {
    final storage = FakeStorage(), coordinator = RestoreCoordinator(storage);
    final before = storage.current;
    final p = await coordinator.prepare(candidate());
    coordinator.discard(p.token);
    expect(storage.current, same(before));
    expect(storage.stageCount, 0);
    expect(storage.undo, isNull);
    expect(await coordinator.commit(p.token), isA<RestoreBlocked>());
  });

  test('settings-only edit invalidates the preview before staging', () async {
    final storage = FakeStorage(), coordinator = RestoreCoordinator(storage);
    final p = await coordinator.prepare(candidate());
    storage.current = snapshot('baseline', const Settings(carryOver: true));
    expect(await coordinator.commit(p.token), isA<RestoreStale>());
    expect(storage.stageCount, 0);
  });

  test('final transaction race keeps newer data and previous undo', () async {
    final storage = FakeStorage(), priorUndo = snapshot('prior-undo');
    storage.undo = priorUndo;
    final coordinator = RestoreCoordinator(storage);
    final p = await coordinator.prepare(candidate());
    storage.race = true;
    expect(await coordinator.commit(p.token), isA<RestoreStale>());
    expect(storage.current.data.txs.single.id, 'racing-edit');
    expect(storage.undo, same(priorUndo));
    expect(storage.staged, isNull);
  });

  test('successful replacement is single-use and promotes the baseline undo', () async {
    final storage = FakeStorage(), before = storage.current, coordinator = RestoreCoordinator(storage);
    final p = await coordinator.prepare(candidate());
    expect(await coordinator.commit(p.token), isA<RestoreSuccess>());
    expect(storage.current.data.txs.single.id, 'incoming');
    expect(storage.undo, same(before));
    expect(storage.receipt, isNotNull);
    expect(await coordinator.commit(p.token), isA<RestoreBlocked>());
    expect(storage.stageCount, 1);
  });

  test('settings failure restores the baseline and keeps the previous undo', () async {
    final storage = FakeStorage(), before = storage.current;
    storage
      ..undo = snapshot('old-undo')
      ..failSettings = true;
    final coordinator = RestoreCoordinator(storage);
    final p = await coordinator.prepare(candidate());
    expect(await coordinator.commit(p.token), isA<RestoreFailed>());
    expect(storage.current, same(before));
    expect(storage.undo!.data.txs.single.id, 'old-undo');
    expect(storage.rolledBack, isTrue);
    expect(storage.receipt, isNull);
  });

  test('failed rollback gates the ledger instead of claiming no change', () async {
    final storage = FakeStorage()
      ..failSettings = true
      ..failRollback = true;
    final coordinator = RestoreCoordinator(storage);
    final p = await coordinator.prepare(candidate());
    expect(await coordinator.commit(p.token), isA<RestoreRecoveryRequired>());
    expect(storage.staged, isNotNull);
  });

  test('failed side effect leaves the journal for startup replay', () async {
    final storage = FakeStorage()..failEffects = true;
    final coordinator = RestoreCoordinator(storage);
    final p = await coordinator.prepare(candidate());
    expect(await coordinator.commit(p.token), isA<RestoreRecoveryRequired>());
    expect(storage.current.data.txs.single.id, 'incoming');
    expect(storage.staged, isNotNull);
    expect(storage.rolledBack, isFalse);
  });

  test('cutoff change requires a fresh preview', () async {
    final storage = FakeStorage(), coordinator = RestoreCoordinator(storage);
    final p = await coordinator.prepare(candidate());
    storage.cutoff = 'next-day';
    expect(await coordinator.commit(p.token), isA<RestoreStale>());
    expect(storage.stageCount, 0);
    final refreshed = await coordinator.refresh(p.token);
    expect(storage.expansionCount, 2);
    expect(await coordinator.commit(refreshed.token), isA<RestoreSuccess>());
  });

  test('invalid raw input never runs the recurring planner', () async {
    final storage = FakeStorage(), coordinator = RestoreCoordinator(storage);
    final d = data('incoming');
    final input = RestoreCandidate(
      'Synthetic backup',
      RestoreSnapshot(
        OrbitData(
          groups: d.groups,
          accounts: const [],
          categories: d.categories,
          txs: d.txs,
          recurring: d.recurring,
          currencies: d.currencies,
        ),
        const Settings(),
        0,
      ),
      true,
    );
    final p = await coordinator.prepare(input);
    expect(p.preview.canReplace, isFalse);
    expect(storage.expansionCount, 0);
    expect(await coordinator.commit(p.token), isA<RestoreBlocked>());
  });

  test('caller list mutation cannot change the prepared candidate', () async {
    final storage = FakeStorage(), coordinator = RestoreCoordinator(storage);
    final d = data('incoming');
    final mutableTxs = [...d.txs];
    final p = await coordinator.prepare(
      RestoreCandidate(
        'Synthetic backup',
        RestoreSnapshot(
          OrbitData(
            groups: d.groups,
            accounts: d.accounts,
            categories: d.categories,
            txs: mutableTxs,
            recurring: d.recurring,
            currencies: d.currencies,
          ),
          const Settings(),
          0,
        ),
        true,
      ),
    );
    mutableTxs.clear();
    expect(await coordinator.commit(p.token), isA<RestoreSuccess>());
    expect(storage.current.data.txs.single.id, 'incoming');
  });

  test('once staged, the replacement runs to completion even if the caller stops waiting', () async {
    final storage = FakeStorage()
      ..stageEntered = Completer()
      ..continueStage = Completer();
    final coordinator = RestoreCoordinator(storage);
    final p = await coordinator.prepare(candidate());
    final commit = coordinator.commit(p.token); // caller abandons this future
    await storage.stageEntered!.future;
    storage.continueStage!.complete();
    await commit;
    expect(storage.current.data.txs.single.id, 'incoming');
    expect(storage.undo, isNotNull);
    expect(storage.staged, isNull);
  });

  test('boundary serialises reads and writes and bumps the revision once per mutate', () async {
    final b = RestoreMutationBoundary(), log = <String>[];
    final gate = Completer<void>();
    final w = b.mutate(() async {
      log.add('w1');
      await gate.future;
      log.add('w2');
    });
    final r = b.read(() async => log.add('r'));
    await Future<void>.delayed(Duration.zero);
    expect(log, ['w1']);
    gate.complete();
    await Future.wait([w, r]);
    expect(log, ['w1', 'w2', 'r']);
    expect(b.revision, 1);
    await expectLater(b.mutate(() async => throw StateError('x')), throwsStateError);
    expect(b.revision, 2);
    expect(await b.read(() async => 'still usable'), 'still usable');
  });
}
