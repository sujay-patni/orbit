import 'package:flutter/foundation.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/data/shared_module.dart';
import 'package:orbit/features/shared_money/domain/shared_commands.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

abstract interface class SharedTransaction {
  Future<SharedSnapshot> snapshot();
  Future<OrbitData> ledger();
  int datasetGeneration();
  Future<void> put(SharedSnapshot value);
  Future<void> saveActual(Tx value);
  Future<void> deleteActual(Set<String> ids);
  Future<Set<String>> unavailableTxIds();
}

sealed class SharedSaveResult {
  const SharedSaveResult();
}

class SharedSaved extends SharedSaveResult {
  const SharedSaved();
}

class SharedStale extends SharedSaveResult {
  const SharedStale();
}

class SharedFailed extends SharedSaveResult {
  const SharedFailed(this.message);
  final String message;
}

/// Runtime adapter supplies exactly one boundary and DB transaction; never nested here.
class SharedRepository {
  SharedRepository(
    this.transaction, {
    VoidCallback? onObserve,
    VoidCallback? onUnobserve,
  }) : state = _SharedState(onObserve, onUnobserve);
  final Future<SharedSaveResult> Function(
    Future<SharedSaveResult> Function(SharedTransaction),
  )
  transaction;
  final ValueNotifier<SharedLoadState> state;
  void loading() => state.value = const SharedLoading();
  void invalid() => state.value = const SharedInvalid(
    'Shared expenses need integrity review. No totals are available.',
  );
  void publish(
    SharedSnapshot snapshot,
    OrbitData ledger,
    int generation,
    Set<String> unavailable,
  ) {
    try {
      validateSharedSnapshot(snapshot, ledger, unavailable: unavailable);
      state.value = SharedReady(
        snapshot,
        generation,
        SharedCodec.encode(snapshot),
        ledger,
      );
    } catch (_) {
      invalid();
    }
  }

  Future<SharedSaveResult> save(
    SharedReady expected,
    SharedChange change,
  ) => transaction((tx) async {
    if (tx.datasetGeneration() != expected.generation) {
      return const SharedStale();
    }
    final current = await tx.snapshot();
    if (!mapEquals(SharedCodec.encode(current), expected.revision)) {
      return const SharedStale();
    }
    final ledger = await tx.ledger(), unavailable = await tx.unavailableTxIds();
    if (!sameLedgerReferences(ledger, expected.ledger)) {
      return const SharedStale();
    }
    validateSharedSnapshot(current, ledger, unavailable: unavailable);
    require(
      change.newActual.map((t) => t.id).toSet().length == change.newActual.length &&
          change.newActual.every(
            (t) => !ledger.txs.any((old) => old.id == t.id),
          ),
      'This payment is already saved. Refresh before retrying.',
    );
    final candidate = change.snapshot;
    final candidateLedger = ledger.copyWith(
      txs: [
        ...ledger.txs.where((t) => !change.deleteActual.contains(t.id)),
        ...change.newActual,
      ],
    );
    validateSharedSnapshot(
      candidate,
      candidateLedger,
      unavailable: unavailable,
    );
    final referenced = SharedEngine.ownedTxIds(candidate);
    require(
      change.deleteActual.every(
        (id) =>
            !referenced.contains(id) &&
            !unavailable.contains(id) &&
            (current.settlements.any((p) => p.txId == id && p.createdHere) ||
                current.items.any(
                  (i) => i.sourceTxId == id && i.sourceCreatedHere,
                )),
      ),
      'Only an unreferenced payment created here can be deleted by this action.',
    );
    require(
      change.newActual.every(
        (t) =>
            referenced.contains(t.id) &&
            ledger.accounts.any(
              (a) => a.id == t.accountId && !a.deleted && !a.hidden,
            ),
      ),
      'Choose a current account and a linked bill or repayment.',
    );
    for (final actual in change.newActual) {
      await tx.saveActual(actual);
    }
    await tx.deleteActual(change.deleteActual);
    await tx.put(candidate);
    return const SharedSaved();
  });
  static void requireUnowned(SharedSnapshot snapshot, Iterable<String> ids) => require(
    !ids.any(SharedEngine.ownedTxIds(snapshot).contains),
    'Open People & reimbursements to change this linked entry.',
  );
}

class _SharedState extends ValueNotifier<SharedLoadState> {
  _SharedState(this.first, this.last) : super(const SharedLoading());
  final VoidCallback? first, last;
  @override
  void addListener(VoidCallback listener) {
    final observed = hasListeners;
    super.addListener(listener);
    if (!observed) first?.call();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) last?.call();
  }
}
