import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:orbit/core/database/ledger_v15_migration.dart' show readLedgerOwnedTransactionIds, seedSystemCategories;
import 'package:orbit/core/database/orbit_database.dart' hide Recurring;
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/recurring_planner.dart';
import 'package:uuid/uuid.dart';

/// Room stores booleans as INTEGER 0/1.
int _b(bool v) => v ? 1 : 0;
bool _isTrue(int v) => v != 0;

/// Local recovery metadata; never exported, compared or replaced as portable data.
class RestoreReceipt {
  const RestoreReceipt({required this.operationId, required this.candidateFingerprint});
  final String operationId;
  final String candidateFingerprint;
  @override
  bool operator ==(Object other) =>
      other is RestoreReceipt && other.operationId == operationId && other.candidateFingerprint == candidateFingerprint;
  @override
  int get hashCode => Object.hash(operationId, candidateFingerprint);
}

/// Core ledger rows for snapshot, restore and the recycle bin.
/// Callers that need atomicity wrap calls in [OrbitDatabase.transaction], as Room's @Transaction does.
class OrbitDao {
  OrbitDao(this.db);
  final OrbitDatabase db;

  // ---- Row mapping ----

  static AccountGroup groupFrom(GroupRow r) =>
      AccountGroup(id: r.id, name: r.name, kind: r.kind, sortOrder: r.sortOrder);
  static GroupRow groupRow(AccountGroup g) => GroupRow(id: g.id, name: g.name, kind: g.kind, sortOrder: g.sortOrder);

  static Account accountFrom(AccountRow r) => Account(
    id: r.id,
    name: r.name,
    groupId: r.groupId,
    currency: r.currency,
    hidden: _isTrue(r.hidden),
    sortOrder: r.sortOrder,
    note: r.note,
    statementDay: r.statementDay,
    paymentDay: r.paymentDay,
    payFromAccountId: r.payFromAccountId,
    transferAsExpense: _isTrue(r.transferAsExpense),
    deleted: _isTrue(r.deleted),
    includeInTotals: _isTrue(r.includeInTotals),
  );
  static AccountRow accountRow(Account a) => AccountRow(
    id: a.id,
    name: a.name,
    groupId: a.groupId,
    currency: a.currency,
    hidden: _b(a.hidden),
    sortOrder: a.sortOrder,
    note: a.note,
    statementDay: a.statementDay,
    paymentDay: a.paymentDay,
    payFromAccountId: a.payFromAccountId,
    transferAsExpense: _b(a.transferAsExpense),
    deleted: _b(a.deleted),
    includeInTotals: _b(a.includeInTotals),
  );

  static Category categoryFrom(CategoryRow r) => Category(
    id: r.id,
    name: r.name,
    type: r.type,
    parentId: r.parentId,
    sortOrder: r.sortOrder,
    archived: _isTrue(r.archived),
  );
  static CategoryRow categoryRow(Category c) => CategoryRow(
    id: c.id,
    name: c.name,
    type: c.type,
    parentId: c.parentId,
    sortOrder: c.sortOrder,
    archived: _b(c.archived),
  );

  static Tx txFrom(TxRow r) => Tx(
    id: r.id,
    type: r.type,
    date: r.date,
    accountId: r.accountId,
    toAccountId: r.toAccountId,
    amount: r.amount,
    toAmount: r.toAmount,
    categoryId: r.categoryId,
    note: r.note,
    description: r.description,
    currency: r.currency,
    originalAmount: r.originalAmount,
    recurringId: r.recurringId,
    createdAt: r.createdAt,
    updatedAt: r.updatedAt,
    tags: r.tags,
    splitId: r.splitId,
    splitPart: r.splitPart,
    splitTotal: r.splitTotal,
    feeId: r.feeId,
  );
  static TxRow txRow(Tx t) => TxRow(
    id: t.id,
    type: t.type,
    date: t.date,
    accountId: t.accountId,
    toAccountId: t.toAccountId,
    amount: t.amount,
    toAmount: t.toAmount,
    categoryId: t.categoryId,
    note: t.note,
    description: t.description,
    currency: t.currency,
    originalAmount: t.originalAmount,
    recurringId: t.recurringId,
    createdAt: t.createdAt,
    updatedAt: t.updatedAt,
    tags: t.tags,
    splitId: t.splitId,
    splitPart: t.splitPart,
    splitTotal: t.splitTotal,
    feeId: t.feeId,
  );

