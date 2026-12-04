import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/data/shared_repository.dart';
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/shared_commands.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// One coherent shared+sources+ledger+trash read; all mutations share runtime's existing boundary.
class SharedDriftAdapter {
  SharedDriftAdapter(this.runtime) {
    runtime.startup.addListener(_startup);
    runtime.datasetGeneration.addListener(_generation);
  }
  static final _instances = Expando<SharedDriftAdapter>();
  static SharedDriftAdapter of(OrbitRuntime runtime) => _instances[runtime] ??= SharedDriftAdapter(runtime);
  final OrbitRuntime runtime;
  late final repository = SharedRepository(
    _transaction,
    onObserve: _start,
    onUnobserve: _stop,
  );
  late final store = SharedStore(runtime.db);
  StreamSubscription<void>? subscription;
  bool active = false, disposed = false, again = false;
  int epoch = 0;
  Future<void>? pending;

  Future<SharedSaveResult> _transaction(
    Future<SharedSaveResult> Function(SharedTransaction) block,
  ) async {
    try {
      return await runtime.boundary.mutate(
        () => runtime.db.transaction(() async {
          if (runtime.startup.value is! StartupReady) {
            return const SharedStale();
          }
          return block(_Transaction(this));
        }),
      );
    } on RuleViolation catch (e) {
      return SharedFailed(e.message);
    } catch (_) {
      return const SharedFailed(
        'Could not save shared expenses. Nothing was changed.',
      );
    }
  }

  Future<SharedSaveResult> submit(
    SharedReady expected,
    SharedChange change,
  ) async {
    final result = await repository.save(expected, change);
    await refresh();
    return result;
  }

  void _startup() {
    epoch++;
    if (runtime.startup.value is! StartupReady) {
      repository.loading();
    } else if (active) {
      unawaited(refresh());
    }
  }

  void _generation() {
    epoch++;
    repository.loading();
    if (active) unawaited(refresh());
  }

  void _start() {
    if (disposed || active) return;
    active = true;
    final db = runtime.db;
    subscription = db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            db.sharedRecords,
            db.sharedSourceRecords,
            db.txs,
            db.accounts,
            db.categories,
            db.tags,
            db.currencies,
            db.trash,
          ]),
        )
        .listen((_) => unawaited(refresh()));
    unawaited(refresh());
  }

  void _stop() {
    active = false;
    epoch++;
    unawaited(subscription?.cancel());
    subscription = null;
  }

  Future<void> refresh() {
    if (disposed) return Future.value();
    if (pending != null) {
      again = true;
      return pending!;
    }
    pending = _read().whenComplete(() => pending = null);
    return pending!;
  }

  Future<void> _read() async {
    do {
      again = false;
      if (disposed || runtime.startup.value is! StartupReady) return;
      final currentEpoch = epoch, generation = runtime.datasetGeneration.value;
      try {
        await runtime.boundary.read(
          () => runtime.db.transaction(() async {
            final tx = _Transaction(this);
            final shared = await tx.snapshot(), ledger = await tx.ledger(), unavailable = await tx.unavailableTxIds();
            if (!disposed &&
                currentEpoch == epoch &&
                generation == runtime.datasetGeneration.value &&
                runtime.startup.value is StartupReady) {
              repository.publish(shared, ledger, generation, unavailable);
            }
          }),
        );
      } catch (_) {
        if (!disposed && currentEpoch == epoch) repository.invalid();
      }
    } while (again && !disposed);
  }

  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    runtime.startup.removeListener(_startup);
    runtime.datasetGeneration.removeListener(_generation);
    _stop();
    await pending;
    repository.state.dispose();
    if (identical(_instances[runtime], this)) _instances[runtime] = null;
  }
}

class _Transaction implements SharedTransaction {
  _Transaction(this.adapter);
  final SharedDriftAdapter adapter;
  OrbitDao get dao => OrbitDao(adapter.runtime.db);
  @override
  Future<SharedSnapshot> snapshot() => adapter.store.snapshot();
  @override
  Future<OrbitData> ledger() => dao.snapshot();
  @override
  int datasetGeneration() => adapter.runtime.datasetGeneration.value;
  @override
  Future<void> put(SharedSnapshot value) => adapter.store.put(value);
  @override
  Future<void> saveActual(Tx value) => dao.upsertTx(value);
  @override
  Future<void> deleteActual(Set<String> ids) async {
    if (ids.isNotEmpty) await dao.deleteTxs(ids.toList());
  }

  @override
  Future<Set<String>> unavailableTxIds() async => {
    // Fresh under the caller's existing boundary/transaction. Decode errors propagate, never mean empty.
    ...(await SourcesStore(adapter.runtime.db).snapshot()).linkedTxIds,
    for (final t in await adapter.runtime.db.select(adapter.runtime.db.trash).get()) t.id,
  };
}
