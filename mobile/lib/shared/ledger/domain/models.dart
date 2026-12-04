/// Orbit's ledger model. Money is in minor units (paise for INR) as int, so
/// sums are exact. Dates are epoch milliseconds in the device's local zone.
library;

import 'package:orbit/core/database/system_categories.dart';
import 'package:orbit/core/preferences/settings.dart';

export 'package:orbit/core/database/system_categories.dart';

abstract final class TxType {
  static const income = 'income', expense = 'expense', transfer = 'transfer';
}

enum CategoryWriteOrigin { ordinary, balanceAdjustment, markAdjustment, undo }

class LedgerInvariantViolation implements Exception {
  const LedgerInvariantViolation(this.message);
  final String message;
  @override
  String toString() => message;
}

String? categoryIssue(
  String type,
  String? categoryId,
  Iterable<Category> categories, {
  bool existing = false,
  String? previousCategoryId,
  CategoryWriteOrigin origin = CategoryWriteOrigin.ordinary,
}) {
  if (SystemCategories.contains(previousCategoryId) &&
      (previousCategoryId != categoryId || type == TxType.transfer) &&
      origin != CategoryWriteOrigin.undo) {
    return 'This category is managed by Orbit.';
  }
  if (type == TxType.transfer) return null;
  if (categoryId == null) {
    if (existing && (previousCategoryId == null || origin == CategoryWriteOrigin.undo)) return null;
    return 'Choose a category before saving.';
  }
  final category = categories.where((c) => c.id == categoryId).firstOrNull;
  if (category == null ||
      category.type != type ||
      (category.archived && categoryId != previousCategoryId && origin != CategoryWriteOrigin.undo)) {
    return 'A selected category is no longer available. Choose it again before saving.';
  }
  if (category.isSystem &&
      categoryId != previousCategoryId &&
      origin != CategoryWriteOrigin.balanceAdjustment &&
      !(origin == CategoryWriteOrigin.markAdjustment && existing && previousCategoryId == null)) {
    return 'This category is managed by Orbit.';
  }
  return null;
}

abstract final class GroupKind {
  static const cash = 'cash', bank = 'bank', card = 'card', wallet = 'wallet', savings = 'savings';
  static const investment = 'investment', receivable = 'receivable', loan = 'loan', insurance = 'insurance';
  static const other = 'other', debit = 'debit', shared = 'shared';

  /// Group types offered when adding an account or group, in display order (0.6 F4 PLAN §18.12, owner: "Only
  /// these 5"). The other kinds stay valid data: an existing group keeps its kind ([choicesFor]).
  static const choices = [
    (bank, 'Accounts'),
    (cash, 'Cash'),
    (card, 'Cards'),
    (investment, 'Investments'),
    (shared, 'Shared'),
  ];

  /// Names of kinds no longer offered, for groups that already have them.
  static const _legacy = {
    wallet: 'Top-Up/Prepaid',
    savings: 'Savings',
    receivable: 'Receivable',
    loan: 'Loan',
    insurance: 'Insurance',
    other: 'Others',
    debit: 'Debit Card',
  };

  /// The display name of [kind]; an unknown kind shows as itself.
  static String labelOf(String kind) => choices.where((c) => c.$1 == kind).firstOrNull?.$2 ?? _legacy[kind] ?? kind;

  /// [choices], plus [current] when it is a kind no longer offered, so editing an existing group never loses
  /// its own kind (and offers no other removed one).
  static List<(String, String)> choicesFor(String? current) => [
    ...choices,
    if (current != null && !choices.any((c) => c.$1 == current)) (current, labelOf(current)),
  ];
}

/// Repeat options in display order.
abstract final class Frequency {
  static const daily = 'daily', weekdays = 'weekdays', weekend = 'weekend', weekly = 'weekly';
  static const biweekly = 'every2weeks', fourweekly = 'every4weeks', monthly = 'monthly', monthEnd = 'monthEnd';
  static const bimonthly = 'every2months', quarterly = 'every3months', fourmonthly = 'every4months';
  static const halfyearly = 'every6months', yearly = 'yearly';

