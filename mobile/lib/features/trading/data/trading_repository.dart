import 'package:orbit/app/orbit_runtime.dart' show StartupReady;
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/core/utils/india_market.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/trading/data/trading_guard.dart';
import 'package:orbit/features/trading/data/trading_module.dart';
import 'package:orbit/features/trading/data/trading_posting.dart';
import 'package:orbit/features/trading/data/trading_records.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

/// Real fills and every affected ledger leg are derived in one checked transaction.
class TradingRepository {
  TradingRepository(this.store, {String Function()? newId, int Function()? clock})
    : _newId = newId ?? (() => const Uuid().v4()),
      _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);
  final LedgerStore store;
  final String Function() _newId;
  final int Function() _clock;
  static const duplicateMessage = 'This fill was already recorded. Reload Trading.';
  static const changedMessage = 'This fill changed. Reload Trading before editing it.';
  static const missingMessage = 'This fill is no longer available. Reload Trading.';
  static const movementMessage = 'Keep the same fill, trading setup, contract and product when editing.';
  Future<TradingSnapshot> load() => store.runtime.boundary.read(() => TradingModule.read(store.runtime.db));

  /// One coherent ready dataset for owned screens; never substitute empty records on damage.
  Future<TradingScreenData> readScreen() => store.runtime.boundary.read(() async {
    if (store.runtime.startup.value is! StartupReady) throw const FormatException(LedgerStore.notReadyMessage);
    final generation = store.runtime.datasetGeneration.value;
    final result = await store.runtime.db.transaction(() async {
      final snapshot = await TradingModule.read(store.runtime.db), dao = OrbitDao(store.runtime.db);
      final ledger = await dao.snapshot(), bins = await dao.allTrash();
      TradingRecords.validate(snapshot, ledger, trash: bins);
      return TradingScreenData(
        snapshot,
        ledger,
        generation,
        List.unmodifiable([
          for (final r in snapshot.deletedFills)
            DeletedTradingFill(r, _restoreProblem(snapshot, r, ledger, bins, _clock())),
        ]),
      );
    });
    if (store.runtime.startup.value is! StartupReady || generation != store.runtime.datasetGeneration.value) {
      throw const FormatException(LedgerStore.notReadyMessage);
    }
    return result;
  });

  /// Own setup rows only; the existing atomic writer supplies readiness/generation/rollback.
  Future<AtomicResult> saveSetup(int generation, TradingSetup setup, {TradingSetup? expected}) =>
      store.atomic(generation, (w) async {
        try {
          final nextSetup = TradingCodec.fromJson(setup.toJson()) as TradingSetup;
          final before = await TradingModule.read(w.db), dao = OrbitDao(w.db);
          final ledger = await dao.snapshot();
          TradingRecords.validate(before, ledger, trash: await dao.allTrash());
          final current = before.setups[setup.id];
          if (expected == null
              ? current != null
              : current == null ||
                    expected.id != setup.id ||
                    TradingCodec.encode(expected) != TradingCodec.encode(current)) {
            w.refuse('This trading setup changed. Reopen it before saving.');
          }
          if (current != null &&
              before.fills.values.any((r) => r.setupId == current.id) &&
              TradingCodec.encode(current) != TradingCodec.encode(nextSetup)) {
            w.refuse('This setup has trading records. Create another setup to change its wallet or categories.');
          }
          final wallet = ledger.accounts.where((a) => a.id == setup.walletAccountId).firstOrNull;
          if (wallet == null || wallet.deleted || wallet.currency != IndiaMarket.currency) {
            w.refuse(TradingGuards.accountMessage);
          }
          if (ledger.categories.where((c) => setup.categoryIds.contains(c.id)).any((c) => c.archived)) {
            w.refuse('Choose active trading categories.');
          }
          final next = TradingCodec.build([
            for (final r in before.records)
              if (r.key != setup.key) r,
            nextSetup,
          ]);
          TradingRecords.validate(next, ledger);
          await TradingModule.write(w.db, next);
        } on FormatException {
          w.refuse('Choose an INR wallet and three distinct income/loss/charges categories.');
        }
      }, owner: TradingGuards.key);

  /// Add-only by id, including backdated additions. Repeated additions never become edits.
  Future<AtomicResult> recordFill(int expectedDatasetGeneration, TradingSetup setup, Fill fill, {String note = ''}) =>
      _write(expectedDatasetGeneration, setup: setup, fill: fill, note: note);

  /// Optimistic target-record check; current ledger labels are read inside the same block.
  /// Changing broker/contract/product is deliberately deferred beyond C2a.
  Future<AtomicResult> editFill(
    int expectedDatasetGeneration, {
    required TradingFillRecord expected,
    required Fill fill,
    String? note,
  }) => _write(expectedDatasetGeneration, expected: expected, fill: fill, note: note);

  Future<AtomicResult> trashFill(int generation, {required TradingFillRecord expected}) =>
      _lifecycle(generation, expected, restoring: false);
  Future<AtomicResult> restoreFill(int generation, {required TradingFillRecord expected}) =>
      _lifecycle(generation, expected, restoring: true);

  static const retentionMs = 30 * 24 * 60 * 60 * 1000;
  Future<List<DeletedTradingFill>> deletedFills() => store.runtime.boundary.read(
    () => store.runtime.db.transaction(() async {
      final dao = OrbitDao(store.runtime.db);
      final s = await TradingModule.read(store.runtime.db);
      final ledger = await dao.snapshot();
      TradingRecords.validate(s, ledger);
      final bins = await dao.allTrash();
      final records = s.deletedFills.toList()
        ..sort((a, b) {
          final c = b.deletedAt!.compareTo(a.deletedAt!);
          return c != 0 ? c : a.id.compareTo(b.id);
        });
      return List<DeletedTradingFill>.unmodifiable([
        for (final r in records) DeletedTradingFill(r, _restoreProblem(s, r, ledger, bins, _clock())),
      ]);
    }),
  );

  static String? _restoreProblem(
    TradingSnapshot s,
    TradingFillRecord r,
    OrbitData ledger,
    List<TrashedTx> bins,
    int now,
  ) {
    if (now - r.deletedAt! >= retentionMs) return 'The trading fill has passed its 30-day restore period.';
    final ids = {for (final t in bins) t.id};
    if (!ids.containsAll(r.ownedTxIds)) return 'Some trading bin entries are gone. This fill cannot be restored.';
    final wallet = ledger.accounts.where((a) => a.id == s.setups[r.setupId]!.walletAccountId).firstOrNull;
    if (wallet == null || wallet.deleted || wallet.currency != IndiaMarket.currency) {
      return TradingGuards.accountMessage;
    }
    try {
      TradingRecords.validate(TradingCodec.build([s.setups[r.setupId]!, r]), ledger, trash: bins);
    } on FormatException {
      return 'Trading bin entries need review before restoring this fill.';
    }
    final matched = PositionMatcher.match([
      ...s.activeFills
          .where((f) => f.setupId == r.setupId && f.fill.contract.key == r.fill.contract.key)
          .map((r) => r.fill),
      r.fill,
    ]);
    if (matched is MatchInvalid) return matched.reason;
    return null;
  }

  Future<AtomicResult> _lifecycle(int generation, TradingFillRecord expected, {required bool restoring}) =>
      store.atomic(generation, (w) async {
        try {
          final dao = OrbitDao(w.db);
          final before = await TradingModule.read(w.db);
          final ledger = await dao.snapshot(), bins = await dao.allTrash();
          TradingRecords.validate(before, ledger, trash: bins);
          final current = before.fills[expected.id];
          if (current == null) w.refuse(missingMessage);
          if (TradingCodec.encode(current) != TradingCodec.encode(expected)) w.refuse(changedMessage);
          if (current.isDeleted != restoring) {
            w.refuse(restoring ? 'This fill is not deleted.' : 'This fill is already deleted.');
          }
          final setup = before.setups[current.setupId]!;
          final wallet = ledger.accounts.where((a) => a.id == setup.walletAccountId).firstOrNull;
          if (wallet == null || wallet.deleted || wallet.currency != IndiaMarket.currency) {
            w.refuse(TradingGuards.accountMessage);
          }
          final candidate = {...before.fills};
          if (restoring) {
            final problem = _restoreProblem(before, current, ledger, bins, _clock());
            if (problem != null) w.refuse(problem);
            if (current.ownedTxIds.isNotEmpty) await w.restore(current.ownedTxIds.toList());
            candidate[current.id] = current.active();
          } else {
            candidate[current.id] = current.deleted(_clock(), before.grossByFill[current.id] ?? 0);
            if (current.ownedTxIds.isNotEmpty) await w.trash(current.ownedTxIds.toList());
          }
          final afterMove = await dao.snapshot();
          final plan = TradingPosting.reconcile(
            before: before,
            candidate: candidate,
            ledger: afterMove,
            setup: setup,
            contractKey: current.fill.contract.key,
            reservedIds: {for (final t in await dao.allTrash()) t.id},
            newId: _newId,
            clock: _clock,
          );
          final owned = TradingRecords.retainedTxIds(before);
          if (!owned.containsAll(plan.removed) || plan.edited.any((t) => !owned.contains(t.id))) {
            w.refuse('Trading ownership changed. Reload before saving.');
          }
          await TradingModule.write(w.db, plan.snapshot);
          if (plan.removed.isNotEmpty) await w.remove(plan.removed);
          if (plan.edited.isNotEmpty) await w.edit(plan.edited);
          for (final t in plan.created) {
            await w.save(SingleEntry(t));
          }
          TradingRecords.validate(plan.snapshot, await dao.snapshot(), trash: await dao.allTrash());
        } on RuleViolation catch (e) {
          w.refuse(e.message);
        } on FormatException {
          w.refuse('Trading records or bin entries need review. Nothing was changed.');
        } on ArithmeticException {
          w.refuse('The trade amount is too large. Nothing was changed.');
        } on OverflowError {
          w.refuse('The trade amount is too large. Nothing was changed.');
        }
      }, owner: TradingGuards.key);

  Future<AtomicResult> _write(
    int generation, {
    TradingSetup? setup,
    TradingFillRecord? expected,
    required Fill fill,
    String? note,
  }) => store.atomic(generation, (w) async {
    try {
      if (fill.contract.segment == Segment.equity && fill.product == Product.carry) {
        w.refuse('Delivery trades go in Holdings');
      }
      final before = await TradingModule.read(w.db);
      final dao = OrbitDao(w.db);
      final ledger = await dao.snapshot();
      TradingRecords.validate(before, ledger, trash: await dao.allTrash());
      final TradingSetup chosen;
      final String recordNote;
      if (expected != null) {
        final current = before.fills[expected.id];
        if (current == null || current.isDeleted) w.refuse(missingMessage);
        if (TradingCodec.encode(current) != TradingCodec.encode(expected)) w.refuse(changedMessage);
        if (fill.id != current.id || fill.contract != current.fill.contract || fill.product != current.fill.product) {
          w.refuse(movementMessage);
        }
        chosen = before.setups[current.setupId]!;
        recordNote = note ?? current.note;
      } else {
        if (before.fills.containsKey(fill.id)) w.refuse(duplicateMessage);
        chosen = TradingCodec.fromJson(setup!.toJson()) as TradingSetup;
        final existing = before.setups[chosen.id];
        if (existing != null && TradingCodec.encode(existing) != TradingCodec.encode(chosen)) {
          w.refuse('This trading setup changed. Reopen it before recording a fill.');
        }
        recordNote = note ?? '';
      }
      TradingCodec.fromJson(TradingFillRecord(setupId: chosen.id, fill: fill, note: recordNote).toJson());
      final wallet = ledger.accounts.where((a) => a.id == chosen.walletAccountId).firstOrNull;
      if (wallet == null || wallet.deleted || wallet.currency != IndiaMarket.currency) {
        w.refuse(TradingGuards.accountMessage);
      }
      final plan = TradingPosting.plan(
        before: before,
        ledger: ledger,
        setup: chosen,
        fill: fill,
        note: recordNote,
        reservedIds: {for (final t in await w.db.select(w.db.trash).get()) t.id},
        newId: _newId,
        clock: _clock,
      );
      final owned = TradingRecords.ownedTxIds(before);
      if (!owned.containsAll(plan.removed) || plan.edited.any((t) => !owned.contains(t.id))) {
        w.refuse('Trading ownership changed. Reload before saving.');
      }
      await TradingModule.write(w.db, plan.snapshot);
      if (plan.removed.isNotEmpty) await w.remove(plan.removed);
      if (plan.edited.isNotEmpty) await w.edit(plan.edited);
      for (final entry in plan.created) {
        await w.save(SingleEntry(entry));
      }
      TradingRecords.validate(plan.snapshot, await dao.snapshot());
    } on RuleViolation catch (e) {
      w.refuse(e.message);
    } on FormatException {
      w.refuse('Trading records or this fill need review. Nothing was saved.');
    } on ArithmeticException {
      w.refuse('The trade amount is too large. Nothing was saved.');
    } on OverflowError {
      w.refuse('The trade amount is too large. Nothing was saved.');
    }
  }, owner: TradingGuards.key);
}

class DeletedTradingFill {
  const DeletedTradingFill(this.record, this.reason);
  final TradingFillRecord record;
  final String? reason;
  bool get canRestore => reason == null;
}

class TradingScreenData {
  const TradingScreenData(this.snapshot, this.ledger, this.generation, this.deleted);
  final TradingSnapshot snapshot;
  final OrbitData ledger;
  final int generation;
  final List<DeletedTradingFill> deleted;
}
