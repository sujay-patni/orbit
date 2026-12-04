import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, SharedRecordRow;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/more/presentation/more_guards.dart';
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/domain/shared_entry_guard.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:sqlite3/sqlite3.dart';

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List bytes) async => bytes;
  @override
  Future<Uint8List> seal(Uint8List bytes) async => bytes;
}

const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const food = Category(
  id: 'food',
  name: 'Food',
  type: TxType.expense,
  parentId: null,
  sortOrder: 0,
  archived: false,
);
const spare = Category(
  id: 'spare',
  name: 'Spare',
  type: TxType.expense,
  parentId: null,
  sortOrder: 1,
  archived: false,
);
const trip = Tag(id: 'trip', name: 'Trip', sortOrder: 0);
const linked = Tx(
  id: 'linked',
  type: TxType.expense,
  date: 1,
  accountId: 'cash',
  amount: 10000,
  categoryId: 'food',
  createdAt: 1,
  updatedAt: 1,
);
const plain = Tx(
  id: 'plain',
  type: TxType.expense,
  date: 2,
  accountId: 'cash',
  amount: 500,
  categoryId: 'food',
  createdAt: 2,
  updatedAt: 2,
);
const alex = SharedParty(id: 'alex', name: 'Alex', kind: PartyKind.person);

/// Dinner of 100.00 on `linked` (tag trip), Alex owes 40.00. Taxi paid by Alex uses category
/// spare, which no ledger entry uses.
const dinner = SharedSnapshot(
  parties: [alex],
  items: [
    SharedItem(
      id: 'dinner',
      title: 'Dinner',
      kind: SharedKind.bill,
      date: 1,
      currency: 'INR',
      total: 10000,
      ownShare: 6000,
      sourceTxId: 'linked',
      categoryId: 'food',
      tagId: 'trip',
    ),
    SharedItem(
      id: 'taxi',
      title: 'Taxi',
      kind: SharedKind.bill,
      date: 1,
      currency: 'INR',
      total: 2000,
      ownShare: 1000,
      payerPartyId: 'alex',
      categoryId: 'spare',
    ),
  ],
  debts: [
    SharedDebt(
      id: 'd1',
      itemId: 'dinner',
      partyId: 'alex',
      direction: DebtDirection.receive,
      principal: 4000,
    ),
    SharedDebt(
      id: 'd2',
      itemId: 'taxi',
      partyId: 'alex',
      direction: DebtDirection.pay,
      principal: 1000,
    ),
  ],
);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late LedgerStore store;
  late List<String> messages;
  late StreamSubscription<String> listening;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('orbit_shared_guards');
    final raw = sqlite3.open('${tmp.path}/orbit.db');
    for (final line in File(
      'test/fixtures/legacy-schema-v13.sql',
    ).readAsStringSync().split('\n')) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) {
        raw.execute(line);
      }
    }
    raw.execute('PRAGMA user_version = 13');
    raw.close();
    db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
    await OrbitDao(db).replaceAll(
      const OrbitData(
        groups: [
          AccountGroup(
            id: 'g',
            name: 'Cash',
            kind: GroupKind.cash,
            sortOrder: 0,
          ),
        ],
        accounts: [cash],
        categories: [food, spare],
        txs: [linked, plain],
        recurring: [],
        tags: [trip],
        currencies: [
          Currency(
            code: 'INR',
            name: 'Rupee',
            symbol: '₹',
            rate: 1,
            main: true,
          ),
          Currency(
            code: 'USD',
            name: 'Dollar',
            symbol: '\$',
            rate: 85,
            main: false,
          ),
        ],
      ),
    );
    await db.transaction(() => SharedStore(db).put(dinner));
    runtime = await OrbitRuntime.create(
      db,
      tmp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
    store = LedgerStore(
      runtime,
      guards: CompositeGuards([
        moreGuards(runtime),
      ], accountSaver: moreAccountSaver(runtime)),
    );
    messages = [];
    listening = store.messages.listen(messages.add);
    await store.start();
  });

  tearDown(() async {
    // Let the store's table-update reload finish before the database closes.
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await listening.cancel();
    store.dispose();
    await GoalsRepository.of(runtime).dispose();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  Future<OrbitData> ledger() => OrbitDao(db).snapshot();
  Future<void> drain() => Future<void>.delayed(Duration.zero);

  test('trash of a linked entry is refused and nothing moves; unlinked entries still trash', () async {
    await store.deleteTxs(['plain', 'linked']);
    await drain();
    expect(messages, [SharedEntryGuard.deleteMessage]);
    expect(
      (await ledger()).txs.map((t) => t.id),
      containsAll(['linked', 'plain']),
    );
    await store.deleteTxs(['plain']);
    expect((await ledger()).txs.map((t) => t.id), ['linked']);
  });

  test('editing a linked entry: note passes, amount that breaks the split is refused', () async {
    expect(
      await store.submitEntry(
        SingleEntry(linked.copyWith(note: 'Team dinner')),
      ),
      isA<EntrySaved>(),
    );
    final refused = await store.submitEntry(
      SingleEntry(linked.copyWith(amount: 3000)),
    );
    expect(refused, isA<EntryFailed>());
    expect((refused as EntryFailed).message, SharedEntryGuard.message);
    final stored = (await ledger()).txs.singleWhere((t) => t.id == 'linked');
    expect((stored.note, stored.amount), ('Team dinner', 10000));
  });

  test('bulk edits that break a linked split are refused; unlinked bulk edits pass', () async {
    await store.updateTxs([linked.copyWith(accountId: 'missing')]);
    await drain();
    expect(messages, [SharedEntryGuard.message]);
    await store.updateTxs([plain.copyWith(note: 'Snack')]);
    await drain();
    expect(messages, hasLength(1));
    expect(
      (await ledger()).txs.singleWhere((t) => t.id == 'plain').note,
      'Snack',
    );
  });

  test(
    'account currency change under linked entries is refused; other edits save',
    () async {
      await store.saveAccounts([cash.copyWith(currency: 'USD')]);
      await drain();
      expect(messages, [SharedEntryGuard.accountMessage]);
      expect((await ledger()).accounts.single.currency, 'INR');
      final result = await store.submitAccount(
        cash.copyWith(currency: 'USD'),
        isNew: false,
        targetBalance: -10500,
        expectedDatasetGeneration: runtime.datasetGeneration.value,
      );
      expect(
        (result as AccountFailed).message,
        SharedEntryGuard.accountMessage,
      );
      expect((await ledger()).accounts.single.currency, 'INR');
      await store.saveAccounts([cash.copyWith(name: 'Wallet')]);
      expect((await ledger()).accounts.single.name, 'Wallet');
    },
  );

  test('tag used by a shared expense is kept; category used only by it is archived', () async {
    await store.deleteTag('trip');
    await drain();
    expect(messages, [SharedEntryGuard.tagMessage]);
    expect((await ledger()).tags.map((t) => t.id), ['trip']);
    await store.deleteCategory(spare);
    final category = (await ledger()).categories.singleWhere(
      (c) => c.id == 'spare',
    );
    expect(category.archived, isTrue);
  });

  test(
    'damaged shared rows abandon a guarded write rather than allowing it',
    () async {
      await db
          .into(db.sharedRecords)
          .insertOnConflictUpdate(
            const SharedRecordRow(
              recordKey: 'party:bad',
              json: '{}',
            ).toCompanion(false),
          );
      await expectLater(store.deleteTxs(['plain']), throwsA(anything));
      expect(
        (await ledger()).txs.map((t) => t.id),
        containsAll(['linked', 'plain']),
      );
    },
  );
}
