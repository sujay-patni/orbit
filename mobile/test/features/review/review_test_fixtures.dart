import 'package:orbit/core/preferences/settings.dart';
// Synthetic ledgers for the monthly review tests. No real data.
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/review/data/monthly_review_engine.dart';
import 'package:orbit/features/review/data/review_investment_model.dart';
import 'package:orbit/features/review/data/review_sources.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/review/domain/review_note.dart';
import 'package:orbit/features/shared_money/data/sources/sources_month.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../shared_money/report_test_inputs.dart';

int day(String iso) => LocalDate.parse(iso).startOfDayEpochMs;

const bank = Account(id: 'bank', name: 'Synthetic bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const usd = Account(id: 'usd', name: 'Synthetic USD', groupId: 'g', currency: 'USD', hidden: false, sortOrder: 1);
const demat = Account(
  id: 'demat',
  name: 'Synthetic demat',
  groupId: 'inv',
  currency: 'INR',
  hidden: false,
  sortOrder: 2,
);
const savings = Account(
  id: 'save',
  name: 'Synthetic savings',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 3,
);

const inr = Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true);

Category cat(String id, String name, {String? parent, String type = 'expense'}) =>
    Category(id: id, name: name, type: type, parentId: parent, sortOrder: 0, archived: false);

final categories = [
  cat('food', 'Food & dining'),
  cat('food-out', 'Eating out', parent: 'food'),
  cat('travel', 'Travel'),
  cat('shop', 'Shopping'),
  cat('salary', 'Salary', type: 'income'),
];

Tx tx(
  String id,
  String type,
  int amount,
  String date, {
  String account = 'bank',
  String? to,
  String? category,
  String note = '',
  String? created,
}) => Tx(
  id: id,
  type: type,
  date: day(date),
  accountId: account,
  toAccountId: to,
  amount: amount,
  categoryId: category,
  note: note,
  createdAt: created == null ? day(date) : day(created),
  updatedAt: 1,
);

LedgerView ledger(
  List<Tx> txs, {
  Settings settings = const Settings(),
  List<Budget> budgets = const [],
  List<Currency> currencies = const [inr],
}) => LedgerView(
  accounts: const [bank, usd, demat, savings],
  categories: categories,
  txs: txs,
  currencies: currencies,
  budgets: budgets,
  settings: settings,
  loaded: true,
);

SharedReady sharedLoad(LedgerView s, [SharedSnapshot shared = const SharedSnapshot()]) => SharedReady(
  shared,
  0,
  const {},
  OrbitData(
    groups: s.groups,
    accounts: s.accounts,
    categories: s.categories,
    txs: s.txs,
    recurring: s.recurring,
    currencies: s.currencies,
    tags: s.tags,
    budgets: s.budgets,
    bookmarks: s.bookmarks,
    memos: s.memos,
  ),
);

ReviewInputs inputs(
  LedgerView s, {
  SharedSnapshot shared = const SharedSnapshot(),
  LeftOutLegs legs = const LegsReady({}),
  GoalsSnapshot? goals = const GoalsSnapshot(loaded: true),
  ReviewNote? reviewed,
  BudgetRecords? budgetRecords = BudgetRecords.empty,
  ReviewSection<int> capturedWaiting = const SectionHidden(),
  LocalDate? asOf,
  ReviewInvestmentSource? investments,
  ReviewSection<SharedMonthReady> sharedMonth = const SectionHidden(),
}) {
  final load = sharedLoad(s, shared);
  final personal = personalWithEmptyOwners(s, load);
  return ReviewInputs(
    ledger: s,
    personal: personal,
    budgets: ReviewSources.budgetsFrom(ledger: s, personal: personal, records: budgetRecords),
    legs: legs,
    goals: goals,
    sharedMonth: sharedMonth,
    reviewed: reviewed,
    capturedWaiting: capturedWaiting,
    investments: investments,
    asOf: asOf ?? LocalDate(2026, 11, 16),
  );
}

MonthlyReview review(String month, ReviewInputs input) =>
    (MonthlyReviewEngine.build(YearMonth.parse(month), input) as ReviewBuilt).review;

T ready<T>(ReviewSection<T> section) => (section as SectionReady<T>).value;