  static Recurring recurringFrom(RecurringRow r) => Recurring(
    id: r.id,
    type: r.type,
    accountId: r.accountId,
    toAccountId: r.toAccountId,
    amount: r.amount,
    categoryId: r.categoryId,
    note: r.note,
    frequency: r.frequency,
    nextDate: r.nextDate,
    endDate: r.endDate,
    active: _isTrue(r.active),
    currency: r.currency,
    description: r.description,
    tags: r.tags,
  );
  static RecurringRow recurringRow(Recurring r) => RecurringRow(
    id: r.id,
    type: r.type,
    accountId: r.accountId,
    toAccountId: r.toAccountId,
    amount: r.amount,
    categoryId: r.categoryId,
    note: r.note,
    frequency: r.frequency,
    nextDate: r.nextDate,
    endDate: r.endDate,
    active: _b(r.active),
    currency: r.currency,
    description: r.description,
    tags: r.tags,
  );

  static Currency currencyFrom(CurrencyRow r) =>
      Currency(code: r.code, name: r.name, symbol: r.symbol, rate: r.rate, main: _isTrue(r.main));
  static CurrencyRow currencyRow(Currency c) =>
      CurrencyRow(code: c.code, name: c.name, symbol: c.symbol, rate: c.rate, main: _b(c.main));

  static Bookmark bookmarkFrom(BookmarkRow r) => Bookmark(
    id: r.id,
    type: r.type,
    accountId: r.accountId,
    toAccountId: r.toAccountId,
    amount: r.amount,
    categoryId: r.categoryId,
    note: r.note,
    description: r.description,
    sortOrder: r.sortOrder,
  );
  static BookmarkRow bookmarkRow(Bookmark b) => BookmarkRow(
    id: b.id,
    type: b.type,
    accountId: b.accountId,
    toAccountId: b.toAccountId,
    amount: b.amount,
    categoryId: b.categoryId,
    note: b.note,
    description: b.description,
    sortOrder: b.sortOrder,
  );

  static Budget budgetFrom(BudgetRow r) =>
      Budget(id: r.id, categoryId: r.categoryId, amount: r.amount, sortOrder: r.sortOrder, periods: r.periods);
  static BudgetRow budgetRow(Budget b) =>
      BudgetRow(id: b.id, categoryId: b.categoryId, amount: b.amount, sortOrder: b.sortOrder, periods: b.periods);

  static Tag tagFrom(TagRow r) => Tag(id: r.id, name: r.name, sortOrder: r.sortOrder);
  static TagRow tagRow(Tag t) => TagRow(id: t.id, name: t.name, sortOrder: t.sortOrder);

  static Memo memoFrom(MemoRow r) =>
      Memo(id: r.id, date: r.date, title: r.title, text: r.text$, color: r.color, pinned: _isTrue(r.pinned));
  static MemoRow memoRow(Memo m) =>
      MemoRow(id: m.id, date: m.date, title: m.title, text$: m.text, color: m.color, pinned: _b(m.pinned));

  static TrashedTx trashFrom(TrashRow r) => TrashedTx(id: r.id, json: r.json, deletedAt: r.deletedAt);
  static TrashRow trashRow(TrashedTx t) => TrashRow(id: t.id, json: t.json, deletedAt: t.deletedAt);

  // ---- Snapshot and replacement ----

  /// Read every core row in one transaction. Settings are stored separately.
  Future<OrbitData> snapshot() => db.transaction(
    () async => OrbitData(
      groups: (await db.select(db.groups).get()).map(groupFrom).toList(),
      accounts: (await db.select(db.accounts).get()).map(accountFrom).toList(),
      categories: (await db.select(db.categories).get()).map(categoryFrom).toList(),
      txs: (await db.select(db.txs).get()).map(txFrom).toList(),
      recurring: (await db.select(db.recurring).get()).map(recurringFrom).toList(),
      currencies: (await db.select(db.currencies).get()).map(currencyFrom).toList(),
      bookmarks: (await db.select(db.bookmarks).get()).map(bookmarkFrom).toList(),
      budgets: (await db.select(db.budgets).get()).map(budgetFrom).toList(),
      tags: (await db.select(db.tags).get()).map(tagFrom).toList(),
      memos: (await db.select(db.memos).get()).map(memoFrom).toList(),
    ),
  );

