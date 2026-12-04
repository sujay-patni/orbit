import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/parsing.dart';
import 'package:orbit/core/utils/seed_currency.dart';
import 'package:orbit/shared/ledger/domain/amount_calculator.dart';
import 'package:orbit/shared/ledger/domain/budgets.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

/// Everything the screens show, kept in memory and recomputed when the database changes
///. Calculations for income, expenses, budgets, cards and totals.
class LedgerView {
  LedgerView({
    this.groups = const [],
    this.accounts = const [],
    this.categories = const [],
    this.txs = const [],
    this.currencies = const [],
    this.recurring = const [],
    this.bookmarks = const [],
    this.budgets = const [],
    this.tags = const [],
    this.memos = const [],
    this.settings = const Settings(),
    this.balances = const {},
    this.loaded = false,
    this.ownedTransactionIds = const {},
  });

  static const modifiedBal = 'Modified Bal.';
  static const totalBudget = 'Total Budget';
  static const impliedTotal = 'total';

  final List<AccountGroup> groups;

  /// Every account, deleted ones included (history needs them). Use [liveAccounts] for lists.
  final List<Account> accounts;
  final List<Category> categories;

  /// Newest first.
  final List<Tx> txs;
  final List<Currency> currencies;
  final List<Recurring> recurring;
  final List<Bookmark> bookmarks;
  final List<Budget> budgets;
  final List<Tag> tags;
  final List<Memo> memos;
  final Settings settings;
  final Map<String, int> balances;
  final bool loaded;
  final Set<String> ownedTransactionIds;

  late final List<Tx> uncategorisedEntries = [
    for (final row in txs)
      if (row.type != TxType.transfer && row.categoryId == null && !ownedTransactionIds.contains(row.id)) row,
  ];
  late final int uncategorisedRecurringCount = recurring
      .where((row) => row.type != TxType.transfer && row.categoryId == null)
      .length;

  late final Map<String, Account> accountById = {for (final a in accounts) a.id: a};
  late final Map<String, Category> categoryById = {for (final c in categories) c.id: c};
  late final Map<String, AccountGroup> groupById = {for (final g in groups) g.id: g};
  late final Map<String, Tag> tagById = {for (final t in tags) t.id: t};
  late final List<Account> liveAccounts = accounts.where((a) => !a.deleted).toList();
  late final Map<String, double> _rateByCode = {for (final c in currencies) c.code: c.main ? 1.0 : c.rate};
  late final String mainCurrency = currencies.where((c) => c.main).firstOrNull?.code ?? SeedCurrency.code;

  /// The caller supplies readiness after loading/recovery/recurrence catch-up; never infer it from empty rows.
  BalanceSnapshotResult balanceSnapshotThrough(LocalDate date, LedgerReadiness readiness) =>
      balanceSnapshot(txs, accounts, date, readiness);

  String? kindOf(String? accountId) {
    final g = accountById[accountId]?.groupId;
    return g == null ? null : groupById[g]?.kind;
  }

  bool isCard(String? accountId) => accountById[accountId]?.isCard == true;

  /// Converts an amount in an account's currency into the main currency.
  int toMain(int minor, String? accountId) {
    final code = accountById[accountId]?.currency;
    return code == null ? minor : convert(minor, code, mainCurrency);
  }

  /// Value of one unit of [from] in [to].
  double rate(String from, String to) => (_rateByCode[from] ?? 1.0) / (_rateByCode[to] ?? 1.0);

  int convert(int minor, String from, String to) =>
      from == to ? minor : convertMinor(minor, _rateByCode[from] ?? 1.0, _rateByCode[to] ?? 1.0);

  Iterable<Category> pickableCategories([String? type]) => pickableLedgerCategories(categories, type);

  Category? topCategory(String? id) {
    final c = id == null ? null : categoryById[id];
    if (c == null) return null;
    return (c.parentId == null ? null : categoryById[c.parentId]) ?? c;
  }

