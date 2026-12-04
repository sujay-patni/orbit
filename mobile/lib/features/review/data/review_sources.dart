import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/budgets.dart' show BudgetEngine, BudgetInputs, BudgetRecords;
import 'package:orbit/features/goals/goals.dart' show GoalsSnapshot;
import 'package:orbit/features/investments/investments.dart' show InvestmentLegRole, InvestmentLegs;
import 'package:orbit/features/paper/paper.dart' show PaperState;
import 'package:orbit/features/review/data/review_investment_model.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/review/domain/review_note.dart';
import 'package:orbit/features/shared_money/shared_money.dart'
    show PersonalLoading, PersonalReady, PersonalReport, PersonalUnavailable, SharedMonthReady;
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Everything the engine reads, already loaded. This is the only file that changes when another feature's
/// richer summary replaces a fallback (PLAN.md 5.7).
class ReviewInputs {
  const ReviewInputs({
    required this.ledger,
    required this.personal,
    required this.legs,
    required this.goals,
    required this.budgets,
    required this.asOf,
    this.paper,
    this.investments,
    this.reviewed,
    this.capturedWaiting = const SectionHidden(),
    this.sharedMonth = const SectionHidden(),
  });

  final LedgerView ledger;

  /// F5's canonical "my share" report (`PersonalReportState`): the one definition of income and spending
  /// (R1 ruling 4), and the source of the left-out investment and trading entries.
  final PersonalReport personal;

  /// The entries left out of income and spending (R1 ruling 19).
  final LeftOutLegs legs;

  /// Goals and their reserve / release history; null while loading.
  final GoalsSnapshot? goals;

  /// F5's `SharedMonthReport` for the month being built (through F4's ReviewSharedModel); hidden when not passed.
  final ReviewSection<SharedMonthReady> sharedMonth;

  /// Today, for F6's goal period summary (it covers only days up to its snapshot day). The engine reads no clock.
  final LocalDate asOf;

  /// F2's practice portfolios; null hides the Practice section (the Home card passes none).
  final PaperState? paper;

  /// F4's read of F8's investment records with the ledger, for F8's period summary; null hides the
  /// profit/loss and charges part of the Investments section (the Home card passes none).
  final ReviewInvestmentSource? investments;

  /// F3's budget summaries (PLAN 5.7): F4 keeps no budget formula.
  final ReviewBudgets budgets;

  /// The saved "reviewed" row for the month being built, if any.
  final ReviewNote? reviewed;

  /// F1's open-item count; loading/error is independent of financial totals.
  final ReviewSection<int> capturedWaiting;
}

/// F8's `InvestmentLegs.outOfIncomeAndSpending` plus F2's `TradingRecords.ownedTxIds`, by entry id.
sealed class LeftOutLegs {
  const LeftOutLegs();
}

class LegsLoading extends LeftOutLegs {
  const LegsLoading();
}

class LegsReady extends LeftOutLegs {
  const LegsReady(this.byTxId);
  final Map<String, LeftOutKind> byTxId;
}

class LegsUnavailable extends LeftOutLegs {
  const LegsUnavailable(this.reason);
  final String reason;
}

/// F3's budget engine for the review's inputs, or why it cannot be built.
sealed class ReviewBudgets {
  const ReviewBudgets();
}

class BudgetsLoading extends ReviewBudgets {
  const BudgetsLoading();
}

class BudgetsReady extends ReviewBudgets {
  const BudgetsReady(this.engine);
  final BudgetEngine engine;
}

class BudgetsUnavailable extends ReviewBudgets {
  const BudgetsUnavailable(this.reason);
  final String reason;
}

abstract final class ReviewSources {
  /// F3's engine over the same report and ledger as the rest of the review, assembled as F3's budget
  /// screens assemble it (`budgetDataFrom`): plans and marks from `budget_records`, exclusions from F5.
  static ReviewBudgets budgetsFrom({
    required LedgerView ledger,
    required PersonalReport personal,
    required BudgetRecords? records,
    Object? recordsError,
  }) {
    if (recordsError != null) return const BudgetsUnavailable('Budget settings could not be read.');
    if (records == null || personal is PersonalLoading) return const BudgetsLoading();
    if (personal is! PersonalReady) return BudgetsUnavailable((personal as PersonalUnavailable).message);
    return BudgetsReady(
      BudgetEngine(
        BudgetInputs(
          view: ledger,
          personal: personal,
          plans: records.plans,
          marks: records.marks,
          excludedTxIds: personal.excludedTxIds,
        ),
      ),
    );
  }

  /// The inclusion decision belongs entirely to F8's saved-link index, carried in F5's report. F4 only
  /// labels the entries it excludes. IPO P/L uses the saved entry type to distinguish a gain from a loss.
  /// Consume canonical owner facts from the same transaction as personal spending, including trading.
  static LeftOutLegs legsFromPersonal(PersonalReport report, {required LedgerView ledger}) {
    if (report is PersonalLoading) return const LegsLoading();
    if (report is! PersonalReady || report.investmentLegs == null) {
      return const LegsUnavailable('Owner records are unavailable for this report.');
    }
    final investments = _investmentKinds(report.investmentLegs!, ledger);
    if (investments is! LegsReady) return investments;
    return LegsReady(
      Map.unmodifiable({...investments.byTxId, for (final id in report.tradingTxIds) id: LeftOutKind.trading}),
    );
  }

  static LeftOutLegs _investmentKinds(InvestmentLegs legs, LedgerView ledger) {
    final txs = {for (final tx in ledger.txs) tx.id: tx};
    final kinds = <String, LeftOutKind>{};
    for (final id in legs.outOfIncomeAndSpending) {
      final candidates = <LeftOutKind?>{
        for (final owner in legs.ownersOf(id))
          if (InvestmentLegs.outOfIncomeAndSpendingRoles.contains(owner.role))
            switch (owner.role) {
              InvestmentLegRole.realisedGain => LeftOutKind.gain,
              InvestmentLegRole.realisedLoss => LeftOutKind.loss,
              InvestmentLegRole.buyCharges || InvestmentLegRole.sellCharges => LeftOutKind.charges,
              InvestmentLegRole.writeOff => LeftOutKind.writeOff,
              InvestmentLegRole.ipoAdjustment => LeftOutKind.ipoAdjustment,
              InvestmentLegRole.ipoProfitOrLoss => switch (txs[id]?.type) {
                TxType.income => LeftOutKind.gain,
                TxType.expense => LeftOutKind.loss,
                _ => null,
              },
              _ => null,
            },
      };
      if (candidates.length != 1 || candidates.single == null) {
        return const LegsUnavailable('Investment entries need review before this month can be shown.');
      }
      kinds[id] = candidates.single!;
    }
    return LegsReady(Map.unmodifiable(kinds));
  }
}
