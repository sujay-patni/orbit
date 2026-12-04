import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators, ComparableExpr, OrderingTerm, TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show GoalRow, GoalAllocationRow, GoalEventRow, GoalOptionsRow;
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/goals/data/goals_module.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_engine.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

/// Observed read model and reserved-account saver for goals.
/// Commands share restore's exclusive boundary; unloaded/error states are never empty success.
class GoalsRepository {
  GoalsRepository(
    this.runtime, {
    DateTime Function()? clock,
    this.pollInterval = const Duration(minutes: 1),
    this.retryDelay = const Duration(seconds: 5),
  }) : clock = clock ?? DateTime.now {
    state = _ObservedGoalsState(_start, () => unawaited(_stop()));
    runtime.startup.addListener(_onStartup);
    runtime.datasetGeneration.addListener(_onGeneration);
    _updateReady();
  }

  static final _instances = Expando<GoalsRepository>();
  static GoalsRepository of(OrbitRuntime runtime) => _instances[runtime] ??= GoalsRepository(runtime);

  final OrbitRuntime runtime;
  final DateTime Function() clock;
  final Duration pollInterval, retryDelay;
  final String _session = const Uuid().v4();
  late final ValueNotifier<GoalsSnapshot> state;
  final ready = ValueNotifier<bool>(false);
  String get generationToken => '$_session:${runtime.datasetGeneration.value}';

  bool _ledgerReady = false, _active = false, _disposed = false, _again = false;
  int _epoch = 0;
  Future<void> Function()? _cancelUpdates;
  Timer? _poll, _retry;
  Future<void>? _pending;
  String? _lastDay;

  /// Called by moreGuards.onStartupLocked after the shared ledger catch-up.
  /// Never awaits the mutation boundary from inside that boundary.
  void markLedgerReady() {
    if (_disposed) return;
    _ledgerReady = true;
    _updateReady();
  }

  void _updateReady() {
    if (!_disposed) {
      ready.value = runtime.startup.value is StartupReady && _ledgerReady;
    }
  }

  void _onStartup() {
    _epoch++;
    _updateReady();
    if (runtime.startup.value is! StartupReady) {
      state.value = const GoalsSnapshot();
    } else if (_active) {
      unawaited(refresh());
    }
  }

  void _onGeneration() {
    _epoch++;
    state.value = const GoalsSnapshot();
    _updateReady();
    if (_active) unawaited(refresh());
  }

