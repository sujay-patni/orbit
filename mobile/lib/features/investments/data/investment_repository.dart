import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, InvestmentRecordRow;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/backup/backup.dart' show Backup, RestoreMutationBoundary;
import 'package:orbit/features/investments/data/investment_store.dart';
import 'package:orbit/features/investments/data/investments_module.dart';
import 'package:orbit/features/investments/domain/account_migration.dart';
import 'package:orbit/features/investments/domain/investment_flows.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/platform_setup.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

sealed class InvestmentResult {
  const InvestmentResult();
}

class InvestmentSaved extends InvestmentResult {
  const InvestmentSaved(this.trade, this.saleCostPaise);
  final Trade? trade;
  final int? saleCostPaise;
}

/// A whole-trade edit (0.6 F5 B1), with what [InvestmentRepository.undoEdit] needs to put it back.
class InvestmentEdited extends InvestmentSaved {
  const InvestmentEdited(super.trade, super.saleCostPaise, this.undo, this.replanned);
  final EditUndo undo;

  /// Later sales whose entries the edit changed.
  final List<ReplannedSale> replanned;
}

/// The trades and entries an edit replaced, as they were, and as the edit left them.
class EditUndo {
  const EditUndo({
    required this.tradesBefore,
    required this.tradesAfter,
    required this.txsBefore,
    required this.txsAfter,
  });
  final List<Trade> tradesBefore, tradesAfter;

  /// Entries the edit changed or deleted, as they were before it.
  final List<Tx> txsBefore;

  /// Entries the edit wrote (changed or created).
  final List<Tx> txsAfter;
}

class InvestmentFailed extends InvestmentResult {
  const InvestmentFailed(this.reason);
  final String reason;
}

/// What the one-time account update changed, kept in memory for its Undo.
class MigrationUndo {
  const MigrationUndo({
    required this.before,
    required this.after,
    required this.accountsBefore,
    required this.accountsAfter,
  });
  final InvestmentSnapshot before, after;
  final List<Account> accountsBefore, accountsAfter;
}

class InvestmentView {
  const InvestmentView({
    this.snapshot = const InvestmentSnapshot(),
    this.ready = false,
    this.error,
  });
  final InvestmentSnapshot snapshot;
  final bool ready;
  final String? error;
}

