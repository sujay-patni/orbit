import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/personal_report_inputs.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Explicit empty owner snapshots for the frozen 0.4 fixtures; production never infers empty owners.
PersonalReport personalWithEmptyOwners(LedgerView view, SharedLoadState shared) {
  final ledger = OrbitData(
    groups: view.groups,
    accounts: view.accounts,
    categories: view.categories,
    txs: view.txs,
    recurring: view.recurring,
    currencies: view.currencies,
    tags: view.tags,
    budgets: view.budgets,
    bookmarks: view.bookmarks,
    memos: view.memos,
  );
  final generation = shared is SharedReady ? shared.generation : 0;
  return SharedReports.personal(
    view,
    shared,
    sources: SourcesReady(SourcesSnapshot.empty, ledger, generation),
    legs: PersonalInvestmentsReady(const InvestmentSnapshot(), ledger, generation),
    trading: TradingOwnedReady(TradingSnapshot.empty, ledger, generation),
  );
}