  /// Replace every core table and empty the recycle bin in one transaction.
  /// Plain inserts: a duplicate id fails the whole transaction, as Room's @Insert does.
  Future<void> replaceAll(OrbitData d) => db.transaction(() async {
    for (final t in <TableInfo<Table, Object?>>[
      db.txs, db.recurring, db.accounts, db.categories, db.groups, db.currencies,
      db.bookmarks, db.budgets, db.tags, db.memos, db.trash, //
    ]) {
      await db.delete(t).go();
    }
    await db.batch((b) {
      b.insertAll(db.groups, d.groups.map(groupRow));
      b.insertAll(db.accounts, d.accounts.map(accountRow));
      b.insertAll(db.categories, d.categories.map(categoryRow));
      b.insertAll(db.txs, d.txs.map(txRow));
      b.insertAll(db.recurring, d.recurring.map(recurringRow));
      b.insertAll(db.currencies, d.currencies.map(currencyRow));
      b.insertAll(db.bookmarks, d.bookmarks.map(bookmarkRow));
      b.insertAll(db.budgets, d.budgets.map(budgetRow));
      b.insertAll(db.tags, d.tags.map(tagRow));
      b.insertAll(db.memos, d.memos.map(memoRow));
    });
  });

  // ---- Recycle bin and restore receipt ----

  Future<List<TrashedTx>> allTrash() async => (await db.select(db.trash).get()).map(trashFrom).toList();

  /// Puts back exact recycle-bin rows when a failed restore is rolled back (insert or replace).
  Future<void> putTrashRows(List<TrashedTx> rows) =>
      db.batch((b) => b.insertAll(db.trash, rows.map(trashRow), mode: InsertMode.insertOrReplace));

  Future<RestoreReceipt?> restoreReceipt() async {
    final r = await (db.select(db.restoreReceipt)..where((t) => t.id.equals(1))).getSingleOrNull();
    return r == null ? null : RestoreReceipt(operationId: r.operationId, candidateFingerprint: r.candidateFingerprint);
  }

  Future<void> upsertRestoreReceipt(RestoreReceipt r) => db
      .into(db.restoreReceipt)
      .insertOnConflictUpdate(
        RestoreReceiptRow(id: 1, operationId: r.operationId, candidateFingerprint: r.candidateFingerprint),
      );

  Future<void> clearRestoreReceipt() => db.delete(db.restoreReceipt).go();

  // ---- Ordered reads for the screens ----

  /// Everything the screens show, in the display order, read in one transaction. Entries another feature owns
  /// are read in the same transaction only when an income or expense has no category (null when unreadable).
  Future<LedgerRows> ledgerRows() => db.transaction(() async {
    final rows = LedgerRows(
      groups: (await (db.select(
        db.groups,
      )..orderBy([(t) => OrderingTerm.asc(t.sortOrder)])).get()).map(groupFrom).toList(),
      accounts: (await (db.select(
        db.accounts,
      )..orderBy([(t) => OrderingTerm.asc(t.sortOrder)])).get()).map(accountFrom).toList(),
      categories: (await (db.select(
        db.categories,
      )..orderBy([(t) => OrderingTerm.asc(t.sortOrder)])).get()).map(categoryFrom).toList(),
      txs: (await (db.select(db.txs)..orderBy([(t) => OrderingTerm.desc(t.date)])).get()).map(txFrom).toList(),
      currencies: (await db.select(db.currencies).get()).map(currencyFrom).toList(),
      recurring: (await (db.select(
        db.recurring,
      )..orderBy([(t) => OrderingTerm.asc(t.nextDate)])).get()).map(recurringFrom).toList(),
      bookmarks: (await (db.select(
        db.bookmarks,
      )..orderBy([(t) => OrderingTerm.asc(t.sortOrder)])).get()).map(bookmarkFrom).toList(),
      budgets: (await (db.select(
        db.budgets,
      )..orderBy([(t) => OrderingTerm.asc(t.sortOrder)])).get()).map(budgetFrom).toList(),
      tags: (await (db.select(db.tags)..orderBy([(t) => OrderingTerm.asc(t.sortOrder)])).get()).map(tagFrom).toList(),
      memos: (await (db.select(
        db.memos,
      )..orderBy([(t) => OrderingTerm.desc(t.pinned), (t) => OrderingTerm.desc(t.date)])).get()).map(memoFrom).toList(),
      trash: (await (db.select(
        db.trash,
      )..orderBy([(t) => OrderingTerm.desc(t.deletedAt)])).get()).map(trashFrom).toList(),
    );
    if (!rows.txs.any((row) => row.type != TxType.transfer && row.categoryId == null)) return rows;
    try {
      return rows.withOwned(await ownedTransactionIds());
    } catch (_) {
      return rows.withOwned(null); // The store reports this and offers no repair.
    }
  });

