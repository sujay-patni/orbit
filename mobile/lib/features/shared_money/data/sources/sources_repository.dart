import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/shared_accounts.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

/// F5 slice 3 (PLAN §5.2, §7.2): the only way F5 changes its records and the entries its bills are made of.
///
/// - [applyBill]: entries plus F5's own rows in one `store.atomic` block, opened with source
///   `(splitwise | shared-manual, externalId, bill revision)` and owner `shared-sources`. The bill's revision is F5's
///   own counter: the caller passes the stored revision + 1, so a double tap or retry answers `AlreadySaved` and a
///   change made meanwhile by someone else is refused ([changedMessage]). Nothing is written through `OrbitDao`.
/// - [saveRecords]: own rows only (people, links, review state), ruling 3: boundary + one transaction + generation.
///
/// Every write validates the whole sources section against the ledger it will sit beside before committing.
class SourcesRepository {
  SourcesRepository(this.store, {String Function()? newId, int Function()? clock})
    : _newId = newId ?? (() => const Uuid().v4()),
      _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);
  final LedgerStore store;
  final String Function() _newId;
  final int Function() _clock;

  OrbitRuntime get runtime => store.runtime;

  static const changedMessage = 'This shared bill changed meanwhile. Reopen it before saving.';
  static const replacedMessage = LedgerStore.replacedMessage;
  static const notReadyMessage = LedgerStore.notReadyMessage;

  /// The `entry_sources` key of [b]: Splitwise expense id, or the manual record's own id.
  static EntrySource sourceOf(SourceBill b) =>
      EntrySource(SourcesGuards.kindOf(b.source), b.source == SourceKind.splitwise ? b.externalId : b.id, b.revision);

  /// The stored records, read under the boundary (never inside a write).
  Future<SourcesSnapshot> load() => runtime.boundary.read(() => SourcesStore(runtime.db).snapshot());

  /// Writes [next] (revision = stored revision + 1, or 1 for a new bill) and its entries, plus any further
  /// own-row change in [records] (for example marking the review item accepted), in one atomic block.
  ///
  /// [adopt]: existing unlinked entries rewritten into a part of the bill (examples B, F); [expectedUpdatedAt]
  /// the `updatedAt` each adopted entry had when the screen read it. Returns the store's result: `Saved` (ids of
  /// the entries created), `AlreadySaved` (same revision seen: nothing written), `Refused`, `Failed`.
  /// [dryRun]: the same block through `store.check` (contract item 6), always rolled back; a forecast only.
  Future<AtomicResult> applyBill(
    int expectedDatasetGeneration,
    SourceBill next, {
    Map<EntryRole, String> adopt = const {},
    Map<String, int> expectedUpdatedAt = const {},
    PaidTransferChoice? paidTransferChoice,
    SourcesSnapshot Function(SourcesSnapshot)? records,
    bool dryRun = false,
  }) => (dryRun ? store.check : store.atomic)(
    expectedDatasetGeneration,
    (w) async {
      final dao = OrbitDao(w.db);
      final ledger = await dao.snapshot();
      // §18.11 item 3: a Shared account named like a default is bound to it on the first shared-money save.
      final before = SharedAccounts.bindDefaults(await SourcesStore(w.db).snapshot(), ledger);
      final stored = before.bill(next.id);
      if ((stored?.revision ?? 0) + 1 != next.revision ||
          stored != null && (stored.source != next.source || stored.externalId != next.externalId)) {
        w.refuse(changedMessage);
      }
      final txs = ledger.txs;
      final plan = _rule(
        w,
        () => SourcesEngine.plan(before, next, txs, adopt: adopt, paidTransferChoice: paidTransferChoice),
      );
      final byId = {for (final t in txs) t.id: t};
      final adopted = adopt.values.toSet();
      final roles = [...plan.roles];
      for (final change in plan.changes) {
        switch (change) {
          case CreateEntry(:final entry):
            final id = _newId();
            await w.save(SingleEntry(_entry(id, entry, _clock())));
            roles.add(RoleLink(txId: id, billId: next.id, role: entry.role));
          case UpdateEntry(:final txId, :final entry):
            await w.edit([_rewrite(byId[txId]!, entry)], expectedUpdatedAt: _expected(expectedUpdatedAt, txId));
            if (adopted.contains(txId)) await w.link([txId]);
          case ReleaseEntry(:final txId, :final entry):
            await w.edit([_rewrite(byId[txId]!, entry)], expectedUpdatedAt: _expected(expectedUpdatedAt, txId));
            await w.unlink([txId]);
          case TrashEntry(:final txId):
            // The entry_sources link stays: the bin entry can only come back through People.
            await w.trash([txId]);
        }
      }
      var after = before.copyWith(
        bills: [
          for (final b in before.bills)
            if (b.id != next.id) b,
          next,
        ],
        roles: [
          for (final r in before.roles)
            if (r.billId != next.id) r,
          ...roles,
        ],
      );
      if (records != null) after = _rule(w, () => records(after));
      await _validate(after, w);
      await SourcesStore(w.db).put(after);
    },
    source: sourceOf(next),
    owner: SourcesGuards.key,
  );

  /// Own rows only (ruling 3). Returns a user-safe refusal, or null after commit. The change may not touch
  /// bills or roles in a way the ledger does not back: those go through [applyBill].
  Future<String?> saveRecords(int expectedDatasetGeneration, SourcesSnapshot Function(SourcesSnapshot) change) =>
      runtime.boundary.mutate(
        () => runtime.db.transaction(() async {
          if (runtime.startup.value is! StartupReady) return notReadyMessage;
          if (expectedDatasetGeneration != runtime.datasetGeneration.value) return replacedMessage;
          final ledger = await OrbitDao(runtime.db).snapshot();
          final stored = await SourcesStore(runtime.db).snapshot();
          // §18.11 item 3: a Shared account named like a default is bound to it on the first shared-money save.
          final before = SharedAccounts.bindDefaults(stored, ledger);
          final SourcesSnapshot after;
          try {
            after = change(before);
            if (after == before) return null;
            if (!_sameLedgerPart(before, after)) return changedMessage;
            validateSources(after, ledger, shared: await _sharedRows(runtime));
          } on RuleViolation catch (e) {
            return e.message;
          }
          await SourcesStore(runtime.db).put(after);
          return null;
        }),
      );

  /// Bills and roles decide entries; they change only together with the entries ([applyBill]).
  static bool _sameLedgerPart(SourcesSnapshot a, SourcesSnapshot b) =>
      const SourcesSnapshot().copyWith(bills: a.bills, roles: a.roles, splits: a.splits) ==
      const SourcesSnapshot().copyWith(bills: b.bills, roles: b.roles, splits: b.splits);

  // ---------------------------------------------------------------- 0.6 F4 shared accounts

  /// The name of the account group new default shared accounts go into (type Shared).
  static const sharedGroupName = 'Shared';

  static const existsMessage = 'An account with this name already exists. Change its type to Shared in Accounts.';

  /// Creates the default shared account [source] (Splitwise, Splitkaro or Borrow) in a group of type Shared, in the
  /// main currency, and binds it. Only when no shared account is that default yet (§18.11 item 3): an existing account
  /// with the same name is never duplicated or merged; you change its type to Shared instead.
  Future<(AtomicResult, Account?)> createSourceAccount(
    int generation,
    SourceKind source, {
    required String currency,
    required String? expectedBinding,
  }) async {
    final name = source.defaultName;
    if (name == null) return (const Refused('This shared account cannot be set up automatically.'), null);
    Account? created;
    final result = await store.atomic(generation, (w) async {
      final sources = SourcesStore(w.db);
      final ledger = await OrbitDao(w.db).snapshot();
      final before = SharedAccounts.bindDefaults(await sources.snapshot(), ledger);
      final binding = before.accountOf(source);
      final bound = ledger.accounts.where((a) => a.id == binding && !a.deleted).firstOrNull;
      if (bound != null) return;
      if (binding != expectedBinding || ledger.currencies.where((c) => c.main).firstOrNull?.code != currency) {
        w.refuse('Source account details changed. Review setup again.');
      }
      if (ledger.accounts.any(
        (a) => !a.deleted && SharedAccounts.normalized(a.name) == SharedAccounts.normalized(name),
      )) {
        w.refuse(existsMessage);
      }
      final groups = [...ledger.groups]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      final group = groups.where((g) => g.kind == GroupKind.shared).firstOrNull;
      final newGroup = group == null
          ? AccountGroup(
              id: _newId(),
              name: sharedGroupName,
              kind: GroupKind.shared,
              sortOrder: ledger.groups.fold(0, (n, g) => n > g.sortOrder ? n : g.sortOrder) + 1,
            )
          : null;
      final account = Account(
        id: _newId(),
        name: name,
        groupId: (group ?? newGroup!).id,
        currency: currency,
        hidden: false,
        note: 'Created by $name setup',
        sortOrder: ledger.accounts.fold(0, (n, a) => n > a.sortOrder ? n : a.sortOrder) + 1,
      );
      final after = before.copyWith(
        bindings: [
          ...before.bindings.where((b) => b.kind != source),
          SourceBinding(kind: source, accountId: account.id),
        ],
      );
      // Validate the proposed account against its new binding inside this transaction.
      await sources.put(after);
      await w.createAccount(account, newGroup: newGroup);
      await _validate(after, w);
      created = account;
    });
    return (result, result is Saved ? created : null);
  }

  Future<AtomicResult> undoSourceAccount(int generation, SourceKind source, Account account) =>
      store.atomic(generation, (w) async {
        final store = SourcesStore(w.db);
        final snapshot = await store.snapshot();
        if (snapshot.accountOf(source) != account.id) w.refuse('The source binding changed.');
        final next = snapshot.copyWith(bindings: snapshot.bindings.where((b) => b.kind != source).toList());
        await store.put(next);
        await w.removeUnusedAccount(account);
        await _validate(next, w);
      });

  /// Gives [amount] (> 0, typed) of shared account [source]'s Unaccounted to person or group [to] (§18.11 item 4,
  /// §18.14). Read inside one transaction so the direction follows the current Unaccounted (or [theyOweMe]); any
  /// amount is allowed and may leave Unaccounted negative. No ledger entry is written. Returns null after commit,
  /// or a plain refusal.
  Future<String?> assign(
    int expectedDatasetGeneration, {
    required SourceKind source,
    required String counterpartyId,
    required int amount,
    required int date,
    bool? theyOweMe,
    String note = '',
  }) {
    final id = _newId();
    return runtime.boundary.mutate(
      () => runtime.db.transaction(() async {
        if (runtime.startup.value is! StartupReady) return notReadyMessage;
        if (expectedDatasetGeneration != runtime.datasetGeneration.value) return replacedMessage;
        final ledger = await OrbitDao(runtime.db).snapshot();
        final before = SharedAccounts.bindDefaults(await SourcesStore(runtime.db).snapshot(), ledger);
        try {
          final account = ledger.accounts.where((a) => a.id == before.accountOf(source)).firstOrNull;
          final to = before.counterparty(counterpartyId);
          if (account == null || account.deleted) return 'This shared account is missing.';
          if (to == null) return 'This person or group is missing.';
          // The same Unaccounted People shows: bin entries and old People records' entries never count.
          final trash = {for (final row in await runtime.db.select(runtime.db.trash).get()) row.id};
          final legacy = SharedEngine.ownedTxIds(await SharedStore(runtime.db).snapshot());
          final r = SourcesEngine.reconcile(
            before,
            source,
            balancesBeforeEpoch(ledger.txs, 9223372036854775807)[account.id] ?? 0,
            ledger: ledger,
            ignore: {...trash, ...legacy},
          );
          final assignment = SourcesEngine.assign(
            id: id,
            source: source,
            to: to,
            amount: amount,
            unaccounted: r.unassigned,
            currency: account.currency,
            date: date,
            theyOweMe: theyOweMe,
            note: note,
          );
          final after = before.copyWith(assignments: [...before.assignments, assignment]);
          validateSources(after, ledger, shared: await _sharedRows(runtime));
          await SourcesStore(runtime.db).put(after);
          return null;
        } on RuleViolation catch (e) {
          return e.message;
        }
      }),
    );
  }

  /// [applyBill] for records made in Orbit (settle up, lend, borrow, delete): an `AlreadySaved` answer whose stored
  /// bill differs from [next] means another screen saved first, and is [Refused].
  Future<AtomicResult> applyManual(int expectedDatasetGeneration, SourceBill next) async {
    final result = await applyBill(expectedDatasetGeneration, next);
    if (result is AlreadySaved && (await load()).bill(next.id) != next) return const Refused(changedMessage);
    return result;
  }

  /// Writes a bill made with "Split a bill" (or its edit) together with its [split], in one atomic step.
  /// [split] null removes the bill's split.
  ///
  /// The store answers `AlreadySaved` for a revision it has seen. That is a harmless retry only when the stored
  /// bill and split are exactly [next] and [split]; a different edit made from an older screen is [Refused].
  Future<AtomicResult> applySplitBill(
    int expectedDatasetGeneration,
    SourceBill next,
    BillSplit? split, {
    Map<EntryRole, String> adopt = const {},
    Map<String, int> expectedUpdatedAt = const {},
    SourcesSnapshot Function(SourcesSnapshot)? records,
    bool dryRun = false,
  }) async {
    final result = await applyBill(
      expectedDatasetGeneration,
      next,
      adopt: adopt,
      expectedUpdatedAt: expectedUpdatedAt,
      dryRun: dryRun,
      records: (after) {
        final withSplit = SourcesEngine.withSplit(after, next.id, split);
        return records == null ? withSplit : records(withSplit);
      },
    );
    if (result is AlreadySaved && !dryRun) {
      final stored = await load();
      if (stored.bill(next.id) != next || stored.splitOf(next.id) != split) return const Refused(changedMessage);
    }
    return result;
  }

  static Future<SharedSnapshotRows> _sharedRows(OrbitRuntime r) async => {
    for (final row in await r.db.select(r.db.sharedRecords).get()) row.recordKey: row.json,
  };

  static Future<void> _validate(SourcesSnapshot after, LedgerWriter w) async {
    final ledger = await OrbitDao(w.db).snapshot();
    final shared = {for (final row in await w.db.select(w.db.sharedRecords).get()) row.recordKey: row.json};
    _rule(w, () => validateSources(after, ledger, shared: shared));
  }

  static T _rule<T>(LedgerWriter w, T Function() body) {
    try {
      return body();
    } on RuleViolation catch (e) {
      w.refuse(e.message);
    }
  }

  static Map<String, int>? _expected(Map<String, int> all, String id) => all[id] == null ? null : {id: all[id]!};

  static int _ms(int epochDay) => LocalDate.ofEpochDay(epochDay).startOfDayEpochMs;

  static Tx _entry(String id, ProposedEntry e, int now) => Tx(
    id: id,
    type: e.type,
    date: _ms(e.date),
    accountId: e.accountId,
    toAccountId: e.toAccountId,
    amount: e.amount,
    toAmount: e.toAccountId == null ? null : e.amount,
    categoryId: e.type == TxType.expense ? e.categoryId : null,
    note: e.title,
    createdAt: now,
    updatedAt: now,
  );

  /// Keeps id, note, description, tags and time of day (when the day is unchanged); takes everything the bill decides.
  static Tx _rewrite(Tx t, ProposedEntry e) => t.copyWith(
    type: e.type,
    date: LocalDate.fromEpochMs(t.date).epochDay == e.date ? t.date : _ms(e.date),
    accountId: e.accountId,
    toAccountId: e.toAccountId,
    amount: e.amount,
    toAmount: e.toAccountId == null ? null : e.amount,
    categoryId: e.type == TxType.expense ? e.categoryId : null,
    currency: null,
    originalAmount: null,
  );
}
