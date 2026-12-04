import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/data/shared_module.dart';
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/shared_accounts.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_codec.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';

/// Scalar optimistic token; record ordering is not identity. Never stores a runtime object in a draft.
String sourcesUiToken(SourcesSnapshot snapshot) {
  final rows = SourcesCodec.encode(snapshot);
  return jsonEncode({for (final key in rows.keys.toList()..sort()) key: rows[key]});
}

class SourcesUiReady extends SourcesReady {
  SourcesUiReady(
    super.snapshot,
    super.ledger,
    super.generation,
    this.legacy,
    this.balances,
    this.reconciliations, {
    this.unavailable = const {},
    this.accounts = const [],
  });

  /// Entries F5 must not offer (trash, old People records).
  final Set<String> unavailable;
  final SharedSnapshot legacy;
  late final String token = sourcesUiToken(snapshot);
  final List<CounterpartyBalance> balances;
  final Map<SourceKind, Reconciliation> reconciliations;

  /// 0.6 F4: every shared account, in account order ([SharedAccounts.of]). [snapshot] already carries the default
  /// bindings a save would store, so screens and saves see the same records.
  final List<SharedAccount> accounts;

  SharedAccount? account(SourceKind kind) => accounts.where((a) => a.kind == kind).firstOrNull;

  /// Unaccounted of [kind] (signed like a balance), or 0.
  int unaccounted(SourceKind kind) => reconciliations[kind]?.unassigned ?? 0;
}

/// Owned UI read adapter. Sources, old People, ledger and all recorded-date balances are coherent.
/// No reads/listeners before observation; epoch/generation checks discard replaced or detached reads.
class SourcesUiAdapter {
  SourcesUiAdapter(this.runtime) {
    state = _Observed(_start, _stop);
  }
  static final _instances = Expando<SourcesUiAdapter>();
  static SourcesUiAdapter of(OrbitRuntime runtime) => _instances[runtime] ??= SourcesUiAdapter(runtime);
  final OrbitRuntime runtime;
  late final ValueNotifier<SourcesLoadState> state;
  StreamSubscription<void>? _subscription;
  Future<void>? _pending;
  bool _active = false, _disposed = false, _again = false;
  int _epoch = 0;