  /// Entries without a category represent balance adjustments and appear as "Modified Bal."
  String categoryLabel(String? id) {
    final c = id == null ? null : categoryById[id];
    if (c == null) return modifiedBal;
    final p = c.parentId == null ? null : categoryById[c.parentId];
    return p != null ? '${p.name}/${c.name}' : c.name;
  }

  bool get _lumpDefault => settings.cardDisplay == Settings.cardLumpSum;

  /// What a transaction adds to income and expense totals, in the main currency.
  /// Transfers count as neither, except into/out of a "transfer-as-expense" account; with card display
  /// "lump sum" card spending isn't counted when used and the card payment counts instead (not in Stats,
  /// which passes lump = false).
  Flow flowOf(Tx t, {bool? lump}) {
    if (t.isOpeningBalance) return Flow.none;
    final l = lump ?? _lumpDefault;
    switch (t.type) {
      case TxType.income:
        return Flow(toMain(t.amount, t.accountId), 0);
      case TxType.expense:
        return l && isCard(t.accountId) ? Flow.none : Flow(0, toMain(t.amount, t.accountId));
      default:
        final from = accountById[t.accountId];
        final to = accountById[t.toAccountId];
        if (to?.transferAsExpense == true && from?.transferAsExpense != true) {
          return Flow(0, toMain(t.amount, t.accountId));
        }
        if (from?.transferAsExpense == true && to?.transferAsExpense != true) {
          return Flow(toMain(t.toAmount ?? t.amount, t.toAccountId), 0);
        }
        if (l && to?.isCard == true && from?.isCard != true) return Flow(0, toMain(t.amount, t.accountId));
        return Flow.none;
    }
  }

  (int income, int expense) sums(Iterable<Tx> list, {bool? lump}) {
    var i = 0, e = 0;
    for (final t in list) {
      final f = flowOf(t, lump: lump);
      i += f.income;
      e += f.expense;
    }
    return (i, e);
  }

  /// Stats-tab totals: card spending always counted when used.
  (int income, int expense) statSums(Iterable<Tx> list) => sums(list, lump: false);

  /// Key and label a transaction is grouped under in Stats (top-level category by default).
  (String key, String label) statGroup(Tx t, {bool sub = false}) {
    if (t.type == TxType.transfer) {
      final other = accountById[t.toAccountId]?.transferAsExpense == true || isCard(t.toAccountId)
          ? t.toAccountId
          : t.accountId;
      return ('acct:$other', accountById[other]?.name ?? 'Transfer');
    }
    if (sub) {
      return (t.categoryId ?? 'none', (t.categoryId == null ? null : categoryById[t.categoryId]?.name) ?? modifiedBal);
    }
    final top = topCategory(t.categoryId);
    return (top?.id ?? 'none', top?.name ?? modifiedBal);
  }

  List<Tx> inPeriod(Period p) => txs.where((t) => p.containsEpoch(t.date)).toList();

  /// The "Fees" expense saved with a transfer linked to the transfer.
  Tx? feeOf(Tx t) => t.feeId == null
      ? null
      : txs.where((x) => x.feeId == t.feeId && x.id != t.id && x.type == TxType.expense).firstOrNull;

  /// Entries a budget counts: its category (subcategories included), or every expense for the total.
  List<Tx> budgetEntries(String? categoryId, List<Tx> list) => list
      .where(
        (t) =>
            flowOf(t).expense != 0 &&
            (categoryId == null || topCategory(t.categoryId)?.id == categoryId || t.categoryId == categoryId),
      )
      .toList();

  /// The month's budget lines, total first. Without a total budget, a "Total Budget" line sums the
  /// category budgets.
  List<BudgetLine> budgetLines(YearMonth month) {
    if (budgets.isEmpty) return const [];
    final list = inPeriod(monthPeriod(month, settings));
    BudgetLine line(Budget b, String label) {
      final e = budgetEntries(b.categoryId, list);
      return BudgetLine(b.id, label, b.amountFor(month), e.fold(0, (s, t) => s + flowOf(t).expense), e);
    }

    final categoryLines = [
      for (final b in budgets.where((b) => b.categoryId != null)) line(b, categoryLabel(b.categoryId)),
    ];
    final explicitTotal = budgets.where((b) => b.categoryId == null).firstOrNull;
    final total = explicitTotal != null
        ? line(explicitTotal, totalBudget)
        : BudgetLine(
            impliedTotal,
            totalBudget,
            categoryLines.fold(0, (s, l) => s + l.budget),
            categoryLines.fold(0, (s, l) => s + l.used),
            sortedByStable(
              distinctBy(categoryLines.expand((l) => l.entries), (t) => t.id),
              (t) => t.date,
              descending: true,
            ),
          );
    return [total, ...categoryLines];
  }