/// Replans every command under the runtime mutation boundary. Trade records and ledger entries
/// commit together, including across restore/replacement. Views never disguise damaged data as empty.
class InvestmentRepository {
  InvestmentRepository(
    this.db,
    this.boundary, {
    String Function()? newId,
    int Function()? clock,
  }) : store = InvestmentStore(db),
       ledger = OrbitDao(db),
       newId = newId ?? (() => const Uuid().v4()),
       clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _subscription = store.observe().listen(
      _publish,
      onError: (Object _, StackTrace trace) => _damaged(),
    );
  }
  static final _instances = Expando<InvestmentRepository>();
  static InvestmentRepository of(OrbitRuntime runtime) => _instances[runtime] ??= InvestmentRepository(
    runtime.db,
    runtime.boundary,
  );
  final OrbitDatabase db;
  final RestoreMutationBoundary boundary;
  final InvestmentStore store;
  final OrbitDao ledger;
  final String Function() newId;
  final int Function() clock;
  final view = ValueNotifier<InvestmentView>(const InvestmentView());
  late final StreamSubscription<List<InvestmentRecordRow>> _subscription;

  void _publish(List<InvestmentRecordRow> rows) {
    try {
      view.value = InvestmentView(
        snapshot: InvestmentStore.decode(rows),
        ready: true,
      );
    } catch (_) {
      _damaged();
    }
  }

  void _damaged() => view.value = const InvestmentView(
    ready: true,
    error: 'Investment records need attention. Restore a backup or contact support.',
  );
  Future<void> dispose() async {
    await _subscription.cancel();
    view.dispose();
  }

  Future<InvestmentSnapshot> snapshot() => boundary.read(store.snapshot);
  Future<InvestmentSnapshot> snapshotLocked() => store.snapshot();

  Future<InvestmentResult?> savePlatform(Platform p) => boundary.mutate(
    () => db.transaction(() async {
      final s = await store.snapshot();
      final next = s.copyWith(
        platforms: [...s.platforms.where((v) => v.id != p.id), p],
      );
      final issues = InvestmentLedger.validate(next, await ledger.snapshot());
      if (issues.isNotEmpty) return InvestmentFailed(issues.first);
      await store.save(next);
      return null;
    }),
  );

  /// Saves a platform from the form, creating its type accounts (and the Investments group) in the same
  /// transaction (investments rework, PLAN R.3 A). Returns the platform id, or why it can't be saved.
  Future<(String?, String?)> savePlatformSetup(PlatformSetupDraft draft) => boundary.mutate(
    () => db.transaction(() async {
      final s = await store.snapshot();
      final d = await ledger.snapshot();
      final (plan, failed) = PlatformSetup.plan(s, d, draft, newId);
      if (plan == null) return (null, failed);
      final next = s.copyWith(platforms: [...s.platforms.where((v) => v.id != plan.platform.id), plan.platform]);
      final ledgerNext = d.copyWith(
        groups: [...d.groups, ?plan.newGroup],
        accounts: [
          for (final a in d.accounts) plan.renamed.where((r) => r.id == a.id).firstOrNull ?? a,
          ...plan.newAccounts,
        ],
      );
      final issues = InvestmentLedger.validate(next, ledgerNext);
      if (issues.isNotEmpty) return (null, issues.first.replaceFirst(RegExp(r'^Platform [^:]+: '), ''));
      if (plan.newGroup case final g?) await ledger.upsertGroup(g);
      final accounts = [...plan.renamed, ...plan.newAccounts];
      if (accounts.isNotEmpty) await ledger.upsertAccounts(accounts);
      await store.save(next);
      return (plan.platform.id, null);
    }),
  );

  /// The one-time account update, as it would apply now (null plan: nothing to do or it can't apply).
  Future<(AccountMigrationPlan?, String?)> previewAccountMigration() => boundary.read(() async {
    final (plan, failed) = AccountMigration.plan(await store.snapshot(), await ledger.snapshot(), newId);
    return (plan != null && plan.hasChanges ? plan : null, failed);
  });

  /// Backs up with [backup] first (a failure stops it), then applies the update in one transaction. Returns
  /// what Undo needs, or why it did not run.
  Future<(MigrationUndo?, String?)> applyAccountMigration(Future<void> Function() backup) async {
    try {
      await backup();
    } catch (e) {
      return (null, 'Backup failed, so nothing was changed. ${e is StateError ? e.message : e}');
    }
    return boundary.mutate(
      () => db.transaction(() async {
        final s = await store.snapshot();
        final d = await ledger.snapshot();
        final (plan, failed) = AccountMigration.plan(s, d, newId);
        if (plan == null) return (null, failed);
        if (!plan.hasChanges) return (null, 'Nothing to update.');
        if (plan.newGroup case final g?) await ledger.upsertGroup(g);
        if (plan.accounts.isNotEmpty) await ledger.upsertAccounts(plan.accounts);
        await store.save(plan.snapshot);
        final ids = {for (final a in plan.accounts) a.id};
        return (
          MigrationUndo(
            before: s,
            after: plan.snapshot,
            accountsBefore: d.accounts.where((a) => ids.contains(a.id)).toList(),
            accountsAfter: plan.accounts,
          ),
          null,
        );
      }),
    );
  }

  /// Reverses [undo] while nothing has changed the records or those accounts since; else says why not.
  Future<String?> undoAccountMigration(MigrationUndo undo) => boundary.mutate(
    () => db.transaction(() async {
      final s = await store.snapshot();
      final d = await ledger.snapshot();
      final current = {for (final a in d.accounts) a.id: a};
      final same =
          mapEquals(InvestmentCodec.encode(s), InvestmentCodec.encode(undo.after)) &&
          undo.accountsAfter.every((a) => current[a.id] == a);
      if (!same) return 'Investments changed since the update. Restore the backup instead.';
      await ledger.upsertAccounts(undo.accountsBefore);
      await store.save(undo.before);
      return null;
    }),
  );

  Future<InvestmentResult?> saveInstrument(Instrument i) => boundary.mutate(
    () => db.transaction(() async {
      final s = await store.snapshot();
      final existing = s.instruments.where((v) => v.id == i.id).firstOrNull;
      if (existing != null &&
          (existing.kind != i.kind || existing.mode != i.mode || existing.platformId != i.platformId) &&
          s.trades.any((t) => t.instrumentId == i.id)) {
        return const InvestmentFailed(
          'This investment has trades; only its name can change',
        );
      }
      final next = s.copyWith(
        instruments: [...s.instruments.where((v) => v.id != i.id), i],
      );
      final issues = InvestmentLedger.validate(next, await ledger.snapshot());
      if (issues.isNotEmpty) return InvestmentFailed(issues.first);
      await store.save(next);
      return null;
    }),
  );
  Future<InvestmentResult> _write(Plan plan) async {
    if (plan is PlanFailed) return InvestmentFailed(plan.reason);
    final p = plan as PlanOk;
    if (p.deleteTxIds.isNotEmpty) await ledger.deleteTxs(p.deleteTxIds);
    if (p.trashTxIds.isNotEmpty) {
      await ledger.moveToTrash(p.trashTxIds, clock());
    }
    if (p.restoreTxIds.isNotEmpty) {
      await ledger.restoreFromTrash(p.restoreTxIds);
    }
    if (p.upsertTxs.isNotEmpty) await ledger.upsertTxs(p.upsertTxs);
    await store.save(p.snapshot);
    return InvestmentSaved(p.trade, p.saleCostPaise);
  }

  Future<InvestmentResult> _command(
    FutureOr<Plan> Function(InvestmentSnapshot, OrbitData) plan,
  ) async {
    try {
      return await boundary.mutate(
        () => db.transaction(
          () async => _write(await plan(await store.snapshot(), await ledger.snapshot())),
        ),
      );
    } on LedgerInvariantViolation catch (e) {
      // F2 category invariant (F5 owns any redesign): the transaction rolled back; say what to fix.
      return InvestmentFailed('${e.message} Set the platform\'s charges, gain and loss categories.');
    }
  }

  /// Records [draft]. A [newInstrument] (a holding first named in Record trade) is saved in the same write
  /// as its first trade, so backing out of the flow never leaves an empty holding (0.6 F5 D3).
  Future<InvestmentResult> recordTrade(TradeDraft draft, {Instrument? newInstrument}) => _command((s, d) {
    if (newInstrument == null) return InvestmentLedger.planTrade(s, d, draft, newId, clock());
    if (s.instruments.any((i) => i.id == newInstrument.id)) {
      return const PlanFailed('This holding already exists');
    }
    final next = s.copyWith(instruments: [...s.instruments, newInstrument]);
    final issues = InvestmentLedger.validate(next, d);
    if (issues.isNotEmpty) return PlanFailed(issues.first);
    return InvestmentLedger.planTrade(next, d, draft, newId, clock());
  });

  /// Replaces a recorded trade as a whole and re-plans later sales of its holding (B1).
  Future<InvestmentResult> editTrade(String tradeId, TradeDraft draft) async {
    EditUndo? undo;
    var replanned = const <ReplannedSale>[];
    final r = await _command((s, d) {
      final plan = InvestmentLedger.planEditTrade(s, d, tradeId, draft, newId, clock());
      if (plan is PlanOk) {
        final txs = {for (final t in d.txs) t.id: t};
        final changed = {...plan.deleteTxIds, for (final u in plan.upsertTxs) u.id};
        final before = {for (final t in s.trades) t.id: t};
        final after = [
          for (final t in plan.snapshot.trades)
            if (before[t.id] != t) t,
        ];
        undo = EditUndo(
          tradesBefore: [for (final t in after) ?before[t.id]],
          tradesAfter: after,
          txsBefore: [for (final id in changed) ?txs[id]],
          txsAfter: plan.upsertTxs,
        );
        replanned = plan.replanned;
      }
      return plan;
    });
    return r is InvestmentSaved ? InvestmentEdited(r.trade, r.saleCostPaise, undo!, replanned) : r;
  }

  /// Puts an edit back exactly, if nothing it touched has changed since.
  Future<InvestmentResult> undoEdit(EditUndo undo) => _command((s, d) {
    const changed = PlanFailed('This trade changed again. Edit it instead.');
    final trades = {for (final t in s.trades) t.id: t};
    if (undo.tradesAfter.any((t) => trades[t.id] != t)) return changed;
    final txs = {for (final t in d.txs) t.id: t};
    if (undo.txsAfter.any((t) => txs[t.id] != t)) return changed;
    final written = {for (final t in undo.txsAfter) t.id};
    final deleted = [
      for (final t in undo.txsBefore)
        if (!written.contains(t.id)) t.id,
    ];
    if (deleted.any(txs.containsKey)) return changed;
    final before = {for (final t in undo.tradesBefore) t.id: t};
    final next = s.copyWith(trades: [for (final t in s.trades) before[t.id] ?? t]);
    final kept = {for (final t in undo.txsBefore) t.id};
    final created = [
      for (final id in written)
        if (!kept.contains(id)) id,
    ];
    final gone = {...created, ...kept};
    final issues = InvestmentLedger.validate(
      next,
      d.copyWith(txs: [...d.txs.where((x) => !gone.contains(x.id)), ...undo.txsBefore]),
    );
    if (issues.isNotEmpty) return changed;
    return PlanOk(next, undo.tradesBefore.firstOrNull, upsertTxs: undo.txsBefore, deleteTxIds: created);
  });

  Future<InvestmentResult> changeCashAccount(
    String tradeId,
    String accountId,
  ) => _command(
    (s, d) => InvestmentFlows.planChangeCashAccount(
      s,
      d,
      tradeId,
      accountId,
      clock(),
    ),
  );
  Future<InvestmentResult> deleteTrade(String tradeId) => _command((s, d) => InvestmentLedger.planTrash(s, d, tradeId));
  Future<InvestmentResult> restoreTrade(String tradeId) => _command((
    s,
    d,
  ) async {
    final ids = {
      for (final t in InvestmentLedger.sharingGroup(s, tradeId, trashed: true))
        for (final l in t.legs) l.txId,
    };
    final bin = [
      for (final r in await ledger.allTrash())
        if (ids.contains(r.id)) Backup.txFrom(jsonDecode(r.json) as Map<String, dynamic>),
    ];
    return InvestmentLedger.planRestore(s, d, tradeId, bin);
  });
  Future<InvestmentResult> saveSip(SipSchedule p, LocalDate today) => _command((s, d) {
    final saved = InvestmentFlows.planSaveSip(s, d, p);
    return saved is PlanOk
        ? InvestmentFlows.planDueSips(
                saved.snapshot,
                d,
                today,
                newId,
                clock(),
              ) ??
              saved
        : saved;
  });
  Future<InvestmentResult> confirmSip(
    String tradeId,
    int? actualAt,
    int? actualPaise,
    int chargesPaise,
  ) => _command(
    (s, d) => InvestmentFlows.planConfirmSip(
      s,
      d,
      tradeId,
      actualAt,
      actualPaise,
      chargesPaise,
      newId,
      clock(),
    ),
  );
  Future<InvestmentResult> reverseSip(String tradeId) =>
      _command((s, d) => InvestmentFlows.planReverseSip(s, d, tradeId));
  Future<InvestmentResult> ipoApply(
    String instrumentId,
    String fundingAccountId,
    int blockedPaise,
    int at,
  ) => _command(
    (s, d) => InvestmentFlows.planIpoApply(
      s,
      d,
      instrumentId,
      fundingAccountId,
      blockedPaise,
      at,
      newId,
      clock(),
    ),
  );
  Future<InvestmentResult> ipoAllot(
    String ipoId,
    int at,
    ExactDecimal quantity,
    ExactDecimal price,
  ) => _command(
    (s, d) => InvestmentFlows.planIpoAllot(
      s,
      d,
      ipoId,
      at,
      quantity,
      price,
      newId,
      clock(),
    ),
  );
  Future<InvestmentResult> ipoRefund(String ipoId, int at, int paise) => _command(
    (s, d) => InvestmentFlows.planIpoRefund(
      s,
      d,
      ipoId,
      at,
      paise,
      newId,
      clock(),
    ),
  );
  Future<InvestmentResult> ipoClose(String ipoId) => _command((s, d) => InvestmentFlows.planIpoClose(s, d, ipoId));
  Future<InvestmentResult> recordDueSips(LocalDate today) => boundary.mutate(() async {
    final (added, reason) = await generateDueSipsLocked(today);
    return reason == null ? InvestmentSaved(null, added) : InvestmentFailed(reason);
  });
  Future<(int, String?)> generateDueSipsLocked(LocalDate today) => db.transaction(() async {
    final s = await store.snapshot();
    if (!s.sips.any((p) => p.active)) return (0, null);
    final plan = InvestmentFlows.planDueSips(
      s,
      await ledger.snapshot(),
      today,
      newId,
      clock(),
    );
    if (plan == null) return (0, null);
    if (plan is PlanFailed) return (0, plan.reason);
    final ok = plan as PlanOk;
    await _write(ok);
    return (ok.snapshot.trades.length - s.trades.length, null);
  });
  Future<void> forgetTrashedTradesLocked(Iterable<String> tradeIds) async {
    if (tradeIds.isEmpty) return;
    final s = await store.snapshot();
    await store.save(
      s.copyWith(
        trades: s.trades.where((t) => !(t.trashed && tradeIds.contains(t.id))).toList(),
      ),
    );
  }

  Future<void> forgetOrphanedTrashedTradesLocked() async {
    final s = await store.snapshot();
    if (!s.trades.any((t) => t.trashed)) return;
    final bin = (await ledger.allTrash()).map((r) => r.id).toSet();
    final keep = s.trades.where((t) => !(t.trashed && !t.legs.any((l) => bin.contains(l.txId)))).toList();
    if (keep.length != s.trades.length) {
      await store.save(s.copyWith(trades: keep));
    }
  }
}