  void _start() {
    if (_active || _disposed) return;
    _active = true;
    runtime.startup.addListener(_changed);
    runtime.datasetGeneration.addListener(_changed);
    final db = runtime.db;
    _subscription = db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            db.sharedSourceRecords,
            db.sharedRecords,
            db.txs,
            db.accounts,
            db.groups,
            db.categories,
            db.tags,
            db.currencies,
            db.trash,
          ]),
        )
        .listen((_) => _changed(), onError: (Object _) => _invalid(retryable: true));
    _changed();
  }

  void _stop() {
    _active = false;
    _epoch++;
    runtime.startup.removeListener(_changed);
    runtime.datasetGeneration.removeListener(_changed);
    unawaited(_subscription?.cancel());
    _subscription = null;
    state.value = const SourcesLoading();
  }

  void _changed() {
    if (!_active || _disposed) return;
    _epoch++;
    state.value = runtime.startup.value is StartupRecoveryFailed
        ? const SourcesUnavailable('Finish data recovery before opening People.')
        : const SourcesLoading();
    unawaited(refresh());
  }

  void _invalid({bool retryable = false}) {
    if (!_active || _disposed) return;
    _epoch++;
    state.value = retryable
        ? const SourcesUnavailable('Shared records could not be loaded.', retryable: true)
        : const SourcesUnavailable('Shared records need review. Open Backup & restore to check data integrity.');
  }

  Future<void> refresh() {
    if (!_active || _disposed) return Future.value();
    if (_pending != null) {
      _again = true;
      return _pending!;
    }
    return _pending = _read().whenComplete(() => _pending = null);
  }

  Future<void> _read() async {
    do {
      _again = false;
      if (!_active || _disposed || runtime.startup.value is! StartupReady) return;
      final epoch = _epoch, generation = runtime.datasetGeneration.value;
      try {
        final value = await runtime.boundary.read(
          () => runtime.db.transaction(() async {
            final ledger = await OrbitDao(runtime.db).snapshot();
            final sources = await SourcesStore(runtime.db).snapshot();
            final legacy = await SharedStore(runtime.db).snapshot();
            final trash = {for (final row in await runtime.db.select(runtime.db.trash).get()) row.id};
            validateSharedSnapshot(legacy, ledger, unavailable: {...sources.linkedTxIds, ...trash});
            final activeIds = {
              for (final account in ledger.accounts)
                if (!account.deleted) account.id,
            };
            final repairable = {
              for (final binding in sources.bindings)
                if ((binding.kind == SourceKind.splitwise || binding.kind == SourceKind.splitkaro) &&
                    !activeIds.contains(binding.accountId) &&
                    !sources.bills.any((bill) => bill.source == binding.kind))
                  binding,
            };
            // Exclude an orphan that has no accounting history from the read model.
            // Keep the original binding visible to source setup so repair can confirm it.
            final checked = repairable.isEmpty
                ? sources
                : sources.copyWith(
                    bindings: sources.bindings.where((binding) => !repairable.contains(binding)).toList(),
                  );
            validateSources(checked, ledger, shared: SharedCodec.encode(legacy));
            // 0.6 F4: what a save would store (default bindings by name), so tokens and balances match the save.
            final valid = SharedAccounts.bindDefaults(checked, ledger);
            final view = SharedAccounts.bindDefaults(sources, ledger);
            final shared = SharedAccounts.of(valid, ledger);
            // Both ledger and source records cover all recorded dates, including future entries.
            final accountBalances = balancesBeforeEpoch(ledger.txs, 9223372036854775807);
            final reconciliations = <SourceKind, Reconciliation>{};
            final ignore = {...trash, ...SharedEngine.ownedTxIds(legacy)};
            for (final a in shared) {
              final value = SourcesEngine.reconcile(
                valid,
                a.kind,
                accountBalances[a.account.id] ?? 0,
                ledger: ledger,
                ignore: ignore,
              );
              subtractExact(value.accountBalance, value.assigned); // Refuse out-of-range Unassigned, never wrap.
              reconciliations[a.kind] = value;
            }
            return SourcesUiReady(
              view,
              ledger,
              generation,
              legacy,
              List.unmodifiable(SourcesEngine.balances(valid, ledger: ledger, ignore: ignore)),
              Map.unmodifiable(reconciliations),
              unavailable: Set.unmodifiable(ignore),
              accounts: List.unmodifiable(shared),
            );
          }),
        );
        if (_active &&
            !_disposed &&
            epoch == _epoch &&
            generation == runtime.datasetGeneration.value &&
            runtime.startup.value is StartupReady) {
          state.value = value;
        }
      } catch (error) {
        if (_active && !_disposed && epoch == _epoch && generation == runtime.datasetGeneration.value) {
          _invalid(retryable: error is! FormatException && error is! RuleViolation);
        }
      }
    } while (_again && _active && !_disposed);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _stop();
    _disposed = true;
    await _pending;
    state.dispose();
    if (identical(_instances[runtime], this)) _instances[runtime] = null;
  }
}

/// Thin UI intentions on existing repository APIs; these never post or mutate ledger rows themselves.
abstract final class SourcesUiActions {
  static const changed = 'Shared records changed. Reopen this form to review the latest records.';
  static void _expected(SourcesSnapshot snapshot, String token) => require(sourcesUiToken(snapshot) == token, changed);