  /// Card columns: outstanding = current-cycle withdrawals capped at signed debt
  /// (negative = credit); payable = signed debt − outstanding.
  CardStatus cardStatus(Account a, [LocalDate? today]) {
    final day = today ?? LocalDate.today();
    final cycle = cardCycle(day, a.statementDay ?? 1);
    final signedOwed = -(balances[a.id] ?? 0);
    final owed = signedOwed < 0 ? 0 : signedOwed;
    var withdrawals = 0;
    for (final t in txs) {
      if (t.accountId == a.id &&
          (t.type == TxType.expense || t.type == TxType.transfer) &&
          cycle.containsEpoch(t.date)) {
        withdrawals += t.amount;
      }
    }
    final outstanding = withdrawals > signedOwed ? signedOwed : withdrawals;
    return CardStatus(
      owed,
      outstanding,
      signedOwed - outstanding,
      cycle,
      cardDueDate(cardCycle(cycle.start.minusDays(1), a.statementDay ?? 1), a.paymentDay ?? 1),
    );
  }

  /// Assets are positive balances, liabilities negative; excluded and deleted accounts are left out.
  late final Totals totals = () {
    var assets = 0, liabilities = 0;
    for (final acc in accounts) {
      if (!acc.includeInTotals || acc.deleted) continue;
      final v = toMain(balances[acc.id] ?? 0, acc.id);
      if (v >= 0) {
        assets += v;
      } else {
        liabilities += v;
      }
    }
    return Totals(assets, liabilities);
  }();

  MonthSummary monthSummary(YearMonth ym) {
    final p = monthPeriod(ym, settings);
    final list = inPeriod(p);
    final prev = sums(inPeriod(monthPeriod(ym.minusMonths(1), settings))).$2;
    final exp = sums(list).$2;
    const cashLike = {GroupKind.cash, GroupKind.bank};
    final lump = _lumpDefault;
    var cash = 0, card = 0, cardIn = 0, out = 0;
    for (final t in list) {
      if (t.isOpeningBalance) continue;
      final fk = kindOf(t.accountId), tk = kindOf(t.toAccountId);
      final amt = toMain(t.amount, t.accountId);
      switch (t.type) {
        case TxType.expense:
          if (fk == GroupKind.card) {
            card += amt;
          } else if (cashLike.contains(fk)) {
            cash += amt;
          }
        case TxType.income:
          if (fk == GroupKind.card) cardIn += amt;
        case TxType.transfer:
          if (fk == GroupKind.card) card += amt;
          if (tk == GroupKind.card) cardIn += toMain(t.toAmount ?? t.amount, t.toAccountId);
          if (cashLike.contains(fk) && !cashLike.contains(tk) && tk != GroupKind.card) out += amt;
          // Lump sum: card bill payments from cash/bank count as that month's cash/bank expense.
          if (lump && cashLike.contains(fk) && tk == GroupKind.card) cash += amt;
      }
    }
    // Round the percentage and narrow it to a signed 32-bit integer.
    return MonthSummary(prev > 0 ? roundHalfUp((exp * 100.0) / prev).toSigned(32) : null, cash, card, cardIn, out);
  }

  /// Carry-over: running income − expense before [p] starts (only when the setting is on).
  int carryOverBefore(Period p) {
    if (!settings.carryOver) return 0;
    final (i, e) = sums(txs.where((t) => t.date < p.startEpoch));
    return i - e;
  }

