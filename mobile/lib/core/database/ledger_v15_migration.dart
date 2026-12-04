import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:orbit/core/database/ledger_integrity_upgrade.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/database/system_categories.dart';

typedef LedgerUpgradeCounts = ({int opening, int correction, int uncategorised});

/// The one-time Home notice after the v15 upgrade, with each count in the right number.
String ledgerUpgradeNoticeText(LedgerUpgradeCounts c) =>
    '${c.opening} ${c.opening == 1 ? 'opening balance' : 'opening balances'} marked, '
    '${c.correction} ${c.correction == 1 ? 'correction' : 'corrections'} labelled, '
    '${c.uncategorised} ${c.uncategorised == 1 ? 'entry needs' : 'entries need'} a category.';

/// Runs inside the database's schema transaction.
Future<LedgerUpgradeCounts> migrateLedgerToV15(OrbitDatabase db) async {
  await seedSystemCategories(db);
  final before = await db.select(db.txs).get();
  final trash = await db.select(db.trash).get();
  final trashJson = {
    for (final row in trash) row.id: _record(row.json),
  };
  final binned = [
    for (final row in trash) TxRow.fromJson({'note': '', 'description': '', 'tags': '', ...trashJson[row.id]!}),
  ];
  if (binned.indexed.any((entry) => trash[entry.$1].id != entry.$2.id)) {
    throw const FormatException('Recycle bin entry ID does not match its row.');
  }

  final owned = await readLedgerOwnedTransactionIds(db);
  final changes = LedgerIntegrityUpgrade.classify(before, trash: binned, ownedIds: owned);

  await db.batch((batch) {
    for (final row in before) {
      if (changes[row.id] case final String category) {
        batch.update(
          db.txs,
          TxsCompanion(categoryId: Value(category)),
          where: (table) => table.id.equals(row.id),
        );
      }
    }
    for (final row in trash) {
      if (changes[row.id] case final String category) {
        batch.update(
          db.trash,
          TrashCompanion(json: Value(jsonEncode({...trashJson[row.id]!, 'categoryId': category}))),
          where: (table) => table.id.equals(row.id),
        );
      }
    }
  });
  LedgerIntegrityUpgrade.verifyBalances(before, await db.select(db.txs).get());
  final afterTrash = await db.select(db.trash).get();
  LedgerIntegrityUpgrade.verifyBalances(binned, [
    for (final row in afterTrash) TxRow.fromJson({'note': '', 'description': '', 'tags': '', ..._record(row.json)}),
  ]);
  final opening = changes.values.where(SystemCategories.isOpening).length;
  return (
    opening: opening,
    correction: changes.length - opening,
    uncategorised: before
        .where(
          (row) =>
              row.type != 'transfer' &&
              row.categoryId == null &&
              !changes.containsKey(row.id) &&
              !owned.contains(row.id),
        )
        .length,
  );
}

Future<void> seedSystemCategories(OrbitDatabase db) async {
  final existing = await db.select(db.categories).get();
  final seeded = LedgerIntegrityUpgrade.seedCategories(existing);
  final added = seeded.skip(existing.length);
  if (added.isNotEmpty) {
    await db.batch((batch) => batch.insertAll(db.categories, added));
  }
}

Future<Set<String>> readLedgerOwnedTransactionIds(OrbitDatabase db) async => LedgerIntegrityUpgrade.ownedIds({
  'entry_sources': [
    for (final source in await db.select(db.entrySources).get()) {'txIds': jsonDecode(source.txIds)},
  ],
  'goals': [
    for (final link in await db.select(db.goalLinks).get()) {'txId': link.txId},
  ],
  'sharedExpenses': (await db.select(db.sharedRecords).get()).map((row) => _record(row.json)),
  'sharedSources': (await db.select(db.sharedSourceRecords).get()).map((row) => _record(row.json)),
  'investments': (await db.select(db.investmentRecords).get()).map((row) => _record(row.json)),
  'trading': (await db.select(db.tradingRecords).get()).map((row) => _record(row.json)),
});

Map<String, dynamic> _record(String json) => jsonDecode(json) as Map<String, dynamic>;