  /// Fires after any write to a ledger table (drift table updates), for the store to reread.
  Stream<void> changes() => db.tableUpdates(
    TableUpdateQuery.onAllTables([
      db.groups,
      db.accounts,
      db.categories,
      db.txs,
      db.currencies,
      db.recurring,
      db.bookmarks,
      db.budgets,
      db.tags,
      db.memos,
      db.trash,
      db.entrySources,
      db.goalLinks,
      db.sharedRecords,
      db.sharedSourceRecords,
      db.investmentRecords,
      db.tradingRecords,
    ]),
  );

  Future<Set<String>> ownedTransactionIds() => readLedgerOwnedTransactionIds(db);

  /// A pre-v15 journal rollback may have replayed an exact baseline without these rows.
  Future<void> ensureSystemCategories() => seedSystemCategories(db);

  // ---- Single-row writes ----

  // ---- Reads for checks inside a write (F10 slice A: decide from the database, never screen state) ----

  /// Stored entries with these ids (missing ids are left out), read in chunks of 500.
  Future<List<Tx>> txsByIds(Iterable<String> ids) async {
    final all = ids.toSet().toList(), out = <Tx>[];
    for (var i = 0; i < all.length; i += 500) {
      final chunk = all.sublist(i, i + 500 > all.length ? all.length : i + 500);
      out.addAll((await (db.select(db.txs)..where((t) => t.id.isIn(chunk))).get()).map(txFrom));
    }
    return out;
  }

  /// Ids among [ids] that are in the recycle bin.
  Future<Set<String>> trashIdsAmong(Iterable<String> ids) async {
    final all = ids.toSet().toList(), out = <String>{};
    for (var i = 0; i < all.length; i += 500) {
      final chunk = all.sublist(i, i + 500 > all.length ? all.length : i + 500);
      out.addAll((await (db.select(db.trash)..where((t) => t.id.isIn(chunk))).get()).map((r) => r.id));
    }
    return out;
  }

  /// Entries a recurring schedule generated.
  Future<List<Tx>> txsByRecurring(String recurringId) async =>
      (await (db.select(db.txs)..where((t) => t.recurringId.equals(recurringId))).get()).map(txFrom).toList();

  /// The fee expense linked to transfer [transferId] by [feeId] (see [saveWithFee]).
  Future<List<String>> feeEntryIds(String feeId, String transferId) async =>
      (await (db.select(
            db.txs,
          )..where((x) => x.feeId.equals(feeId) & x.type.equals(TxType.expense) & x.id.isNotValue(transferId))).get())
          .map((r) => r.id)
          .toList();

  Future<List<Account>> allAccounts() async => (await db.select(db.accounts).get()).map(accountFrom).toList();
  Future<List<Category>> allCategories() async => (await db.select(db.categories).get()).map(categoryFrom).toList();

  /// Every stored entry on [accountId] (either side of a transfer).
  Future<List<Tx>> txsOnAccount(String accountId) async => (await (db.select(
    db.txs,
  )..where((t) => t.accountId.equals(accountId) | t.toAccountId.equals(accountId))).get()).map(txFrom).toList();