  static Future<String?> setup(
    LedgerStore store,
    int generation,
    String token,
    SourceKind source,
    String accountId, {
    Counterparty? person,
  }) => SourcesRepository(store).saveRecords(generation, (current) {
    final existing = person == null ? null : current.counterparty(person.id);
    if (current.accountOf(source) == accountId && (person == null || existing == person)) return current;
    _expected(current, token);
    require(
      person == null ||
          (source != SourceKind.splitwise &&
              existing == null &&
              (person.group ? person.source == source : person.source == null)),
      changed,
    );
    return current.copyWith(
      bindings: [
        ...current.bindings.where((b) => b.kind != source),
        SourceBinding(kind: source, accountId: accountId),
      ],
      counterparties: [...current.counterparties, ?person],
    );
  });

  /// "Merge people" (PLAN §18.3 E): [ids] (two or more people, none archived) become one global person named
  /// [name], kept under the first id. Every bill, tag, group and assignment moves with them; balances per shared
  /// account stay the same. Two Splitwise people, or two people on the same bill, cannot be merged. Own rows only.
  static Future<String?> merge(LedgerStore store, int generation, String token, List<String> ids, String name) =>
      SourcesRepository(store).saveRecords(generation, (current) {
        _expected(current, token);
        require(name.trim().isNotEmpty, 'Enter a name for this person.');
        final parties = [for (final id in ids) current.counterparty(id)];
        require(
          ids.toSet().length == ids.length &&
              parties.length >= 2 &&
              parties.every((p) => p != null && !p.group && !p.archived),
          'Choose at least two people.',
        );
        require(parties.where((p) => p!.externalId != null).length <= 1, 'Two Splitwise people cannot be merged.');
        require(
          current.splits.every((x) => x.participants.where((p) => ids.contains(p.who)).length <= 1),
          'Some of these people are on the same bill, so they cannot be merged.',
        );
        return mergePeople(current, [(ids, name)]);
      });

  /// D5: tags an older source-account entry with a person ([counterpartyId]) or clears the tag (null). No ledger
  /// change; the entry's effect moves between "Unassigned" and that person's line. Own rows only.
  static Future<String?> tag(LedgerStore store, int generation, String token, String txId, String? counterpartyId) =>
      SourcesRepository(store).saveRecords(generation, (current) {
        if (current.tags.where((t) => t.txId == txId).firstOrNull?.counterpartyId == counterpartyId) return current;
        _expected(current, token);
        require(!current.linkedTxIds.contains(txId), 'This entry is already part of a shared bill.');
        if (counterpartyId != null) {
          final person = current.counterparty(counterpartyId);
          require(person != null && !person.archived, changed);
        }
        return current.copyWith(
          tags: [
            ...current.tags.where((t) => t.txId != txId),
            if (counterpartyId != null) EntryTag(txId: txId, counterpartyId: counterpartyId),
          ],
        );
      });

  /// D6: counts your own share of [bill] on [day] (a private month) or, with null, on the bill's own date. Only the
  /// own-share expense moves; the bank side and Splitwise's date stay. Refused when the bill changed meanwhile.
  static Future<AtomicResult> privateMonth(LedgerStore store, int generation, SourceBill bill, int? day) {
    final next = day == bill.date ? null : day;
    if (next == bill.privateDate) return Future.value(const Saved([]));
    return SourcesRepository(store)
        .applyBill(generation, bill.copyWith(privateDate: next, revision: bill.revision + 1));
  }

  /// A new manual record. [adopt]: an existing entry (for example a captured debit, "Shared bill…") rewritten into
  /// that part of the bill instead of creating one; refused if it changed since [expectedUpdatedAt] was read.
  static Future<AtomicResult> record(
    LedgerStore store,
    int generation,
    String token,
    SourceBill bill, {
    Map<EntryRole, String> adopt = const {},
    Map<String, int> expectedUpdatedAt = const {},
  }) => SourcesRepository(store).applyBill(
    generation,
    bill,
    adopt: adopt,
    expectedUpdatedAt: expectedUpdatedAt,
    records: (after) {
      // New manual record only. Repository already checked its original revision; retry returns AlreadySaved.
      final before = after.copyWith(
        bills: after.bills.where((b) => b.id != bill.id).toList(),
        roles: after.roles.where((r) => r.billId != bill.id).toList(),
      );
      _expected(before, token);
      return after;
    },
  );
}

