import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/investments.dart' show InvestmentPnlReady;
import 'package:orbit/features/paper/paper.dart' show PaperPeriodItem;
import 'package:orbit/features/shared_money/shared_money.dart' show SharedMonthLine;
import 'package:orbit/shared/ledger/domain/periods.dart';

/// The monthly review as plain data (PLAN.md section 6). Every amount is in minor units of [MonthlyReview.currency]
/// and carries the ids of the report lines behind it, so the screen can open them.

/// One section's state: shown, unavailable with a plain reason, or not shown at all.
sealed class ReviewSection<T> {
  const ReviewSection();
}

class SectionReady<T> extends ReviewSection<T> {
  const SectionReady(this.value);
  final T value;
}

class SectionUnavailable<T> extends ReviewSection<T> {
  const SectionUnavailable(this.reason);
  final String reason;
}

class SectionHidden<T> extends ReviewSection<T> {
  const SectionHidden();
}

/// A line the screen can open: [txId] for a ledger entry, [itemId] for a shared item paid by someone else.
class ReviewLine {
  const ReviewLine({
    required this.id,
    required this.date,
    required this.label,
    required this.categoryId,
    required this.income,
    required this.expense,
    this.txId,
    this.itemId,
    this.createdAt,
  });
  final String id, label;
  final int date, income, expense;
  final String? categoryId, txId, itemId;

  /// When the entry was saved; null for lines with no ledger entry (friend-paid shares).
  final int? createdAt;
}

/// An amount and the lines that make it up.
class ReviewAmount {
  const ReviewAmount(this.minor, this.lines);
  static const zero = ReviewAmount(0, []);
  final int minor;
  final List<ReviewLine> lines;
}

class ReviewSummary {
  const ReviewSummary({
    required this.income,
    required this.spending,
    required this.leftOver,
    required this.leftOverPercent,
    required this.previousSpending,
    required this.averageSpending,
    required this.lastYearSpending,
    required this.netIncludingInvestments,
    this.previousLines = const [],
    this.averageLines = const [],
    this.lastYearLines = const [],
    this.netLines = const [],
  });
  final ReviewAmount income, spending;
  final int leftOver;

  /// Left over as a whole percentage of income; null without income.
  final int? leftOverPercent;

  /// Spending in the previous month (D5).
  final int previousSpending;

  /// Average spending over the three months before this one; null when none of them has entries.
  final int? averageSpending;

  /// Same month last year, only when that month has entries.
  final int? lastYearSpending;

  /// Left over + left-out income − left-out expense (D2-A); null when nothing was left out.
  final int? netIncludingInvestments;

  /// Source entries for comparison and combined-net drill-downs; no UI arithmetic is needed.
  final List<ReviewLine> previousLines, averageLines, lastYearLines, netLines;
}

/// One spending category (top level) across this and the previous month.
class CategoryRow {
  const CategoryRow({
    required this.key,
    required this.label,
    required this.current,
    required this.previous,
    required this.lines,
    this.previousLines = const [],
  });

  /// Top category id, or '' for entries without a category.
  final String key, label;
  final int current, previous;
  final List<ReviewLine> lines;
  final List<ReviewLine> previousLines;
  int get change => current - previous;
}

class PayeeRow {
  const PayeeRow({
    required this.key,
    required this.label,
    required this.current,
    required this.previous,
    required this.lines,
    this.previousLines = const [],
  });
  final String key, label;
  final int current, previous;
  final List<ReviewLine> lines;
  final List<ReviewLine> previousLines;
  int get change => current - previous;
}

enum ChangeKind { up, down, added, gone }

/// One "What changed" item (D7). The screen and the Home card render it; amounts are never baked into text.
class ChangeLine {
  const ChangeLine({
    required this.categoryKey,
    required this.label,
    required this.kind,
    required this.current,
    required this.previous,
    this.percent,
    this.payee,
    this.payeeCount = 0,
    this.payeeAmount = 0,
    this.lines = const [],
  });
  final String categoryKey, label;
  final ChangeKind kind;
  final int current, previous;

  /// Whole-number change against the previous month; null for [ChangeKind.added] / [ChangeKind.gone].
  final int? percent;

  /// The payee that explains at least half of the change, with its entry count and amount this month.
  final String? payee;
  final int payeeCount, payeeAmount;
  final List<ReviewLine> lines;
  int get change => current - previous;
}

class BudgetRow {
  const BudgetRow({
    required this.id,
    required this.label,
    required this.limit,
    required this.used,
    required this.lines,
  });
  final String id, label;
  final int limit, used;
  final List<ReviewLine> lines;
  int get left => limit - used;
  bool get over => used > limit;
}

/// One goal in the month, exactly as F6's `GoalSummaries.period` gives it (PLAN 5.7). F4 adds nothing.
class GoalRow {
  const GoalRow({
    required this.goalId,
    required this.name,
    required this.currency,
    required this.target,
    required this.through,
    required this.setAside,
    required this.used,
    required this.refunded,
    required this.released,
    required this.rereserved,
    this.reservedNow,
    this.progressNote,
  });
  final String goalId, name, currency;
  final int target;

  /// The last day the figures cover: the month's last day, or today for the current month.
  final LocalDate through;

