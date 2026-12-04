import 'package:flutter/material.dart' hide Flow;
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/sections.dart' show MonthSwitcher;
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/personal_report_state.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/shared_money_ui.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/domain/budgets.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// What shared money did in one period (0.6 F4 PLAN §6.5): what you paid for shared bills (the full amounts that
/// left your accounts), your share of them (your spending), and what others owe you at the end of the period.
class SharedBreakdown {
  const SharedBreakdown({required this.paid, required this.share, required this.owedToYou});
  final int paid, share, owedToYou;

  /// Bills made through shared-source accounts in [currency], with entry dates inside [period].
  static SharedBreakdown of(SourcesSnapshot s, LedgerView ledger, Period period, String currency) {
    final txs = {for (final t in ledger.txs) t.id: t};
    final accounts = {for (final a in ledger.accounts) a.id: a};
    var paid = 0, share = 0, owed = 0;
    for (final r in s.roles) {
      final t = txs[r.txId];
      if (t == null || !period.containsEpoch(t.date) || accounts[t.accountId]?.currency != currency) continue;
      if (r.role == EntryRole.paidTransfer) paid = addExact(paid, t.amount);
      if (r.role == EntryRole.ownShare) share = addExact(share, t.amount);
    }
    final end = period.endExclusive.epochDay;
    final upToEnd = s.copyWith(
      bills: [
        for (final b in s.bills)
          if (b.date < end) b,
      ],
    );
    for (final b in SourcesEngine.balances(upToEnd)) {
      if (b.currency == currency && b.amount > 0 && b.counterpartyId != null) owed = addExact(owed, b.amount);
    }
    return SharedBreakdown(paid: paid, share: share, owedToYou: owed);
  }
}

/// Personal spending (ORB-022): one sentence, the shared-money breakdown, then your spending and earnings for the
/// month, budgets and entries as rows. With the single shared model new bills already put only your share into
/// spending, so this agrees with Stats; older 0.3 records keep their own projection here (D4).
class PersonalSpendingScreen extends StatefulWidget {
  const PersonalSpendingScreen({super.key});
  @override
  State<PersonalSpendingScreen> createState() => _PersonalSpendingScreenState();
}

class _PersonalSpendingScreenState extends State<PersonalSpendingScreen> {
  static const route = 'personal-spending';
  OrbitRouteUiState? saved;
  late YearMonth month;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (saved != null) return;
    saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final text = saved!.read<String>('month');
    month = text == null ? YearMonth.from(LocalDate.today()) : YearMonth.parse(text);
  }

  void go(int delta) => setState(() {
    month = month.plusMonths(delta);
    saved!.write('month', month.toString());
  });

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final s = store.state;
    final personal = PersonalReportState.of(store.runtime);
    final sources = SourcesUiAdapter.of(store.runtime).state;
    // The shared-money breakdown follows the shared records when they are ready; the report never waits for them.
    return ValueListenableBuilder<SourcesLoadState>(
      valueListenable: sources,
      builder: (context, shared, _) => ValueListenableBuilder<PersonalReport>(
        valueListenable: personal.state,
        builder: (context, _, _) => sharedPage(
          route: route,
          title: 'Personal spending',
          body: ListView(
            key: const PageStorageKey(route),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.s, OrbitSpacing.gutter, 0),
                child: Text(
                  'What you spent yourself; money you lent or got back is not spending.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              Center(
                child: MonthSwitcher(label: month.toString(), onPrevious: () => go(-1), onNext: () => go(1)),
              ),
              ..._body(context, shared is SourcesUiReady ? shared : null, s, personal.forLedger(s)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context, SourcesUiReady? ready, LedgerView s, PersonalReport report) {
    switch (report) {
      case PersonalLoading():
        return [const LoadingState(label: 'Loading personal spending…', compact: true, spinner: false)];
      case PersonalUnavailable(:final message):
        return [ErrorState(message: message, compact: true)];
      case PersonalReady(:final entries, :final currency):
        final range = monthPeriod(month, s.settings);
        final inMonth = [
          for (final e in entries)
            if (range.containsEpoch(e.date)) e,
        ];
        Flow? sum(Iterable<PersonalReportEntry> rows) {
          try {
            return SharedReports.sums(rows);
          } catch (_) {
            return null;
          }
        }

        SharedBreakdown? shared;
        try {
          shared = ready == null ? null : SharedBreakdown.of(ready.snapshot, s, range, currency);
        } catch (_) {
          shared = null;
        }
        final summary = sum(inMonth);
        final visible = [
          for (final e in inMonth)
            if (e.flow.income != 0 || e.flow.expense != 0) e,
        ];
        Widget amount(int m, {MoneyTextTone tone = MoneyTextTone.neutral}) =>
            sharedMoney(context, m, currency, tone: tone);
        final nav = OrbitShell.of(context).nav;
        return [
          if (shared != null)
            OrbitSection(
              title: 'Shared money',
              children: [
                OrbitListRow(headline: 'You paid for shared bills', trailing: amount(shared.paid)),
                OrbitListRow(headline: 'Your share', trailing: amount(shared.share)),
                OrbitListRow(headline: 'Owed to you now', trailing: amount(shared.owedToYou)),
              ],
            ),
          OrbitSection(
            children: [
              if (summary == null)
                const OrbitListRow(headline: 'The total exceeds the supported range.')
              else ...[
                OrbitListRow(
                  headline: 'Personal spending',
                  trailing: amount(summary.expense, tone: MoneyTextTone.expense),
                ),
                OrbitListRow(
                  headline: 'Earnings',
                  trailing: amount(summary.income, tone: MoneyTextTone.income),
                ),
              ],
            ],
          ),
          if (s.budgets.isNotEmpty)
            OrbitSection(
              title: 'Budgets',
              children: [
                for (final b in s.budgets)
                  () {
                    final used = sum(
                      inMonth.where(
                        (e) =>
                            b.categoryId == null ||
                            e.categoryId == b.categoryId ||
                            s.topCategory(e.categoryId)?.id == b.categoryId,
                      ),
                    )?.expense;
                    final symbol = currencySymbolOf(context, currency) ?? '$currency ';
                    final target = '$symbol${sharedNumbers(context, currency).formatMinor(b.amountFor(month))}';
                    return OrbitListRow(
                      headline: b.categoryId == null ? 'Total budget' : s.categoryLabel(b.categoryId),
                      supporting: 'of ${AmountPrivacy.of(context).show(target)}',
                      trailing: used == null ? const Text('Unavailable') : amount(used),
                    );
                  }(),
              ],
            ),
          if (visible.isEmpty)
            EmptyState(
              title: 'No personal spending or earnings in this period.',
              compact: true,
              actionLabel: 'Record expense',
              onAction: () => nav.newTx<void>(
                type: 'expense',
                preset: range.contains(LocalDate.today()) ? null : 'day:${range.start.epochDay}',
              ),
            )
          else
            OrbitSection(
              title: 'Entries',
              children: [
                for (final e in visible)
                  OrbitListRow(
                    headline: e.label,
                    supporting: s.categoryLabel(e.categoryId),
                    trailing: e.flow.expense != 0
                        ? amount(e.flow.expense, tone: MoneyTextTone.expense)
                        : amount(e.flow.income, tone: MoneyTextTone.income),
                    onTap: () {
                      if (e.itemId != null) {
                        nav.push<void>('people?item=${Uri.encodeQueryComponent(e.itemId!)}');
                      } else if (e.sourceTxId != null) {
                        nav.openTx<void>(e.sourceTxId!);
                      }
                    },
                  ),
              ],
            ),
        ];
    }
  }
}