  void _start() {
    if (_disposed || _active) return;
    _active = true;
    _lastDay = _dayKey();
    final db = runtime.db;
    _cancelUpdates = db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            db.goals,
            db.goalAllocations,
            db.goalEvents,
            db.goalLinks,
            db.goalOptions,
            db.accounts,
            db.groups,
            db.txs,
          ]),
        )
        .listen(
          (_) => unawaited(refresh()),
          onError: (Object _) => _unavailable(),
        )
        .cancel;
    _poll = Timer.periodic(pollInterval, (_) => refreshClock());
    unawaited(refresh());
  }

  Future<void> _stop() async {
    _active = false;
    _epoch++;
    _poll?.cancel();
    _poll = null;
    _retry?.cancel();
    _retry = null;
    final cancel = _cancelUpdates;
    _cancelUpdates = null;
    await cancel?.call();
  }

  // Comparing the actual local-day bounds detects timezone changes that affect
  // today's balances, even if the date itself stays the same.
  String _dayKey() {
    final date = LocalDate.fromDateTime(clock());
    return '$date:${date.startOfDayEpochMs}:${date.plusDays(1).startOfDayEpochMs}';
  }

  void refreshClock() {
    if (_disposed || !_active) return;
    final day = _dayKey();
    if (day == _lastDay) return;
    _lastDay = day;
    _epoch++;
    unawaited(refresh());
  }

  Future<void> refresh() {
    if (_disposed) return Future.value();
    if (_pending != null) {
      _again = true;
      return _pending!;
    }
    _pending = _readLoop().whenComplete(() => _pending = null);
    return _pending!;
  }

  Future<void> _readLoop() async {
    do {
      _again = false;
      if (_disposed || runtime.startup.value is! StartupReady) return;
      final epoch = _epoch, generation = runtime.datasetGeneration.value;
      try {
        final value = await runtime.boundary.read(
          () => _snapshot(LocalDate.fromDateTime(clock())),
        );
        if (!_disposed &&
            epoch == _epoch &&
            generation == runtime.datasetGeneration.value &&
            runtime.startup.value is StartupReady) {
          _retry?.cancel();
          _retry = null;
          state.value = value;
        }
      } catch (_) {
        if (!_disposed && epoch == _epoch && generation == runtime.datasetGeneration.value) {
          _unavailable();
        }
      }
    } while (_again && !_disposed);
  }

  void _unavailable() {
    if (_disposed) return;
    state.value = const GoalsSnapshot(
      error: 'Goal balances are unavailable. Retrying…',
    );
    if (_active && _retry == null) {
      _retry = Timer(retryDelay, () {
        _retry = null;
        unawaited(refresh());
      });
    }
  }

  Future<GoalsSnapshot> _snapshot(
    LocalDate date,
  ) => runtime.db.transaction(() async {
    final db = runtime.db;
    final accounts = (await db.select(db.accounts).get()).map(OrbitDao.accountFrom).toList();
    final groups = (await db.select(db.groups).get()).map(OrbitDao.groupFrom).toList();
    final txs = (await db.select(db.txs).get()).map(OrbitDao.txFrom).toList();
    final result = balanceSnapshot(txs, accounts, date, LedgerReadiness.ready);
    if (result is! SnapshotReady) {
      throw StateError('Account balances need review before reserving money.');
    }
    final goals = [
      for (final row
          in await db
              .customSelect(
                'SELECT * FROM goals ORDER BY archived, name COLLATE NOCASE, id',
                readsFrom: {db.goals},
              )
              .get())
        Goal(
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          kind: row.read<String>('kind'),
          currency: row.read<String>('currency'),
          targetMinor: row.read<int>('targetMinor'),
          dueDate: row.data['dueDate'] as String?,
          nextContributionDate: row.read<String>('nextContributionDate'),
          archived: row.read<int>('archived') != 0,
          cycle: row.read<int>('cycle'),
          revision: row.read<int>('revision'),
          createdAt: row.read<int>('createdAt'),
          updatedAt: row.read<int>('updatedAt'),
        ),
    ];
    final allocations = [
      for (final row
          in await db
              .customSelect(
                'SELECT * FROM goal_allocations ORDER BY goalId, accountId',
                readsFrom: {db.goalAllocations},
              )
              .get())
        GoalAllocation(
          goalId: row.read<String>('goalId'),
          accountId: row.read<String>('accountId'),
          amountMinor: row.read<int>('amountMinor'),
        ),
    ];
    final events = [
      for (final row
          in await db
              .customSelect(
                'SELECT * FROM goal_events ORDER BY timestamp DESC, id',
                readsFrom: {db.goalEvents},
              )
              .get())
        GoalEvent(
          id: row.read<String>('id'),
          goalId: row.read<String>('goalId'),
          accountId: row.data['accountId'] as String?,
          cycle: row.read<int>('cycle'),
          kind: row.read<String>('kind'),
          deltaMinor: row.read<int>('deltaMinor'),
          timestamp: row.read<int>('timestamp'),
          snapshotJson: row.read<String>('snapshotJson'),
        ),
    ];
    final links = [
      for (final row
          in await (db.select(db.goalLinks)..orderBy([
                (l) => OrderingTerm.desc(l.createdAt),
                (l) => OrderingTerm.asc(l.id),
              ]))
              .get())
        GoalsModule.linkFromRow(row),
    ];
    final options = {
      for (final row in await db.select(db.goalOptions).get())
        row.goalId: GoalsModule.optionsFrom(GoalsModule.parseObject(row.json)),
    };
    return GoalsSnapshot(
      goals: goals,
      allocations: allocations,
      events: events,
      links: links,
      options: options,
      entries: txs,
      accounts: accounts,
      groups: groups,
      balances: result.snapshot.balancesByAccount,
      loaded: true,
    );
  });

  /// Must be called inside the shared restore mutation boundary (LedgerStore's
  /// accountSaver). Match Room upsert, preserving explicit nulls on account edits.
  Future<bool> saveAccounts(List<Account> accounts) => runtime.db.transaction(() async {
    final db = runtime.db;
    final reserved = {
      for (final row
          in await db
              .customSelect(
                'SELECT DISTINCT accountId FROM goal_allocations WHERE amountMinor != 0',
                readsFrom: {db.goalAllocations},
              )
              .get())
        row.read<String>('accountId'),
    };
    final stored = reserved.isEmpty
        ? <String, Account>{}
        : {
            for (final row in await db.select(db.accounts).get()) row.id: OrbitDao.accountFrom(row),
          };
    var kept = false;
    final updated = [
      for (final account in accounts)
        (() {
          final old = stored[account.id];
          if (reserved.contains(account.id) && old != null && old.currency != account.currency) {
            kept = true;
            return account.copyWith(currency: old.currency);
          }
          return account;
        })(),
    ];
    await OrbitDao(db).upsertAccounts(updated);
    return kept;
  });

  Future<T> _command<T>(
    String expectedGeneration,
    Future<T> Function() action,
  ) => runtime.boundary.mutate(() async {
    require(
      ready.value,
      'Wait for ledger recovery and scheduled entries to finish.',
    );
    require(
      generationToken == expectedGeneration,
      'The dataset changed. Reopen this goal before saving.',
    );
    return runtime.db.transaction(action);
  });

  Goal _goal(GoalRow r) => Goal(
    id: r.id,
    name: r.name,
    kind: r.kind,
    currency: r.currency,
    targetMinor: r.targetMinor,
    dueDate: r.dueDate,
    nextContributionDate: r.nextContributionDate,
    archived: r.archived != 0,
    cycle: r.cycle,
    revision: r.revision,
    createdAt: r.createdAt,
    updatedAt: r.updatedAt,
  );

  Future<Goal> _current(String id, int revision) async {
    final row = await (runtime.db.select(
      runtime.db.goals,
    )..where((g) => g.id.equals(id))).getSingleOrNull();
    require(row != null, 'This goal is no longer available.');
    require(
      row!.revision == revision,
      'This goal changed. Reopen it before saving.',
    );
    return _goal(row);
  }

  Future<void> _upsert(Goal g) => runtime.db
      .into(runtime.db.goals)
      .insertOnConflictUpdate(
        GoalRow(
          id: g.id,
          name: g.name,
          kind: g.kind,
          currency: g.currency,
          targetMinor: g.targetMinor,
          dueDate: g.dueDate,
          nextContributionDate: g.nextContributionDate,
          archived: g.archived ? 1 : 0,
          cycle: g.cycle,
          revision: g.revision,
          createdAt: g.createdAt,
          updatedAt: g.updatedAt,
        ).toCompanion(false),
      )
      .then((_) {});

  Future<void> _event(Goal g, String kind, {String? account, int delta = 0}) => runtime.db
      .into(runtime.db.goalEvents)
      .insertOnConflictUpdate(
        GoalEventRow(
          id: const Uuid().v4(),
          goalId: g.id,
          accountId: account,
          cycle: g.cycle,
          kind: kind,
          deltaMinor: delta,
          timestamp: clock().millisecondsSinceEpoch,
          snapshotJson: jsonEncode(GoalsModule.goalJson(g)),
        ).toCompanion(false),
      )
      .then((_) {});

  int _updatedAt(Goal? old) {
    final now = clock().millisecondsSinceEpoch;
    return now < (old?.updatedAt ?? 0) ? old!.updatedAt : now;
  }

  /// Create/edit preserves immutable identity, currency, kind and history.
  Future<String> save(
    Goal draft, {
    required String expectedGeneration,
    required int? expectedRevision,
    GoalOptions? options,
  }) => _command(expectedGeneration, () async {
    GoalEngine.validate(draft);
    if (options != null) GoalsModule.validateOptions(options);
    final currency = await (runtime.db.select(
      runtime.db.currencies,
    )..where((c) => c.code.equals(draft.currency))).getSingleOrNull();
    require(currency != null, 'Choose an existing currency.');
    final old = expectedRevision == null ? null : await _current(draft.id, expectedRevision);
    if (old == null) {
      final existing = await (runtime.db.select(
        runtime.db.goals,
      )..where((g) => g.id.equals(draft.id))).getSingleOrNull();
      require(existing == null, 'This goal already exists.');
    }
    require(
      old == null || (old.currency == draft.currency && old.kind == draft.kind),
      'Goal type and currency cannot change after creation.',
    );
    final now = _updatedAt(old);
    final goal = draft.copyWith(
      name: draft.name.trim(),
      archived: old?.archived ?? false,
      cycle: old?.cycle ?? 1,
      revision: old == null ? 0 : addExact(old.revision, 1),
      createdAt: old?.createdAt ?? now,
      updatedAt: now,
    );
    await _upsert(goal);
    await _event(goal, old == null ? 'create' : 'edit');
    if (options != null) await _saveOptions(goal.id, options);
    return goal.id;
  });

  Future<void> _saveOptions(String goalId, GoalOptions options) async {
    final db = runtime.db;
    if (options.isEmpty) {
      await (db.delete(
        db.goalOptions,
      )..where((o) => o.goalId.equals(goalId))).go();
    } else {
      await db
          .into(db.goalOptions)
          .insertOnConflictUpdate(
            GoalOptionsRow(
              goalId: goalId,
              json: jsonEncode(GoalsModule.optionsJson(options)),
            ).toCompanion(false),
          );
    }
  }

  Future<void> allocate(
    String id,
    int revision,
    Map<String, int> amounts,
    String expectedGeneration,
  ) => _command(expectedGeneration, () async {
    final goal = await _current(id, revision);
    final snapshot = await _snapshot(LocalDate.fromDateTime(clock()));
    GoalEngine.validateAllocations(goal, amounts, snapshot);
    final old = {
      for (final a in snapshot.allocations.where((a) => a.goalId == id)) a.accountId: a.amountMinor,
    };
    final updated = goal.copyWith(
      revision: addExact(goal.revision, 1),
      updatedAt: _updatedAt(goal),
    );
    await (runtime.db.delete(
      runtime.db.goalAllocations,
    )..where((a) => a.goalId.equals(id))).go();
    for (final entry in amounts.entries.where((e) => e.value > 0)) {
      await runtime.db
          .into(runtime.db.goalAllocations)
          .insertOnConflictUpdate(
            GoalAllocationRow(
              goalId: id,
              accountId: entry.key,
              amountMinor: entry.value,
            ).toCompanion(false),
          );
    }
    for (final account in {...old.keys, ...amounts.keys}) {
      final delta = subtractExact(amounts[account] ?? 0, old[account] ?? 0);
      if (delta != 0) {
        await _event(
          updated,
          delta > 0 ? 'reserve' : 'release',
          account: account,
          delta: delta,
        );
      }
    }
    await _upsert(updated);
  });

  /// Explicit archive/reopen/renew actions release reservations without ledger writes.
  Future<void> lifecycle(
    String id,
    int revision,
    String action,
    String expectedGeneration, {
    String? due,
    String? next,
    int? target,
    bool carry = false,
  }) => _command(expectedGeneration, () async {
    final old = await _current(id, revision);
    require(
      const {'archive', 'reopen', 'renew', 'complete'}.contains(action),
      'Failed requirement.',
    );
    require(
      action != 'complete' || old.kind == Goal.planned,
      'Only planned goals can be completed.',
    );
    require(
      action == 'reopen' ? old.archived : !old.archived,
      "This goal's state changed. Reopen it.",
    );
    require(
      action != 'renew' || old.kind == Goal.sinking,
      'Only sinking funds can renew.',
    );
    if (action == 'renew') {
      require(target != null && next != null, 'Required value was null.');
      if (old.cycle == 0x7fffffff) throw OverflowError();
    }
    final updated = old.copyWith(
      archived: action == 'archive' || action == 'complete',
      cycle: action == 'renew' ? old.cycle + 1 : old.cycle,
      targetMinor: action == 'renew' ? target! : old.targetMinor,
      dueDate: action == 'renew' ? due : old.dueDate,
      nextContributionDate: action == 'renew' ? next! : old.nextContributionDate,
      revision: addExact(old.revision, 1),
      updatedAt: _updatedAt(old),
    );
    GoalEngine.validate(updated);
    // D4: a renewal may carry the leftover into the next cycle; every other action releases it.
    final keep = action == 'reopen' || (action == 'renew' && carry);
    if (!keep) {
      final allocations = await (runtime.db.select(
        runtime.db.goalAllocations,
      )..where((a) => a.goalId.equals(id))).get();
      for (final a in allocations) {
        await _event(
          old,
          'release',
          account: a.accountId,
          delta: -a.amountMinor,
        );
      }
      await (runtime.db.delete(
        runtime.db.goalAllocations,
      )..where((a) => a.goalId.equals(id))).go();
      await _clearHolds(id);
    }
    await _upsert(updated);
    if (action == 'renew' && carry) await _event(updated, 'carry');
    await _event(updated, action);
  });

  /// Holds live inside the reservation; once it is released they are gone too.
  Future<void> _clearHolds(String goalId) async {
    final db = runtime.db;
    final now = clock().millisecondsSinceEpoch;
    for (final row
        in await (db.select(db.goalLinks)..where(
              (l) => l.goalId.equals(goalId) & l.holdMinor.isBiggerThanValue(0),
            ))
            .get()) {
      final link = GoalsModule.linkFromRow(row);
      await _putLink(
        link.copyWith(
          holdMinor: 0,
          holdAccountId: null,
          updatedAt: now < link.updatedAt ? link.updatedAt : now,
          revision: addExact(link.revision, 1),
        ),
      );
    }
  }

  Future<void> _putLink(GoalLink l) => runtime.db
      .into(runtime.db.goalLinks)
      .insertOnConflictUpdate(GoalsModule.linkRow(l).toCompanion(false))
      .then((_) {});

  Future<void> _setAllocation(
    String goalId,
    String accountId,
    int amount,
  ) async {
    final db = runtime.db;
    if (amount == 0) {
      await (db.delete(db.goalAllocations)..where(
            (a) => a.goalId.equals(goalId) & a.accountId.equals(accountId),
          ))
          .go();
    } else {
      await db
          .into(db.goalAllocations)
          .insertOnConflictUpdate(
            GoalAllocationRow(
              goalId: goalId,
              accountId: accountId,
              amountMinor: amount,
            ).toCompanion(false),
          );
    }
  }

  Future<GoalLink> _currentLink(String goalId, String linkId) async {
    final row = await (runtime.db.select(
      runtime.db.goalLinks,
    )..where((l) => l.id.equals(linkId))).getSingleOrNull();
    require(
      row != null && row.goalId == goalId,
      'This link is no longer available.',
    );
    return GoalsModule.linkFromRow(row!);
  }

  /// F6: links (part of) a saved entry to a goal. Releases the reservations in [plan.sources], or for a
  /// card purchase marks [plan.hold] as waiting for the card payment; a refund may reserve again. Never
  /// writes a money entry. The entry is re-read here, inside the transaction.
  Future<String> link(
    String goalId,
    int revision,
    String txId,
    LinkPlan plan,
    String expectedGeneration,
  ) => _command(expectedGeneration, () async {
    final goal = await _current(goalId, revision);
    final today = LocalDate.fromDateTime(clock());
    final snapshot = await _snapshot(today);
    final tx = snapshot.entries.where((t) => t.id == txId).firstOrNull;
    require(tx != null, 'This entry is no longer available.');
    GoalLinkEngine.validateLink(snapshot, goal, tx!, plan, today);
    final updated = goal.copyWith(
      revision: addExact(goal.revision, 1),
      updatedAt: _updatedAt(goal),
    );
    final now = clock().millisecondsSinceEpoch;
    final link = GoalLink(
      id: const Uuid().v4(),
      goalId: goalId,
      cycle: goal.cycle,
      txId: txId,
      amountMinor: plan.amount,
      role: plan.role,
      sources: {
        for (final e in plan.sources.entries)
          if (e.value > 0) e.key: e.value,
      },
      holdAccountId: plan.hold > 0 ? plan.holdAccountId : null,
      holdMinor: plan.hold,
      rereservedMinor: plan.rereserve,
      createdAt: now,
      updatedAt: now,
    );
    final allocation = GoalLinkEngine.allocated(snapshot, goalId);
    await _upsert(updated);
    await _event(updated, plan.role == GoalLink.refund ? 'refund' : 'link');
    for (final e in link.sources.entries) {
      await _setAllocation(
        goalId,
        e.key,
        subtractExact(allocation[e.key] ?? 0, e.value),
      );
      await _event(updated, 'use', account: e.key, delta: -e.value);
    }
    if (link.holdMinor > 0) {
      await _event(updated, 'hold', account: link.holdAccountId);
    }
    if (link.rereservedMinor > 0) {
      await _setAllocation(
        goalId,
        tx.accountId,
        addExact(allocation[tx.accountId] ?? 0, link.rereservedMinor),
      );
      await _event(
        updated,
        'rereserve',
        account: tx.accountId,
        delta: link.rereservedMinor,
      );
    }
    await _putLink(link);
    return link.id;
  });

  /// Removes a link. Reservations already released stay released (the money has left the account); a
  /// card hold becomes an ordinary reservation again; a refund's re-reservation stays reserved.
  Future<void> unlink(
    String goalId,
    int revision,
    String linkId,
    String expectedGeneration,
  ) => _command(expectedGeneration, () async {
    final goal = await _current(goalId, revision);
    final link = await _currentLink(goalId, linkId);
    if (link.spends) {
      final snapshot = await _snapshot(LocalDate.fromDateTime(clock()));
      final cycleGoal = goal.copyWith(cycle: link.cycle);
      require(
        GoalLinkEngine.spent(snapshot, cycleGoal) >= link.amountMinor,
        'Unlink this cycle’s refunds before removing this purchase.',
      );
    }
    final updated = goal.copyWith(
      revision: addExact(goal.revision, 1),
      updatedAt: _updatedAt(goal),
    );
    await (runtime.db.delete(
      runtime.db.goalLinks,
    )..where((l) => l.id.equals(linkId))).go();
    await _upsert(updated);
    await _event(updated, 'unlink');
  });

  /// D1: releases the money held for a card purchase (by hand, or after the card payment is recorded).
  Future<void> releaseHold(
    String goalId,
    int revision,
    String linkId,
    String expectedGeneration,
  ) => _command(expectedGeneration, () async {
    final goal = await _current(goalId, revision);
    final link = await _currentLink(goalId, linkId);
    require(
      link.holdMinor > 0,
      'Nothing is waiting for a card payment on this purchase.',
    );
    final allocation =
        (await (runtime.db.select(runtime.db.goalAllocations)..where(
                  (a) => a.goalId.equals(goalId) & a.accountId.equals(link.holdAccountId!),
                ))
                .getSingleOrNull())
            ?.amountMinor ??
        0;
    require(
      allocation >= link.holdMinor,
      'Goal records need review: the hold is larger than the reservation.',
    );
    final updated = goal.copyWith(
      revision: addExact(goal.revision, 1),
      updatedAt: _updatedAt(goal),
    );
    final now = clock().millisecondsSinceEpoch;
    await _setAllocation(
      goalId,
      link.holdAccountId!,
      subtractExact(allocation, link.holdMinor),
    );
    await _event(
      updated,
      'holdRelease',
      account: link.holdAccountId,
      delta: -link.holdMinor,
    );
    await _putLink(
      link.copyWith(
        holdMinor: 0,
        holdAccountId: null,
        updatedAt: now < link.updatedAt ? link.updatedAt : now,
        revision: addExact(link.revision, 1),
      ),
    );
    await _upsert(updated);
  });

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    runtime.startup.removeListener(_onStartup);
    runtime.datasetGeneration.removeListener(_onGeneration);
    await _stop();
    await _pending;
    state.dispose();
    ready.dispose();
    if (identical(_instances[runtime], this)) _instances[runtime] = null;
  }
}

/// Polling and database subscriptions are active only
/// remain after the last UI consumer leaves. Last successful value is retained.
class _ObservedGoalsState extends ValueNotifier<GoalsSnapshot> {
  _ObservedGoalsState(this.firstListener, this.lastListener) : super(const GoalsSnapshot());
  final VoidCallback firstListener, lastListener;
  @override
  void addListener(VoidCallback listener) {
    final wasObserved = hasListeners;
    super.addListener(listener);
    if (!wasObserved) firstListener();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) lastListener();
  }
}