  /// F6's period totals: set aside (contributed), used (paid from goal), refunded, released, re-reserved.
  final int setAside, used, refunded, released, rereserved;

  /// F6's current reserved amount, only when the period ends today; otherwise F6's reason in [progressNote].
  final int? reservedNow;
  final String? progressNote;
}

/// The investment kinds left out of income and spending (R1 ruling 19), as F8's helper names them.
enum LeftOutKind { gain, loss, charges, writeOff, ipoAdjustment, trading }

class InvestmentsSummary {
  const InvestmentsSummary({
    required this.byKind,
    this.pnl = const SectionHidden(),
    this.pnlLines = const [],
    this.chargeLines = const [],
    this.writeOffs,
    this.ipoAdjustments,
  });

  /// Every left-out line in this month by kind (F8's / F2's lists, R1 ruling 19). The screen reads profit/loss
  /// and charges from [pnl] only, never from these kinds.
  final Map<LeftOutKind, ReviewAmount> byKind;

  /// F8's `InvestmentPnl.summary` for the month, exactly as F8 gives it (ruling 31): booked profit/loss and
  /// linked booked charges, with F8's nulls kept. F4 does no profit/loss or charge arithmetic of its own.
  /// Hidden when no investment source is passed (Home card); unavailable with F8's or the read's reason.
  final ReviewSection<InvestmentPnlReady> pnl;

  /// The month's left-out lines that are F8's sale result entries (`pnlEntryIds`), for the drill-down.
  final List<ReviewLine> pnlLines;

  /// The month's left-out lines that are F8's booked charge entries, for the drill-down.
  final List<ReviewLine> chargeLines;

  /// Write-offs and the IPO Difference, never merged (F8: distinct figures, distinct entry lists). Amounts are
  /// costs (positive = money lost). From F8's `writeOffPaise` / `ipoDifferencePaise` and their entry lists when
  /// [pnl] is ready; otherwise from the left-out list's own kinds. Null when the month has none.
  final ReviewAmount? writeOffs, ipoAdjustments;
}

enum AttentionKind { noCategory, personalUnavailable, investmentsUnavailable, sharedReview, capturedWaiting }

class AttentionItem {
  const AttentionItem(this.kind, this.message, {this.count = 0, this.amount, this.lines = const []});
  final AttentionKind kind;
  final String message;
  final int count;
  final int? amount;
  final List<ReviewLine> lines;
}

/// Entries dated in the month that were saved after it ended.
class LateEntries {
  const LateEntries(this.lines, this.income, this.expense);
  final List<ReviewLine> lines;
  final int income, expense;
}

/// "Changes since you last looked" (D3-B), from the fingerprint saved by "Mark as reviewed".
sealed class SinceReviewed {
  const SinceReviewed();
}

class NotReviewed extends SinceReviewed {
  const NotReviewed();
}

class UnchangedSinceReview extends SinceReviewed {
  const UnchangedSinceReview(this.reviewedAt);
  final int reviewedAt;
}

class ChangedSinceReview extends SinceReviewed {
  const ChangedSinceReview(this.reviewedAt, this.changes);
  final int reviewedAt;
  final List<FingerprintChange> changes;
}

/// The month boundaries moved (month-start-day setting changed), so totals cannot be compared line by line.
class BoundariesChanged extends SinceReviewed {
  const BoundariesChanged(this.reviewedAt);
  final int reviewedAt;
}

enum FingerprintField { income, spending, category, entryCount }

class FingerprintChange {
  const FingerprintChange(this.field, this.before, this.after, {this.label});
  final FingerprintField field;
  final int before, after;

  /// Category label for [FingerprintField.category].
  final String? label;
}

class MonthlyReview {
  const MonthlyReview({
    required this.month,
    required this.period,
    required this.currency,
    required this.summary,
    required this.changes,
    required this.categories,
    required this.payees,
    required this.budgets,
    required this.goals,
    required this.shared,
    required this.investments,
    required this.attention,
    required this.late,
    required this.sinceReviewed,
    this.practice = const SectionHidden(),
    this.capturedWaiting = const SectionHidden(),
  });
  final YearMonth month;
  final Period period;
  final String currency;
  final ReviewSection<ReviewSummary> summary;
  final ReviewSection<List<ChangeLine>> changes;
  final ReviewSection<List<CategoryRow>> categories;
  final ReviewSection<List<PayeeRow>> payees;
  final ReviewSection<List<BudgetRow>> budgets;
  final ReviewSection<List<GoalRow>> goals;

  /// F5's shared money for the month, one line per app and currency (new, settled, open at month end), exactly
  /// as `SharedMonthReport` gives it. Hidden when no month report is passed (Home card).
  final ReviewSection<List<SharedMonthLine>> shared;
  final ReviewSection<InvestmentsSummary> investments;
  final List<AttentionItem> attention;
  final ReviewSection<int> capturedWaiting;
  final ReviewSection<LateEntries> late;
  final SinceReviewed sinceReviewed;

  /// Practice (paper) trading, exactly as F2's `PaperSummary.forPeriod` gives it: virtual money, never in any
  /// total above. Hidden when no practice data is given or no portfolio existed by the month end.
  final ReviewSection<List<PaperPeriodItem>> practice;
}
