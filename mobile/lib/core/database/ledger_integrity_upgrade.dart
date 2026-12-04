import 'package:drift/drift.dart' show Value;
import 'package:orbit/core/database/orbit_database.dart' show CategoryRow, TxRow;
import 'package:orbit/core/database/system_categories.dart';

/// Data-only part of the version 15 upgrade, also used for portable backups.
abstract final class LedgerIntegrityUpgrade {
  /// Keep valid existing system categories and supply any missing ones.
  static List<CategoryRow> seedCategories(List<CategoryRow> categories) {
    final result = [...categories];
    final existing = {for (final row in categories) row.id: row};
    var sortOrder = 0;
    for (final row in categories) {
      if (row.sortOrder >= sortOrder) sortOrder = row.sortOrder + 1;
    }

    for (final MapEntry(key: id, value: definition) in SystemCategories.definitions.entries) {
      final row = existing[id];
      if (row == null) {
        result.add(
          CategoryRow(
            id: id,
            name: definition.name,
            type: definition.type,
            sortOrder: sortOrder++,
            archived: 0,
          ),
        );
      } else if (!isCanonicalCategory(row)) {
        throw StateError('System category $id has unexpected attributes.');
      }
    }
    return result;
  }

  static bool isCanonicalCategory(CategoryRow row) {
    final definition = SystemCategories.definitions[row.id];
    return definition != null &&
        row.name == definition.name &&
        row.type == definition.type &&
        row.parentId == null &&
        row.archived == 0;
  }

  /// References in v14/portable v7 owner records. For capture, resolved
  /// ledger links are in entry_sources. Suggestions are not ownership.
  static Set<String> ownedIds(Map<String, Iterable<Map<String, dynamic>>> modules) {
    final ids = <String>{};
    void add(Object? id) {
      if (id is String && id.isNotEmpty) ids.add(id);
    }

    for (final record in modules['entry_sources'] ?? const <Map<String, dynamic>>[]) {
      if (record['txIds'] case final List<Object?> txIds) {
        txIds.forEach(add);
      }
    }
    for (final record in modules['goals'] ?? const <Map<String, dynamic>>[]) {
      add(record['txId']);
    }
    for (final record in modules['sharedExpenses'] ?? const <Map<String, dynamic>>[]) {
      add(record['sourceTxId']);
      add(record['txId']);
    }
    for (final record in modules['sharedSources'] ?? const <Map<String, dynamic>>[]) {
      if (record['kind'] == 'role' || record['kind'] == 'tag') add(record['id']);
    }
    for (final record in modules['investments'] ?? const <Map<String, dynamic>>[]) {
      for (final field in ['legs', 'events']) {
        if (record[field] case final List<Object?> links) {
          for (final link in links.whereType<Map<String, dynamic>>()) {
            add(link['txId']);
            add(link['pnlTxId']);
          }
        }
      }
    }
    for (final record in modules['trading'] ?? const <Map<String, dynamic>>[]) {
      add(record['resultTxId']);
      add(record['chargesTxId']);
    }
    return ids;
  }

  /// Return only the category changes. Trash and transfers provide historical
  /// evidence of earlier account activity, even when they cannot be classified.
  static Map<String, String> classify(
    Iterable<TxRow> live, {
    Iterable<TxRow> trash = const [],
    required Set<String> ownedIds,
  }) {
    final history = [...live, ...trash];
    final earliest = <String, ({int time, bool tied})>{};
    void record(String account, int time) {
      final old = earliest[account];
      if (old == null || time < old.time) {
        earliest[account] = (time: time, tied: false);
      } else if (time == old.time) {
        earliest[account] = (time: time, tied: true);
      }
    }

    for (final row in history) {
      record(row.accountId, row.createdAt);
      final destination = row.toAccountId;
      if (destination != null && destination != row.accountId) record(destination, row.createdAt);
    }

    final changes = <String, String>{};
    for (final row in history) {
      if (ownedIds.contains(row.id) || !_isAdjustment(row)) continue;
      final first = earliest[row.accountId]!;
      final opening = row.createdAt == first.time;
      if (opening && first.tied) continue;
      changes[row.id] = SystemCategories.forAdjustment(row.type, opening: opening);
    }
    return changes;
  }

  static bool _isAdjustment(TxRow row) =>
      (row.type == 'income' || row.type == 'expense') &&
      row.categoryId == null &&
      row.note == 'Difference' &&
      row.amount > 0 &&
      row.description.isEmpty &&
      row.tags.isEmpty &&
      row.toAccountId == null &&
      row.toAmount == null &&
      row.currency == null &&
      row.originalAmount == null &&
      row.recurringId == null &&
      row.splitId == null &&
      row.splitPart == null &&
      row.splitTotal == null &&
      row.feeId == null &&
      row.date == row.createdAt &&
      row.createdAt == row.updatedAt;

  static List<TxRow> applyCategories(List<TxRow> rows, Map<String, String> changes) => [
    for (final row in rows)
      if (changes[row.id] case final String category) row.copyWith(categoryId: Value(category)) else row,
  ];

  /// Check the entire ledger, with no date cutoff or narrowing to SQLite ints.
  static void verifyBalances(List<TxRow> before, List<TxRow> after) {
    final previous = _balances(before);
    final next = _balances(after);
    if (before.length != after.length ||
        previous.length != next.length ||
        previous.entries.any((entry) => next[entry.key] != entry.value)) {
      throw StateError('Ledger balances or entry counts changed during the category upgrade.');
    }
  }

  static Map<String, BigInt> _balances(List<TxRow> rows) {
    final sums = <String, BigInt>{};
    void add(String id, BigInt amount) => sums.update(id, (total) => total + amount, ifAbsent: () => amount);

    for (final row in rows) {
      final amount = BigInt.from(row.amount);
      switch (row.type) {
        case 'income':
          add(row.accountId, amount);
        case 'expense':
          add(row.accountId, -amount);
        case 'transfer':
          add(row.accountId, -amount);
          if (row.toAccountId case final String id) add(id, BigInt.from(row.toAmount ?? row.amount));
        default:
          throw StateError('Unrecognised ledger entry type ${row.type}.');
      }
    }
    return sums;
  }
}