/// 0.6 F4 intentions: people, groups and split bills. Own rows go through `saveRecords`; bills and splits through
/// `applySplitBill` (one atomic step with their entries).
abstract final class SharedMoneyActions {
  static const duplicateName = 'Someone with this name already exists.';
  static const changed = SourcesUiActions.changed;

  /// Whether you can rename or archive [c] by hand: Splitwise people and groups follow Sync.
  static bool editable(Counterparty c) => c.group ? c.source!.manual : c.externalId == null;

  /// Live people (global; [source] null) or groups of [source] whose name matches [name] (case-insensitive,
  /// trimmed).
  static List<Counterparty> sameName(SourcesSnapshot s, SourceKind? source, String name, {String? except}) {
    final key = name.trim().toLowerCase();
    return [
      for (final c in s.counterparties)
        if (c.source == source && !c.archived && c.id != except && c.name.trim().toLowerCase() == key) c,
    ];
  }

  /// Adds a person (global, [Counterparty.source] null) or a group of one shared account (with [members]).
  /// [allowDuplicate]: you chose to keep a second one with the same name instead of "Use existing". Returns null
  /// after commit or a plain refusal.
  static Future<String?> addParty(
    LedgerStore store,
    int generation,
    Counterparty party, {
    List<String> members = const [],
    bool allowDuplicate = false,
  }) async {
    return SourcesRepository(store).saveRecords(generation, (current) {
      if (current.counterparty(party.id) case final existing?) {
        require(existing == party, changed);
        return current;
      }
      require(party.group == (party.source != null), changed);
      require(party.source?.manual ?? true, 'Splitwise groups come from Sync.');
      require(party.externalId == null && !party.archived, changed);
      require(party.name.trim().isNotEmpty, 'Enter a name.');
      require(party.source == null || current.accountOf(party.source!) != null, 'Add this shared account first.');
      require(
        allowDuplicate || sameName(current, party.source, party.name).where((c) => c.group == party.group).isEmpty,
        duplicateName,
      );
      require(party.group || members.isEmpty, changed);
      return _withMembers(current.copyWith(counterparties: [...current.counterparties, party]), party, members);
    });
  }

  /// Renames a hand-made person or group and, for a group, replaces its members.
  static Future<String?> editParty(
    LedgerStore store,
    int generation,
    String id, {
    required String name,
    List<String>? members,
  }) => SourcesRepository(store).saveRecords(generation, (current) {
    final party = current.counterparty(id);
    require(party != null && editable(party) && !party.archived, changed);
    require(name.trim().isNotEmpty, 'Enter a name.');
    final renamed = current.copyWith(
      counterparties: [for (final c in current.counterparties) c.id == id ? c.copyWith(name: name.trim()) : c],
    );
    return members == null || !party!.group ? renamed : _withMembers(renamed, party, members);
  });

  /// Archives (or restores) a person or group: history and balances stay; it is no longer offered for new bills.
  static Future<String?> archive(LedgerStore store, int generation, String id, {bool archived = true}) =>
      SourcesRepository(store).saveRecords(generation, (current) {
        final party = current.counterparty(id);
        require(party != null && editable(party), changed);
        return current.copyWith(
          counterparties: [for (final c in current.counterparties) c.id == id ? c.copyWith(archived: archived) : c],
        );
      });

  static Future<String?> addToGroups(
    LedgerStore store,
    int generation,
    String token,
    String personId,
    Set<String> groupIds,
  ) => SourcesRepository(store).saveRecords(generation, (current) {
    final person = current.counterparty(personId);
    require(person != null && !person.group && !person.archived, 'Choose an active person.');
    var updated = current;
    for (final id in groupIds) {
      final group = current.counterparty(id);
      require(group != null && group.group && !group.archived && group.source!.manual, 'Choose an active group.');
      if (current.members.any((m) => m.groupId == id && m.counterpartyId == personId)) continue;
      SourcesUiActions._expected(current, token);
      updated = updated.copyWith(
        members: [
          ...updated.members,
          GroupMember(groupId: group!.id, counterpartyId: personId),
        ],
      );
    }
    return updated;
  });