  static const all = [
    (daily, 'Every Day'),
    (weekdays, 'Weekdays'),
    (weekend, 'Weekend'),
    (weekly, 'Every Week'),
    (biweekly, 'Every 2 weeks'),
    (fourweekly, 'Every 4 weeks'),
    (monthly, 'Every Month'),
    (monthEnd, 'The end of the month'),
    (bimonthly, 'Every 2 Month'),
    (quarterly, 'Every 3 Month'),
    (fourmonthly, 'Every 4 Month'),
    (halfyearly, 'Every 6 Month'),
    (yearly, 'Annually'),
  ];

  static String label(String f) => all.where((e) => e.$1 == f).map((e) => e.$2).firstOrNull ?? f;
}

const trashDays = 30;
const _absent = Object();

class AccountGroup {
  const AccountGroup({required this.id, required this.name, required this.kind, required this.sortOrder});
  final String id, name, kind;
  final int sortOrder;

  AccountGroup copyWith({String? name, String? kind, int? sortOrder}) =>
      AccountGroup(id: id, name: name ?? this.name, kind: kind ?? this.kind, sortOrder: sortOrder ?? this.sortOrder);

  @override
  bool operator ==(Object other) =>
      other is AccountGroup &&
      other.id == id &&
      other.name == name &&
      other.kind == kind &&
      other.sortOrder == sortOrder;
  @override
  int get hashCode => Object.hash(id, name, kind, sortOrder);
}

class Account {
  const Account({
    required this.id,
    required this.name,
    required this.groupId,
    required this.currency,
    required this.hidden,
    required this.sortOrder,
    this.note,
    this.statementDay,
    this.paymentDay,
    this.payFromAccountId,
    this.transferAsExpense = false,
    this.deleted = false,
    this.includeInTotals = true,
  });

  final String id, name, groupId, currency;

  /// Hidden accounts are left out of lists and pickers; inclusion in totals is independent.
  final bool hidden;
  final int sortOrder;
  final String? note;

  /// Credit cards only: settlement (statement) day and payment day of the month.
  final int? statementDay, paymentDay;
  final String? payFromAccountId;

  /// Transfers into this account count as expense, and out of it as income.
  final bool transferAsExpense;

  /// Deleted accounts are kept (so history stays intact) and can be restored.
  final bool deleted;
  final bool includeInTotals;

  bool get isCard => paymentDay != null;

  Account copyWith({
    String? name,
    String? groupId,
    String? currency,
    bool? hidden,
    int? sortOrder,
    Object? note = _absent,
    Object? statementDay = _absent,
    Object? paymentDay = _absent,
    Object? payFromAccountId = _absent,
    bool? transferAsExpense,
    bool? deleted,
    bool? includeInTotals,
  }) => Account(
    id: id,
    name: name ?? this.name,
    groupId: groupId ?? this.groupId,
    currency: currency ?? this.currency,
    hidden: hidden ?? this.hidden,
    sortOrder: sortOrder ?? this.sortOrder,
    note: note == _absent ? this.note : note as String?,
    statementDay: statementDay == _absent ? this.statementDay : statementDay as int?,
    paymentDay: paymentDay == _absent ? this.paymentDay : paymentDay as int?,
    payFromAccountId: payFromAccountId == _absent ? this.payFromAccountId : payFromAccountId as String?,
    transferAsExpense: transferAsExpense ?? this.transferAsExpense,
    deleted: deleted ?? this.deleted,
    includeInTotals: includeInTotals ?? this.includeInTotals,
  );

  List<Object?> get _fields => [
    id,
    name,
    groupId,
    currency,
    hidden,
    sortOrder,
    note,
    statementDay,
    paymentDay,
    payFromAccountId,
    transferAsExpense,
    deleted,
    includeInTotals,
  ];
  @override
  bool operator ==(Object other) => other is Account && _listEquals(other._fields, _fields);
  @override
  int get hashCode => Object.hashAll(_fields);
}