  /// True when an entry or a sub-category still uses category [id].
  Future<bool> categoryInUse(String id) async =>
      (await (db.select(db.txs)
                ..where((t) => t.categoryId.equals(id))
                ..limit(1))
              .get())
          .isNotEmpty ||
      (await (db.select(db.categories)
                ..where((c) => c.parentId.equals(id))
                ..limit(1))
              .get())
          .isNotEmpty ||
      (await allTrash()).any((row) => _decodeTrash(row.json).categoryId == id);

  Future<bool> accountHasTrash(String accountId) async => (await allTrash()).any((row) {
    final entry = _decodeTrash(row.json);
    return entry.accountId == accountId || entry.toAccountId == accountId;
  });

  Tx _decodeTrash(String json) => Backup.txFrom(jsonDecode(json) as Map<String, dynamic>);

  Future<void> upsertTx(Tx entry, {CategoryWriteOrigin origin = CategoryWriteOrigin.ordinary}) =>
      upsertTxs([entry], origin: origin);

  Future<void> upsertTxs(List<Tx> entries, {CategoryWriteOrigin origin = CategoryWriteOrigin.ordinary}) async {
    if (entries.isEmpty) return;
    await db.transaction(() async {
      final categories = await allCategories();
      final stored = {for (final row in await txsByIds(entries.map((row) => row.id))) row.id: row};
      for (final row in entries) {
        final previous = stored[row.id];
        final issue = categoryIssue(
          row.type,
          row.categoryId,
          categories,
          existing: previous != null,
          previousCategoryId: previous?.categoryId,
          origin: origin,
        );
        if (issue != null) throw LedgerInvariantViolation(issue);
        stored[row.id] = row;
      }
      await _putTxs(entries);
    });
  }

  Future<void> _putTxs(List<Tx> entries) =>
      db.batch((batch) => batch.insertAllOnConflictUpdate(db.txs, entries.map((row) => txRow(row).toCompanion(false))));
  Future<void> deleteTxs(List<String> ids) => (db.delete(db.txs)..where((t) => t.id.isIn(ids))).go();
  Future<void> upsertAccount(Account a) =>
      db.into(db.accounts).insertOnConflictUpdate(accountRow(a).toCompanion(false));

  /// Only for reversing unused first-run presets inside the ledger write boundary.
  Future<void> deleteSetupAccount(String id) => (db.delete(db.accounts)..where((a) => a.id.equals(id))).go();

  Future<void> upsertAccounts(List<Account> l) =>
      db.batch((b) => b.insertAllOnConflictUpdate(db.accounts, l.map((v) => accountRow(v).toCompanion(false))));
  Future<void> upsertGroup(AccountGroup g) => db.into(db.groups).insertOnConflictUpdate(groupRow(g).toCompanion(false));
  Future<void> upsertCategory(Category category) => upsertCategories([category]);

  Future<void> upsertCategories(List<Category> categories) async {
    if (categories.any((c) => c.isSystem || SystemCategories.contains(c.parentId))) {
      throw const LedgerInvariantViolation('This category is managed by Orbit.');
    }
    await db.batch(
      (batch) =>
          batch.insertAllOnConflictUpdate(db.categories, categories.map((row) => categoryRow(row).toCompanion(false))),
    );
  }

  Future<void> deleteCategory(String id) async {
    if (SystemCategories.contains(id)) throw const LedgerInvariantViolation('This category is managed by Orbit.');
    await (db.delete(db.categories)..where((t) => t.id.equals(id))).go();
  }

  Future<void> upsertRecurring(Recurring schedule) => db.transaction(() async {
    final issue = categoryIssue(schedule.type, schedule.categoryId, await allCategories());
    if (issue != null) throw LedgerInvariantViolation(issue);
    await _putRecurring(schedule);
  });

