// Synthetic ledger + an in-memory stand-in for the saver, so plans can be checked end to end (PLAN §2).
// The real save goes through F10's store.atomic; this only applies a BillPlan to plain lists.
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

Account account(String id, {bool transferAsExpense = false, String currency = 'INR'}) => Account(
  id: id,
  name: 'Test $id',
  groupId: 'g',
  currency: currency,
  hidden: false,
  sortOrder: 0,
  transferAsExpense: transferAsExpense,
);

final hdfc = account('hdfc');
final splitwise = account('splitwise');
final splitkaro = account('splitkaro');
final borrow = account('borrow');

int day(int y, int m, int d) => LocalDate(y, m, d).epochDay;
int ms(int epochDay) => LocalDate.ofEpochDay(epochDay).startOfDayEpochMs;

Tx tx(String id, String type, String account, int amount, int epochDay, {String? to, String? category}) => Tx(
  id: id,
  type: type,
  date: ms(epochDay),
  accountId: account,
  toAccountId: to,
  amount: amount,
  toAmount: to == null ? null : amount,
  categoryId: category,
  createdAt: 1,
  updatedAt: 1,
);

const bindings = [
  SourceBinding(kind: SourceKind.splitwise, accountId: 'splitwise'),
  SourceBinding(kind: SourceKind.splitkaro, accountId: 'splitkaro'),
  SourceBinding(kind: SourceKind.borrow, accountId: 'borrow'),
];

OrbitData ledger(List<Tx> txs, {List<Account>? accounts}) => OrbitData(
  groups: const [],
  accounts: accounts ?? [hdfc, splitwise, splitkaro, borrow],
  categories: const [],
  txs: txs,
  recurring: const [],
  currencies: const [],
);

/// What the saver would leave behind: entries and F5 records after applying [plan].
class World {
  World(this.snapshot, this.txs);
  SourcesSnapshot snapshot;
  List<Tx> txs;
  final trashed = <String>[];
  var _n = 0;

  void apply(BillPlan plan) {
    final roles = [...plan.roles];
    final byId = {for (final t in txs) t.id: t};
    for (final c in plan.changes) {
      switch (c) {
        case CreateEntry(:final entry):
          final id = 'e${++_n}';
          byId[id] = _tx(id, entry);
          roles.add(RoleLink(txId: id, billId: plan.bill.id, role: entry.role));
        case UpdateEntry(:final txId, :final entry):
          byId[txId] = _tx(txId, entry);
        case ReleaseEntry(:final txId, :final entry):
          byId[txId] = _tx(txId, entry);
        case TrashEntry(:final txId):
          byId.remove(txId);
          trashed.add(txId);
      }
    }
    txs = byId.values.toList();
    snapshot = snapshot.copyWith(
      bills: [...snapshot.bills.where((b) => b.id != plan.bill.id), plan.bill],
      roles: [...snapshot.roles.where((r) => r.billId != plan.bill.id), ...roles],
    );
  }

  static Tx _tx(String id, ProposedEntry e) =>
      tx(id, e.type, e.accountId, e.amount, e.date, to: e.toAccountId, category: e.categoryId);

  int balance(String account) {
    var b = 0;
    for (final t in txs) {
      if (t.type == TxType.expense && t.accountId == account) b -= t.amount;
      if (t.type == TxType.income && t.accountId == account) b += t.amount;
      if (t.type == TxType.transfer) {
        if (t.accountId == account) b -= t.amount;
        if (t.toAccountId == account) b += t.toAmount ?? t.amount;
      }
    }
    return b;
  }

  List<Tx> get expenses => [
    for (final t in txs)
      if (t.type == TxType.expense) t,
  ];
}