Iterable<Category> pickableLedgerCategories(Iterable<Category> categories, [String? type]) =>
    categories.where((c) => !c.archived && !c.isSystem && (type == null || c.type == type));

class Category {
  const Category({
    required this.id,
    required this.name,
    required this.type,
    required this.parentId,
    required this.sortOrder,
    required this.archived,
  });
  final String id, name;

  /// income or expense
  final String type;
  final String? parentId;
  final int sortOrder;
  final bool archived;

  bool get isSystem => SystemCategories.contains(id);

  Category copyWith({String? name, Object? parentId = _absent, int? sortOrder, bool? archived}) => Category(
    id: id,
    name: name ?? this.name,
    type: type,
    parentId: parentId == _absent ? this.parentId : parentId as String?,
    sortOrder: sortOrder ?? this.sortOrder,
    archived: archived ?? this.archived,
  );

  List<Object?> get _fields => [id, name, type, parentId, sortOrder, archived];
  @override
  bool operator ==(Object other) => other is Category && _listEquals(other._fields, _fields);
  @override
  int get hashCode => Object.hashAll(_fields);
}

class Tx {
  const Tx({
    required this.id,
    required this.type,
    required this.date,
    required this.accountId,
    this.toAccountId,
    required this.amount,
    this.toAmount,
    this.categoryId,
    this.note = '',
    this.description = '',
    this.currency,
    this.originalAmount,
    this.recurringId,
    required this.createdAt,
    required this.updatedAt,
    this.tags = '',
    this.splitId,
    this.splitPart,
    this.splitTotal,
    this.feeId,
  });

  final String id, type;

  /// Epoch milliseconds.
  final int date;
  final String accountId;
  final String? toAccountId;

  /// In the account's currency, minor units; negative income/expense entries reverse the flow.
  final int amount;

  /// Transfers between currencies: amount received, in the destination's currency.
  final int? toAmount;
  final String? categoryId;
  final String note, description;

  /// Currency actually paid in, when different from the account's.
  final String? currency;
  final double? originalAmount;
  final String? recurringId;
  final int createdAt, updatedAt;

  /// Tag ids, comma separated.
  final String tags;

  /// Instalments: all parts share splitId; part n of total.
  final String? splitId;
  final int? splitPart, splitTotal;

  /// A transfer and the "Fees" expense saved with it share this id.
  final String? feeId;

  bool get canMarkBalanceAdjustment =>
      (type == TxType.income || type == TxType.expense) && categoryId == null && note == 'Difference';

  bool get isOpeningBalance => type != TxType.transfer && SystemCategories.isOpening(categoryId);

  Tx copyWith({
    String? id,
    String? type,
    int? date,
    String? accountId,
    Object? toAccountId = _absent,
    int? amount,
    Object? toAmount = _absent,
    Object? categoryId = _absent,
    String? note,
    String? description,
    Object? currency = _absent,
    Object? originalAmount = _absent,
    Object? recurringId = _absent,
    int? createdAt,
    int? updatedAt,
    String? tags,
    Object? splitId = _absent,
    Object? splitPart = _absent,
    Object? splitTotal = _absent,
    Object? feeId = _absent,
  }) => Tx(
    id: id ?? this.id,
    type: type ?? this.type,
    date: date ?? this.date,
    accountId: accountId ?? this.accountId,
    toAccountId: toAccountId == _absent ? this.toAccountId : toAccountId as String?,
    amount: amount ?? this.amount,
    toAmount: toAmount == _absent ? this.toAmount : toAmount as int?,
    categoryId: categoryId == _absent ? this.categoryId : categoryId as String?,
    note: note ?? this.note,
    description: description ?? this.description,
    currency: currency == _absent ? this.currency : currency as String?,
    originalAmount: originalAmount == _absent ? this.originalAmount : originalAmount as double?,
    recurringId: recurringId == _absent ? this.recurringId : recurringId as String?,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    tags: tags ?? this.tags,
    splitId: splitId == _absent ? this.splitId : splitId as String?,
    splitPart: splitPart == _absent ? this.splitPart : splitPart as int?,
    splitTotal: splitTotal == _absent ? this.splitTotal : splitTotal as int?,
    feeId: feeId == _absent ? this.feeId : feeId as String?,
  );