  Future<void> _putRecurring(Recurring schedule) =>
      db.into(db.recurring).insertOnConflictUpdate(recurringRow(schedule).toCompanion(false));
  Future<void> deleteRecurring(String id) => (db.delete(db.recurring)..where((t) => t.id.equals(id))).go();
  Future<void> upsertBookmark(Bookmark b) =>
      db.into(db.bookmarks).insertOnConflictUpdate(bookmarkRow(b).toCompanion(false));
  Future<void> deleteBookmark(String id) => (db.delete(db.bookmarks)..where((t) => t.id.equals(id))).go();
  Future<void> upsertBudget(Budget b) => db.into(db.budgets).insertOnConflictUpdate(budgetRow(b).toCompanion(false));
  Future<void> deleteBudget(String id) => (db.delete(db.budgets)..where((t) => t.id.equals(id))).go();
  Future<void> upsertTag(Tag t) => db.into(db.tags).insertOnConflictUpdate(tagRow(t).toCompanion(false));
  Future<void> deleteTag(String id) => (db.delete(db.tags)..where((t) => t.id.equals(id))).go();
  Future<void> upsertCurrency(Currency c) =>
      db.into(db.currencies).insertOnConflictUpdate(currencyRow(c).toCompanion(false));
  Future<void> upsertMemo(Memo m) => db.into(db.memos).insertOnConflictUpdate(memoRow(m).toCompanion(false));
  Future<void> deleteMemo(String id) => (db.delete(db.memos)..where((t) => t.id.equals(id))).go();

  // ---- Recurring ----

  /// Claim due schedules, save their entries and advance them in one transaction, so a retry cannot
  /// duplicate a partly committed batch. Only the rows the planner reads are loaded.
  Future<void> generateDueRecurring(int until, int now) => db.transaction(() async {
    final due = (await (db.select(
      db.recurring,
    )..where((t) => t.active.equals(1) & t.nextDate.isSmallerOrEqualValue(until))).get()).map(recurringFrom).toList();
    final input = OrbitData(
      groups: const [],
      accounts: (await db.select(db.accounts).get()).map(accountFrom).toList(),
      categories: const [],
      txs: const [],
      recurring: due,
      currencies: (await db.select(db.currencies).get()).map(currencyFrom).toList(),
    );
    final plan = planDueRecurring(input, until, now);
    // Previously saved schedules are historical data. In particular v14
    // schedules without categories must still post their balances.
    await _putTxs(plan.transactions);
    for (final r in plan.schedules) {
      await _putRecurring(r);
    }
  });

  /// Starts a new schedule atomically, preserving the initial entry's chosen monetary legs.
  Future<void> startRecurring(Recurring r, Tx first, int until, int now) => db.transaction(() async {
    final date = firstOccurrence(r.nextDate, r.frequency);
    var schedule = r.copyWith(nextDate: date);
    if (r.active && date <= until && (r.endDate == null || date <= r.endDate!)) {
      await upsertTx(first.copyWith(date: date, recurringId: r.id, tags: r.tags));
      final next = nextOccurrence(date, r.frequency);
      schedule = schedule.copyWith(nextDate: next, active: r.endDate == null || next <= r.endDate!);
    }
    await upsertRecurring(schedule);
    await generateDueRecurring(until, now);
  });

  // ---- Recycle bin ----

  /// Deletes transactions by moving them to the recycle bin, in one transaction. Returns how many moved.
  Future<int> moveToTrash(Iterable<String> ids, int now) => db.transaction(() async {
    var moved = 0;
    final all = ids.toSet().toList();
    for (var i = 0; i < all.length; i += 500) {
      final chunk = all.sublist(i, i + 500 > all.length ? all.length : i + 500);
      final found = (await (db.select(db.txs)..where((t) => t.id.isIn(chunk))).get()).map(txFrom).toList();
      await db.batch(
        (b) => b.insertAll(db.trash, [
          for (final t in found) TrashRow(id: t.id, json: jsonEncode(Backup.txJson(t)), deletedAt: now),
        ], mode: InsertMode.insertOrReplace),
      );
      await deleteTxs([for (final t in found) t.id]);
      moved += found.length;
    }
    return moved;
  });

  /// Puts entries back. A category deleted meanwhile is cleared rather than left dangling.
  Future<int> restoreFromTrash(Iterable<String> ids) => db.transaction(() async {
    final categories = {for (final c in await db.select(db.categories).get()) c.id};
    var restored = 0;
    final all = ids.toSet().toList();
    for (var i = 0; i < all.length; i += 500) {
      final chunk = all.sublist(i, i + 500 > all.length ? all.length : i + 500);
      final rows = await (db.select(db.trash)..where((t) => t.id.isIn(chunk))).get();
      await _putTxs([
        for (final r in rows)
          () {
            final t = _decodeTrash(r.json);
            return t.categoryId != null && !categories.contains(t.categoryId) ? t.copyWith(categoryId: null) : t;
          }(),
      ]);
      await deleteFromTrash([for (final r in rows) r.id]);
      restored += rows.length;
    }
    return restored;
  });