  /// Recurring entries still to come in a period.
  List<Upcoming> upcomingIn(Period p, {int? now}) {
    final current = now ?? DateTime.now().millisecondsSinceEpoch;
    final out = <Upcoming>[];
    for (final r in recurring) {
      if (!r.active) continue;
      var d = r.nextDate;
      var n = 0;
      while (d < p.endEpoch && n < 62) {
        if (d >= p.startEpoch && d > current && (r.endDate == null || d <= r.endDate!)) out.add(Upcoming(r, d));
        d = nextOccurrence(d, r.frequency);
        n++;
      }
    }
    return sortedByStable(out, (u) => u.date);
  }

  /// Amount a recurring entry adds, in its account's currency.
  int recurringAmount(Recurring r) {
    final acctCur = accountById[r.accountId]?.currency ?? mainCurrency;
    return r.currency == null ? r.amount : convert(r.amount, r.currency!, acctCur);
  }

  /// Notes used before, most frequent first (for autocomplete).
  late final List<String> noteHistory = () {
    final counts = <String, int>{};
    for (final t in txs) {
      final n = t.note.trim();
      if (n.isNotEmpty) counts[n] = (counts[n] ?? 0) + 1;
    }
    return sortedByStable(counts.entries, (e) => e.value, descending: true).map((e) => e.key).toList();
  }();

  /// Looks at the last 30 entries with [note] (any case); the most common mix wins, the most recent
  /// one breaking ties.
  Usual? usualFor(String note) {
    final key = note.trim();
    if (key.isEmpty) return null;
    final recent = txs.where((t) => equalsIgnoreCase(t.note.trim(), key) && t.splitId == null).take(30).toList();
    if (recent.isEmpty) return null;
    final groupsByMix = <String, List<Tx>>{};
    for (final t in recent) {
      groupsByMix
          .putIfAbsent('${t.type}\u0000${t.accountId}\u0000${t.toAccountId}\u0000${t.categoryId}', () => [])
          .add(t);
    }
    final best = maxByFirst(groupsByMix.values, (g) => g.length).first;
    return Usual(best.type, best.accountId, best.toAccountId, best.categoryId, best.amount);
  }
}

class Flow {
  const Flow(this.income, this.expense);
  static const none = Flow(0, 0);
  final int income, expense;
  @override
  bool operator ==(Object other) => other is Flow && other.income == income && other.expense == expense;
  @override
  int get hashCode => Object.hash(income, expense);
}

/// One budget's month: [id] is the budget's id, or [LedgerView.impliedTotal] for the sum of category budgets.
class BudgetLine {
  const BudgetLine(this.id, this.label, this.budget, this.used, this.entries);
  final String id, label;
  final int budget, used;
  final List<Tx> entries;
}

class CardStatus {
  const CardStatus(this.owed, this.outstanding, this.payable, this.cycle, this.dueDate);

  /// Total owed now (positive).
  final int owed;

  /// This cycle's spending, not yet billed; negative means credit.
  final int outstanding;

  /// Billed from earlier cycles, due on the payment date.
  final int payable;
  final Period cycle;
  final LocalDate dueDate;
}

class Totals {
  const Totals(this.assets, this.liabilities);
  final int assets, liabilities;
  int get net => assets + liabilities;
}

class MonthSummary {
  const MonthSummary(
    this.comparedToLastMonth,
    this.cashAccountExpense,
    this.cardExpense,
    this.cardDeposits,
    this.transferOut,
  );

  /// This month's expense as % of last month's.
  final int? comparedToLastMonth;

  /// Expenses paid from Cash / Accounts groups.
  final int cashAccountExpense;

  /// Spending + transfers out of cards.
  final int cardExpense;

  /// Payments and refunds into cards.
  final int cardDeposits;

  /// Cash / Accounts → other groups (investments, savings…).
  final int transferOut;
}

class Upcoming {
  const Upcoming(this.r, this.date);
  final Recurring r;
  final int date;
}

class Usual {
  const Usual(this.type, this.accountId, this.toAccountId, this.categoryId, this.amount);
  final String type, accountId;
  final String? toAccountId, categoryId;
  final int amount;
}