  List<Object?> get _fields => [
    id,
    type,
    date,
    accountId,
    toAccountId,
    amount,
    toAmount,
    categoryId,
    note,
    description,
    currency,
    originalAmount,
    recurringId,
    createdAt,
    updatedAt,
    tags,
    splitId,
    splitPart,
    splitTotal,
    feeId,
  ];
  @override
  bool operator ==(Object other) => other is Tx && _listEquals(other._fields, _fields);
  @override
  int get hashCode => Object.hashAll(_fields);
}

class Recurring {
  const Recurring({
    required this.id,
    required this.type,
    required this.accountId,
    this.toAccountId,
    required this.amount,
    this.categoryId,
    this.note = '',
    required this.frequency,
    required this.nextDate,
    this.endDate,
    this.active = true,
    this.currency,
    this.description = '',
    this.tags = '',
  });
  final String id, type, accountId;
  final String? toAccountId;

  /// In [currency] when set, otherwise in the account's currency.
  final int amount;
  final String? categoryId;
  final String note, frequency;
  final int nextDate;
  final int? endDate;
  final bool active;
  final String? currency;
  final String description, tags;

  Recurring copyWith({int? nextDate, bool? active, Object? endDate = _absent, int? amount}) => Recurring(
    id: id,
    type: type,
    accountId: accountId,
    toAccountId: toAccountId,
    amount: amount ?? this.amount,
    categoryId: categoryId,
    note: note,
    frequency: frequency,
    nextDate: nextDate ?? this.nextDate,
    endDate: endDate == _absent ? this.endDate : endDate as int?,
    active: active ?? this.active,
    currency: currency,
    description: description,
    tags: tags,
  );

  List<Object?> get _fields => [
    id,
    type,
    accountId,
    toAccountId,
    amount,
    categoryId,
    note,
    frequency,
    nextDate,
    endDate,
    active,
    currency,
    description,
    tags,
  ];
  @override
  bool operator ==(Object other) => other is Recurring && _listEquals(other._fields, _fields);
  @override
  int get hashCode => Object.hashAll(_fields);
}

class Currency {
  const Currency({
    required this.code,
    required this.name,
    required this.symbol,
    required this.rate,
    required this.main,
  });
  final String code, name, symbol;

  /// Value of 1 unit in the main currency.
  final double rate;
  final bool main;

  @override
  bool operator ==(Object other) =>
      other is Currency &&
      other.code == code &&
      other.name == name &&
      other.symbol == symbol &&
      other.rate == rate &&
      other.main == main;
  @override
  int get hashCode => Object.hash(code, name, symbol, rate, main);
}

/// A bookmarked transaction template.
class Bookmark {
  const Bookmark({
    required this.id,
    required this.type,
    required this.accountId,
    this.toAccountId,
    required this.amount,
    this.categoryId,
    this.note = '',
    this.description = '',
    required this.sortOrder,
  });
  final String id, type;
  final String? accountId, toAccountId;
  final int? amount;
  final String? categoryId;
  final String note, description;
  final int sortOrder;

  List<Object?> get _fields => [id, type, accountId, toAccountId, amount, categoryId, note, description, sortOrder];
  @override
  bool operator ==(Object other) => other is Bookmark && _listEquals(other._fields, _fields);
  @override
  int get hashCode => Object.hashAll(_fields);
}

