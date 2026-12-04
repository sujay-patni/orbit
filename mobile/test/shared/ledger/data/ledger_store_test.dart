import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide RestoreReceipt, Recurring;
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../support/ledger_fixture.dart' show settleStore;

final _roomSql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}

class RefuseAll extends LedgerGuards {
  @override
  Future<String?> trashIssue(List<String> ids) async => 'Open People & reimbursements to change this linked entry.';
  @override
  Future<String?> entryIssue(EntryWriteRequest request) async => 'Linked to a trade.';
  @override
  Future<Set<String>> restoreOnlyAsWhole() async => {'leg'};
}

const group = AccountGroup(id: 'g', name: 'Synthetic bank', kind: GroupKind.bank, sortOrder: 0);
const cash = Account(id: 'cash', name: 'Cash', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const bank = Account(id: 'bank', name: 'Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 1);
const inr = Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true);
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
final now = DateTime(2026, 11, 5, 12).millisecondsSinceEpoch;
Tx tx(
  String id, {
  String type = TxType.expense,
  int amount = 100,
  String? category = 'food',
  String? to,
  String tags = '',
}) => Tx(
  id: id,
  type: type,
  date: now - 86400000,
  accountId: 'cash',
  toAccountId: to,
  amount: amount,
  categoryId: category,
  tags: tags,
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late LedgerStore store;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('orbit_ledger');
    final raw = sqlite3.open('${tmp.path}/orbit.db');
    for (final line in _roomSql.split('\n')) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) raw.execute(line);
    }
    raw.execute('PRAGMA user_version = 13');
    raw.close();
    db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
    await OrbitDao(db).replaceAll(
      OrbitData(
        groups: const [group],
        accounts: const [cash, bank],
        categories: const [food],
        txs: [tx('t1')],
        recurring: const [],
        currencies: const [inr],
        tags: const [
          Tag(id: 'trip', name: 'Trip', sortOrder: 0),
          Tag(id: 'system_prepayment', name: 'x', sortOrder: 1),
        ],
      ),
    );
    runtime = await OrbitRuntime.create(
      db,
      tmp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
    store = LedgerStore(runtime, clock: () => now);
    await store.start();
  });
  tearDown(() async {
    store.dispose();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  Future<void> settle() => settleStore(store);

  test('state: newest first, system tags hidden, balances computed', () async {
    expect(store.state.loaded, isTrue);
    expect(store.state.txs.map((t) => t.id), ['t1']);
    expect(store.state.tags.map((t) => t.id), ['trip']);
    expect(store.state.balances['cash'], -100);
  });

  test('delete goes to the recycle bin with Undo; Undo puts it back', () async {
    await store.deleteTxs(['t1']);
    await settle();
    expect(store.state.txs, isEmpty);
    expect(store.trash.single.id, 't1');
    expect(store.undo.value!.message, 'Entry deleted');
    store.runUndo(store.undo.value!);
    await settle();
    expect(store.state.txs.single.id, 't1');
    expect(store.undo.value, isNull);
  });

  test('bulk update offers Undo of the previous versions', () async {
    await store.updateTxs([tx('t1', amount: 999)]);
    await settle();
    expect(store.state.txs.single.amount, 999);
    expect(store.state.txs.single.updatedAt, now);
    store.runUndo(store.undo.value!);
    await settle();
    expect(store.state.txs.single.amount, 100);
  });

  test('nullable fields can be cleared while a categorised expense keeps its category', () async {
    final withCurrency = tx('t1').copyWith(currency: 'USD', originalAmount: 1.0);
    await store.updateTxs([withCurrency]);
    await settle();
    expect(store.state.txs.single.currency, 'USD');
    await store.updateTxs([withCurrency.copyWith(currency: null, originalAmount: null)]);
    await settle();
    expect(store.state.txs.single.currency, isNull);
    await store.updateTxs([tx('t1').copyWith(categoryId: null)]);
    await settle();
    expect((await OrbitDao(db).snapshot()).txs.single.categoryId, 'food');
  });

  test('transfer fee: creates "Other" and a linked "Fees" expense; removing the fee deletes it', () async {
    final t = tx('tr', type: TxType.transfer, category: null, to: 'bank', amount: 5000);
    expect(await store.submitEntry(TransferEntry(t, 25)), isA<EntrySaved>());
    await settle();
    final saved = store.state.txs.firstWhere((x) => x.id == 'tr');
    final fee = store.state.txs.firstWhere((x) => x.note == 'Fees');
    expect(fee.feeId, saved.feeId);
    expect((fee.amount, fee.accountId, fee.type), (25, 'cash', TxType.expense));
    expect(store.state.categories.firstWhere((c) => c.id == fee.categoryId).name, 'Other');
    expect(await store.submitEntry(TransferEntry(saved, null)), isA<EntrySaved>());
    await settle();

    expect(store.state.txs.where((x) => x.note == 'Fees'), isEmpty);
    expect(store.state.txs.firstWhere((x) => x.id == 'tr').feeId, isNull);
  });

  test('a repeating entry starts its schedule and catches up due dates', () async {
    final r = Recurring(
      id: 'rent',
      type: TxType.expense,
      accountId: 'cash',
      amount: 50,
      frequency: Frequency.daily,
      nextDate: now - 2 * 86400000,
      categoryId: 'food',
    );
    expect(await store.submitEntry(RepeatingEntry(tx('first', amount: 50), r)), isA<EntrySaved>());
    await settle();
    expect(store.state.txs.where((t) => t.recurringId == 'rent'), hasLength(3));
    expect(store.state.recurring.single.nextDate, greaterThan(now));
  });

  test('submit refuses a deleted account, a deleted tag and replaced data', () async {
    await store.saveAccount(cash.copyWith(deleted: true));
    expect(await store.submitEntry(SingleEntry(tx('x'))), isA<EntryFailed>());
    await store.saveAccount(cash);
    expect(await store.submitEntry(SingleEntry(tx('x', tags: 'gone'))), isA<EntryFailed>());
    expect(await store.submitEntry(SingleEntry(tx('x', tags: 'trip'))), isA<EntrySaved>());
    final stale = await store.submitEntry(SingleEntry(tx('y')), expectedDatasetGeneration: 99);
    expect((stale as EntryFailed).message, 'Your data was replaced. Review this entry before saving.');
  });

  test('a used category is archived, an unused one removed; opening balance adds "Difference"', () async {
    await store.deleteCategory(food);
    await store.saveCategory(
      const Category(id: 'spare', name: 'Spare', type: TxType.expense, parentId: null, sortOrder: 1, archived: false),
    );
    await store.deleteCategory(
      const Category(id: 'spare', name: 'Spare', type: TxType.expense, parentId: null, sortOrder: 1, archived: false),
    );
    await store.addAccount(
      const Account(id: 'w', name: 'Wallet', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2),
      12345,
    );
    await settle();
    expect(store.state.categories.where((c) => !c.isSystem).map((c) => (c.id, c.archived)), [('food', true)]);
    final opening = store.state.txs.firstWhere((t) => t.accountId == 'w');
    expect(
      (opening.type, opening.amount, opening.note, opening.categoryId),
      (TxType.income, 12345, 'Difference', SystemCategories.openingIncome),
    );
  });

  test('feature guards refuse with their message; whole-trade legs are not restored singly', () async {
    final messages = <String>[];
    store.messages.listen(messages.add);
    store.guards = RefuseAll();
    await store.deleteTxs(['t1']);
    expect(await store.submitEntry(SingleEntry(tx('z'))), isA<EntryFailed>());
    await store.restoreFromTrash(['leg']);
    await settle();
    expect(messages, ['Open People & reimbursements to change this linked entry.', LedgerGuards.restoreMessage]);
    expect(store.state.txs.single.id, 't1');
  });
}