  static SourcesSnapshot _withMembers(SourcesSnapshot s, Counterparty group, List<String> members) {
    require(members.toSet().length == members.length, 'Each person can be in a group only once.');
    for (final id in members) {
      final p = s.counterparty(id);
      require(p != null && !p.group && !p.archived, 'Choose people, not groups.');
    }
    final kept = [
      for (final m in s.members)
        if (m.groupId != group.id || members.contains(m.counterpartyId)) m,
    ];
    return s.copyWith(
      members: [
        ...kept,
        for (final id in members)
          if (!kept.any((m) => m.groupId == group.id && m.counterpartyId == id))
            GroupMember(groupId: group.id, counterpartyId: id),
      ],
    );
  }

  /// Saves a new or edited split bill. [token]: the snapshot the form was opened on (refused if it changed).
  static Future<AtomicResult> saveSplit(
    LedgerStore store,
    int generation,
    String token,
    SourceBill bill,
    BillSplit split, {
    Map<EntryRole, String> adopt = const {},
    Map<String, int> expectedUpdatedAt = const {},
  }) => SourcesRepository(store).applySplitBill(
    generation,
    bill,
    split,
    adopt: adopt,
    expectedUpdatedAt: expectedUpdatedAt,
    records: (after) {
      final before = after.copyWith(
        bills: [
          for (final b in after.bills)
            if (b.id != bill.id) b,
        ],
        roles: after.roles.where((r) => r.billId != bill.id).toList(),
        splits: after.splits.where((x) => x.billId != bill.id).toList(),
      );
      final origin = SourcesCodec.decode(_rowsOf(token));
      final originOthers = origin.copyWith(
        bills: origin.bills.where((b) => b.id != bill.id).toList(),
        roles: origin.roles.where((r) => r.billId != bill.id).toList(),
        splits: origin.splits.where((x) => x.billId != bill.id).toList(),
      );
      require(sourcesUiToken(before) == sourcesUiToken(originOthers), SourcesUiActions.changed);
      return after;
    },
  );

  /// Deletes a bill made in Orbit: its entries go to the bin (Undo restores them by saving [bill] back).
  static Future<AtomicResult> delete(LedgerStore store, int generation, SourceBill bill) =>
      SourcesRepository(store).applyManual(generation, SourcesEngine.deleted(bill));

  /// Gives [amount] (typed, > 0) of [source]'s Unaccounted to a person or group (§18.11 item 4). No ledger entry.
  /// Any amount is allowed; more than Unaccounted holds leaves it negative (§18.14).
  static Future<String?> assign(
    LedgerStore store,
    int generation, {
    required SourceKind source,
    required String counterpartyId,
    required int amount,
    required int date,
    bool? theyOweMe,
  }) => SourcesRepository(store).assign(
    generation,
    source: source,
    counterpartyId: counterpartyId,
    amount: amount,
    date: date,
    theyOweMe: theyOweMe,
  );

  /// Lend, borrow or settle up: a new money record (transfer only).
  static Future<AtomicResult> money(LedgerStore store, int generation, SourceBill bill) {
    require(bill.kind == BillKind.money && bill.revision == 1, changed);
    return SourcesRepository(store).applyManual(generation, bill);
  }

  static Map<String, String> _rowsOf(String token) => {
    for (final e in (jsonDecode(token) as Map<String, dynamic>).entries) e.key: e.value as String,
  };
}

class _Observed extends ValueNotifier<SourcesLoadState> {
  _Observed(this.first, this.last) : super(const SourcesLoading());
  final VoidCallback first, last;
  @override
  void addListener(VoidCallback listener) {
    final had = hasListeners;
    super.addListener(listener);
    if (!had) first();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) last();
  }
}