/// Monthly budget for one category, or for all spending when categoryId is null. [amount] is the
/// original row (period 0) and [periods] the later "YYYYMM:minor" rows, comma separated.
class Budget {
  const Budget({
    required this.id,
    required this.categoryId,
    required this.amount,
    required this.sortOrder,
    this.periods = '',
  });
  final String id;
  final String? categoryId;
  final int amount, sortOrder;
  final String periods;

  Budget copyWith({int? amount, int? sortOrder, String? periods}) => Budget(
    id: id,
    categoryId: categoryId,
    amount: amount ?? this.amount,
    sortOrder: sortOrder ?? this.sortOrder,
    periods: periods ?? this.periods,
  );

  @override
  bool operator ==(Object other) =>
      other is Budget &&
      other.id == id &&
      other.categoryId == categoryId &&
      other.amount == amount &&
      other.sortOrder == sortOrder &&
      other.periods == periods;
  @override
  int get hashCode => Object.hash(id, categoryId, amount, sortOrder, periods);
}

class Tag {
  const Tag({required this.id, required this.name, required this.sortOrder});
  final String id, name;
  final int sortOrder;
  @override
  bool operator ==(Object other) =>
      other is Tag && other.id == id && other.name == name && other.sortOrder == sortOrder;
  @override
  int get hashCode => Object.hash(id, name, sortOrder);
}

/// A dated standalone memo, separate from a transaction's note. [color] is a signed 32-bit ARGB int.
class Memo {
  const Memo({
    required this.id,
    required this.date,
    this.title = '',
    this.text = '',
    this.color = defaultColor,
    this.pinned = false,
  });
  static const defaultColor = -16723812; // 0xFF00D09C as a signed Int
  final String id;
  final int date;
  final String title, text;
  final int color;
  final bool pinned;
  @override
  bool operator ==(Object other) =>
      other is Memo &&
      other.id == id &&
      other.date == date &&
      other.title == title &&
      other.text == text &&
      other.color == color &&
      other.pinned == pinned;
  @override
  int get hashCode => Object.hash(id, date, title, text, color, pinned);
}

/// A deleted transaction kept for [trashDays] days. [json] is the entry as in a backup.
class TrashedTx {
  const TrashedTx({required this.id, required this.json, required this.deletedAt});
  final String id, json;
  final int deletedAt;
}

/// Everything in a backup's core section.
class OrbitData {
  const OrbitData({
    required this.groups,
    required this.accounts,
    required this.categories,
    required this.txs,
    required this.recurring,
    required this.currencies,
    this.bookmarks = const [],
    this.budgets = const [],
    this.tags = const [],
    this.settings,
    this.memos = const [],
  });
  final List<AccountGroup> groups;
  final List<Account> accounts;
  final List<Category> categories;
  final List<Tx> txs;
  final List<Recurring> recurring;
  final List<Currency> currencies;
  final List<Bookmark> bookmarks;
  final List<Budget> budgets;
  final List<Tag> tags;
  final Settings? settings;
  final List<Memo> memos;

  Iterable<Category> pickableCategories([String? type]) => pickableLedgerCategories(categories, type);

  OrbitData copyWith({
    List<AccountGroup>? groups,
    List<Account>? accounts,
    List<Category>? categories,
    List<Tx>? txs,
    List<Recurring>? recurring,
    List<Currency>? currencies,
    List<Bookmark>? bookmarks,
    List<Budget>? budgets,
    List<Tag>? tags,
    Object? settings = _absent,
    List<Memo>? memos,
  }) => OrbitData(
    groups: groups ?? this.groups,
    accounts: accounts ?? this.accounts,
    categories: categories ?? this.categories,
    txs: txs ?? this.txs,
    recurring: recurring ?? this.recurring,
    currencies: currencies ?? this.currencies,
    bookmarks: bookmarks ?? this.bookmarks,
    budgets: budgets ?? this.budgets,
    tags: tags ?? this.tags,
    settings: settings == _absent ? this.settings : settings as Settings?,
    memos: memos ?? this.memos,
  );
}

bool _listEquals(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