  Future<void> deleteFromTrash(List<String> ids) => (db.delete(db.trash)..where((t) => t.id.isIn(ids))).go();
  Future<void> purgeTrash(int before) =>
      (db.delete(db.trash)..where((t) => t.deletedAt.isSmallerThanValue(before))).go();
  Future<void> emptyTrash() => db.delete(db.trash).go();

  // ---- Transfer fees ----

  /// Saves a transfer with its fee in a linked entry. The fee is a separate expense on the From
  /// account (category "Other", created if missing; note "Fees"; the transfer's date), linked by feeId.
  /// No fee (or a transfer turned into income/expense) deletes the linked expense.
  Future<void> saveWithFee(Tx t, int? fee, int now) => db.transaction(() async {
    final linked = t.feeId == null
        ? <Tx>[]
        : (await (db.select(
                db.txs,
              )..where((x) => x.feeId.equals(t.feeId!) & x.type.equals(TxType.expense) & x.id.isNotValue(t.id))).get())
              .map(txFrom)
              .toList();
    if (t.type != TxType.transfer || fee == null || fee == 0) {
      if (linked.isNotEmpty) await deleteTxs([for (final x in linked) x.id]);
      await upsertTx(t.copyWith(feeId: null));
      return;
    }
    final feeId = t.feeId ?? const Uuid().v4();
    final existing = linked.firstOrNull;
    if (existing != null) {
      await upsertTx(existing.copyWith(accountId: t.accountId, date: t.date, amount: fee, updatedAt: now));
    } else {
      final other = await db
          .customSelect(
            "SELECT id FROM categories WHERE type = 'expense' AND parentId IS NULL AND archived = 0 "
            "AND LOWER(TRIM(name)) = 'other' ORDER BY sortOrder LIMIT 1",
          )
          .getSingleOrNull();
      var categoryId = other?.read<String>('id');
      if (categoryId == null) {
        final max = await db.customSelect('SELECT COALESCE(MAX(sortOrder), 0) AS m FROM categories').getSingle();
        final c = Category(
          id: const Uuid().v4(),
          name: 'Other',
          type: TxType.expense,
          parentId: null,
          sortOrder: max.read<int>('m') + 1,
          archived: false,
        );
        await upsertCategory(c);
        categoryId = c.id;
      }
      await upsertTx(
        Tx(
          id: const Uuid().v4(),
          type: TxType.expense,
          date: t.date,
          accountId: t.accountId,
          amount: fee,
          categoryId: categoryId,
          note: 'Fees',
          createdAt: now,
          updatedAt: now,
          feeId: feeId,
        ),
      );
    }
    await upsertTx(t.copyWith(feeId: feeId));
  });
}

/// The ledger rows screens show, in display order (txs newest first), plus the recycle bin.
class LedgerRows {
  const LedgerRows({
    required this.groups,
    required this.accounts,
    required this.categories,
    required this.txs,
    required this.currencies,
    required this.recurring,
    required this.bookmarks,
    required this.budgets,
    required this.tags,
    required this.memos,
    required this.trash,
    this.ownedTransactionIds = const {},
  });
  final List<AccountGroup> groups;
  final List<Account> accounts;
  final List<Category> categories;
  final List<Tx> txs;
  final List<Currency> currencies;
  final List<Recurring> recurring;
  final List<Bookmark> bookmarks;
  final List<Budget> budgets;
  final List<Tag> tags;
  final List<Memo> memos;
  final List<TrashedTx> trash;

  /// Entries another feature owns; null when those records could not be read.
  final Set<String>? ownedTransactionIds;

  LedgerRows withOwned(Set<String>? owned) => LedgerRows(
    groups: groups,
    accounts: accounts,
    categories: categories,
    txs: txs,
    currencies: currencies,
    recurring: recurring,
    bookmarks: bookmarks,
    budgets: budgets,
    tags: tags,
    memos: memos,
    trash: trash,
    ownedTransactionIds: owned,
  );
}
