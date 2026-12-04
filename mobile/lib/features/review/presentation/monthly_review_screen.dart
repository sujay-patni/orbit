import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/amount_text.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/sections.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/india_market.dart';
import 'package:orbit/features/budgets/budgets.dart' show BudgetRecords, BudgetStore;
import 'package:orbit/features/goals/goals.dart' show GoalsRepository;
import 'package:orbit/features/paper/paper.dart' show PaperPeriodDamaged, PaperPeriodRow, PaperRepository;
import 'package:orbit/features/review/data/monthly_review_engine.dart';
import 'package:orbit/features/review/data/review_capture_model.dart';
import 'package:orbit/features/review/data/review_investment_model.dart';
import 'package:orbit/features/review/data/review_repository.dart';
import 'package:orbit/features/review/data/review_shared_model.dart';
import 'package:orbit/features/review/data/review_sources.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/review/domain/review_explainer.dart';
import 'package:orbit/features/review/domain/review_note.dart';
import 'package:orbit/features/shared_money/shared_money.dart' show PersonalReportState, peopleSourceLabel;
import 'package:orbit/features/transactions/transactions.dart' show EntryListArgs;
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// In-app review using existing components until F9's verified screen foundations arrive.
class MonthlyReviewScreen extends StatefulWidget {
  const MonthlyReviewScreen({super.key, this.initialMonth});
  final YearMonth? initialMonth;
  @override
  State<MonthlyReviewScreen> createState() => _MonthlyReviewScreenState();
}

class _MonthlyReviewScreenState extends State<MonthlyReviewScreen> {
  OrbitRouteUiState? saved;
  late YearMonth month;
  late ReviewSharedModel sharedMonth;
  late PersonalReportState personal;
  late GoalsRepository goals;
  late PaperRepository paper;
  late ReviewRepository notes;
  late ReviewCaptureModel captures;
  late ReviewInvestmentModel investments;
  StreamSubscription<BudgetRecords>? budgetSub;
  BudgetRecords? budgetRecords;
  Object? budgetError;
  late Listenable sources;
  bool marking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (saved != null) return;
    final store = LedgerScope.of(context);
    saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final text = saved!.read<String>('month');
    month = text == null
        ? widget.initialMonth ?? MonthlyReviewEngine.defaultMonth(LocalDate.today(), store.state)
        : YearMonth.parse(text);
    personal = PersonalReportState.of(store.runtime);
    goals = GoalsRepository.of(store.runtime);
    paper = PaperRepository.of(store.runtime);
    notes = ReviewRepository.of(store.runtime);
    captures = ReviewCaptureModel(store.runtime, month);
    sharedMonth = ReviewSharedModel(store.runtime, month);
    investments = ReviewInvestmentModel(store.runtime);
    sources = Listenable.merge([
      personal.state,
      sharedMonth.state,
      goals.state,
      notes.state,
      captures.state,
      paper.state,
      investments.state,
    ]);
    budgetSub = BudgetStore.observe(store.runtime.db).listen(
      (r) => setState(() {
        budgetRecords = r;
        budgetError = null;
      }),
      onError: (Object e) => setState(() => budgetError = e),
    );
  }

  @override
  void dispose() {
    unawaited(budgetSub?.cancel());
    unawaited(captures.dispose());
    unawaited(sharedMonth.dispose());
    unawaited(investments.dispose());
    super.dispose();
  }

  void go(int delta) => setState(() {
    month = month.plusMonths(delta);
    saved!.write('month', month.toString());
    captures.selectMonth(month);
    sharedMonth.selectMonth(month);
  });

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final ledger = store.state;
    return ListenableBuilder(
      listenable: sources,
      builder: (context, _) {
        final noteState = notes.state.value;
        final report = personal.forLedger(ledger);
        final input = ReviewInputs(
          ledger: ledger,
          personal: report,
          legs: ReviewSources.legsFromPersonal(report, ledger: ledger),
          goals: goals.state.value,
          budgets: ReviewSources.budgetsFrom(
            ledger: ledger,
            personal: report,
            records: budgetRecords,
            recordsError: budgetError,
          ),
          asOf: LocalDate.today(),
          paper: paper.state.value,
          investments: investments.current,
          capturedWaiting: captures.forPeriod(monthPeriod(month, ledger.settings)),
          sharedMonth: sharedMonth.forPeriod(monthPeriod(month, ledger.settings)),
          reviewed: noteState.loaded ? noteState.notes[month.toString()] : null,
        );
        final result = MonthlyReviewEngine.build(month, input);
        return PageFrame(
          route: 'monthly-review',
          child: Column(
            children: [
              const OrbitTopBar(title: 'Monthly review', back: true),
              Expanded(
                child: ListView(
                  key: const PageStorageKey('review.monthly'),
                  padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.s),
                  children: [
                    Center(
                      child: MonthSwitcher(
                        label: month.toString(),
                        onPrevious: month.year == 1 && month.month == 1 ? null : () => go(-1),
                        onNext: month.year == 9999 && month.month == 12 ? null : () => go(1),
                      ),
                    ),
                    caption('Your share · repayments and transfers excluded · investment results shown separately'),
                    if (result is ReviewLoading)
                      caption('Loading monthly review…')
                    else
                      ..._review((result as ReviewBuilt).review, ledger, noteState),
                    _notes(noteState),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Practice amounts are virtual rupees (paise), masked like every other amount.
  String practice(int paise) => shown(paise, IndiaMarket.currency); // paper trading follows Indian markets
  String shown(int amount, String currency) => AmountPrivacy.of(context).show(money(amount, currency));
  Widget caption(String text) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.l, vertical: OrbitSpacing.xs),
    child: Text(text, style: OrbitText.dim(context, OrbitText.caption)),
  );
  Widget body(String text) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.l, vertical: OrbitSpacing.xs),
    child: Text(text, style: OrbitText.on(context, OrbitText.row)),
  );
  Widget empty(String text) => EmptyState(title: text, compact: true);

  /// Colour by sign, but plain while amounts are hidden: a colour must not reveal what the mask hides.
  OrbitTone toneOf(int value) => AmountPrivacy.of(context).hidden ? OrbitTone.neutral : OrbitTone.bySign(value);

  static const _loadingReasons = {
    MonthlyReviewEngine.loadingMessage,
    ReviewInvestmentModel.loading,
    ReviewSharedModel.loading,
    ReviewCaptureModel.loading,
  };

  /// Loading is a caption that names what is loading, not F9's compact LoadingState: that spinner has no text and
  /// never settles, and several sections here load independently.
  Widget unavailable(String reason, {VoidCallback? onRetry}) =>
      _loadingReasons.contains(reason) ? caption(reason) : ErrorState(message: reason, compact: true, onRetry: onRetry);

  /// One review section in F9's [SectionCard]: hidden, loading / unavailable (with its reason), or its rows.
  List<Widget> section<T>(String title, ReviewSection<T> state, List<Widget> Function(T) rows) => switch (state) {
    SectionHidden<T>() => [],
    SectionUnavailable<T>(:final reason) => [SectionCard(title: title, child: unavailable(reason))],
    SectionReady<T>(:final value) => [card(title, rows(value))],
  };
  Widget card(String title, List<Widget> rows) => SectionCard(
    title: title,
    child: Padding(
      padding: const EdgeInsets.only(bottom: OrbitSpacing.s),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
    ),
  );

  /// A number with the entries behind it. Opens F9's shared entry list when every line is a whole saved entry;
  /// otherwise (your share of a shared bill, a friend-paid line) a sheet lists the lines with the amounts the
  /// total is made of, so the list never disagrees with the number.
  Widget entries(
    String label,
    String amount,
    List<ReviewLine> lines,
    String currency, {
    String? note,
    OrbitTone tone = OrbitTone.neutral,
  }) => LabelAmountRow(
    label: label,
    amount: amount,
    note: note,
    tone: tone,
    onTap: lines.isEmpty ? null : () => openLines(label, lines, currency),
  );

  void openLines(String title, List<ReviewLine> lines, String currency) {
    final txs = LedgerScope.read(context).state.txs;
    final byId = {for (final t in txs) t.id: t};
    final whole = lines.every(
      (l) =>
          l.itemId == null &&
          l.txId != null &&
          byId[l.txId]?.amount == (l.income != 0 ? l.income : l.expense) &&
          (l.income == 0 || l.expense == 0),
    );
    if (whole) {
      OrbitShell.of(context).nav.push<void>(
        'entries',
        arguments: EntryListArgs(title: title, ids: lines.map((l) => l.txId!)),
      );
      return;
    }
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.8),
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.all(OrbitSpacing.l),
                  child: Text(title, style: OrbitText.on(context, OrbitText.section)),
                ),
                for (final line in lines)
                  ListTile(
                    title: Text(line.label.trim().isEmpty ? 'No title' : line.label),
                    subtitle: Text(
                      '${LocalDate.fromEpochMs(line.date)} · '
                      '${line.expense != 0 ? 'Spending ${shown(line.expense, currency)}' : ''}'
                      '${line.expense != 0 && line.income != 0 ? ' · ' : ''}'
                      '${line.income != 0 ? 'Income ${shown(line.income, currency)}' : ''}',
                    ),
                    onTap: () {
                      Navigator.of(sheet).pop();
                      final nav = OrbitShell.of(context).nav;
                      if (line.itemId != null) {
                        nav.push<void>('people?item=${Uri.encodeQueryComponent(line.itemId!)}');
                      } else if (line.txId != null) {
                        nav.openTx<void>(line.txId!);
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// F8's period summary only (PLAN section 3, rulings 19 and 31): F8's unknowns stay unknown, nothing is inferred.
  /// F8 reports in INR. No holding-term or tax wording (tax is off).
  List<Widget> _pnl(InvestmentsSummary s, String currency) {
    String inr(int paise) => shown(paise, IndiaMarket.currency);
    return switch (s.pnl) {
      SectionHidden() => [],
      SectionUnavailable(:final reason) => [
        ErrorState(message: 'Profit / loss and charges unavailable: $reason', compact: true),
      ],
      SectionReady(value: final p) => [
        if (p.sales.isEmpty)
          body('No investment sales booked this month.')
        else if (p.recordedGrossPaise case final gross?)
          entries('Booked profit / loss on sales', inr(gross), s.pnlLines, currency, tone: toneOf(gross))
        else
          body(
            'Booked profit / loss: unavailable, ${p.missingRecordedSaleCount} of ${p.sales.length} '
            '${p.sales.length == 1 ? 'sale has' : 'sales have'} no recorded result',
          ),
        entries(
          'Charges booked this month',
          inr(p.chargesBookedPaise),
          s.chargeLines,
          currency,
          note:
              'Buying ${inr(p.buyChargesBookedPaise)} · selling ${inr(p.sellChargesBookedPaise)} · '
              'only charges entered with an investment',
        ),
        // D9-A second number: for comparison only, never subtracted from or added to any line here.
        if (p.sales.isNotEmpty)
          LabelAmountRow(
            label: 'Charges that belong to the sales this month',
            amount: inr(p.saleAllocatedChargesPaise),
            note:
                'Buying ${inr(p.saleAllocatedBuyChargesPaise)} · selling ${inr(p.saleAllocatedSellChargesPaise)} · '
                'may include charges paid in earlier months; not added to any total',
          ),
        if (p.sales.isNotEmpty)
          switch (p.periodLedgerNetPaise) {
            final net? => LabelAmountRow(label: 'After these charges', amount: inr(net), tone: toneOf(net)),
            null => body('After these charges: unavailable until every sale has a recorded result'),
          },
      ],
    };
  }

  List<Widget> _review(MonthlyReview r, LedgerView ledger, ReviewNotesState noteState) {
    final currency = r.currency;
    String amount(int value) => shown(value, currency);
    final previousMonth = monthName(month.minusMonths(1));
    return [
      caption('${r.period.start} – ${r.period.endInclusive}'),
      ...section(
        'Summary',
        r.summary,
        (s) => [
          entries('Income', amount(s.income.minor), s.income.lines, currency),
          entries('Your spending', amount(s.spending.minor), s.spending.lines, currency),
          entries(
            'Left over',
            amount(s.leftOver),
            {...s.income.lines, ...s.spending.lines}.toList(),
            currency,
            tone: toneOf(s.leftOver),
            note: s.leftOverPercent == null
                ? null
                : 'Left over as a share of income: ${AmountPrivacy.of(context).show('${s.leftOverPercent}%')}',
          ),
          entries('Previous month spending', amount(s.previousSpending), s.previousLines, currency),
          if (s.averageSpending != null)
            entries(
              'Average spending in the prior three months with entries',
              amount(s.averageSpending!),
              s.averageLines,
              currency,
            ),
          if (s.lastYearSpending != null)
            entries('Same month last year', amount(s.lastYearSpending!), s.lastYearLines, currency),
          if (s.netIncludingInvestments != null)
            entries(
              'Net including investments',
              amount(s.netIncludingInvestments!),
              s.netLines,
              currency,
              tone: toneOf(s.netIncludingInvestments!),
            ),
        ],
      ),
      ...section(
        'What changed',
        r.changes,
        (rows) => rows.isEmpty
            ? [empty('No large category changes.')]
            : [
                for (final row in rows) ...[
                  entries(
                    row.label,
                    amount(row.current),
                    row.lines,
                    currency,
                    note: AmountPrivacy.of(context).hidden
                        ? null
                        : ReviewExplainer.sentence(row, amount, previousMonth),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.l),
                    child: ChangeText(percent: row.percent?.toDouble(), against: previousMonth),
                  ),
                ],
              ],
      ),
      ...section(
        'By category',
        r.categories,
        (rows) => rows.isEmpty
            ? [
                EmptyState(
                  title: 'No spending in this period.',
                  compact: true,
                  actionLabel: 'Record expense',
                  onAction: () => OrbitShell.of(context).nav.newTx<void>(
                    type: 'expense',
                    preset: r.period.contains(LocalDate.today()) ? null : 'day:${r.period.start.epochDay}',
                  ),
                ),
              ]
            : [
                for (final row in rows) ...[
                  entries(row.label, amount(row.current), row.lines, currency, note: 'Change ${amount(row.change)}'),
                  entries('${row.label} · previous', amount(row.previous), row.previousLines, currency),
                ],
              ],
      ),
      ...section(
        'Top payees',
        r.payees,
        (rows) => rows.isEmpty
            ? [empty('No payees in this period.')]
            : [
                for (final row in rows) ...[
                  entries(row.label, amount(row.current), row.lines, currency, note: 'Change ${amount(row.change)}'),
                  entries('${row.label} · previous', amount(row.previous), row.previousLines, currency),
                ],
              ],
      ),
      ...section(
        'Budgets',
        r.budgets,
        (rows) => [
          caption('Each budget on its own period and basis, as on the Budgets screen.'),
          if (rows.isEmpty) empty('No budgets for this month.'),
          for (final row in rows)
            entries(
              row.label,
              '${amount(row.used)} of ${amount(row.limit)}',
              row.lines,
              currency,
              note: '${row.over ? 'Over' : 'Left'} ${amount(row.left.abs())}',
              tone: row.over && !AmountPrivacy.of(context).hidden ? OrbitTone.negative : OrbitTone.neutral,
            ),
        ],
      ),
      ...section(
        'Goals',
        r.goals,
        (rows) => rows.isEmpty
            ? [empty('No goals in this period.')]
            : [
                if (rows.first.through.isBefore(r.period.endInclusive))
                  caption('So far this month, up to ${rows.first.through}.'),
                for (final row in rows)
                  ListTile(
                    title: Text(row.name),
                    subtitle: Text(
                      'Set aside ${shown(row.setAside, row.currency)} · used ${shown(row.used, row.currency)}'
                      ' · released ${shown(row.released, row.currency)}'
                      '${row.refunded != 0 ? ' · refunded ${shown(row.refunded, row.currency)}' : ''}'
                      '${row.rereserved != 0 ? ' · set aside again ${shown(row.rereserved, row.currency)}' : ''}\n'
                      '${row.reservedNow != null ? 'Reserved now ${shown(row.reservedNow!, row.currency)} of ${shown(row.target, row.currency)}' : row.progressNote ?? ''}',
                    ),
                    onTap: () => OrbitShell.of(context).nav.push<void>('goals'),
                  ),
              ],
      ),
      ...section(
        'Shared money',
        r.shared,
        (lines) => lines.isEmpty
            ? [empty('No shared money this month.')]
            : [
                caption('Per app, as in People. Nothing is netted across apps.'),
                for (final line in lines)
                  ListTile(
                    title: Text('${peopleSourceLabel(line.app)} · ${line.currency}'),
                    subtitle: Text(
                      'New this month: to receive ${shown(line.newToReceive, line.currency)} · to pay ${shown(line.newToPay, line.currency)}\n'
                      'Settled this month: received ${shown(line.settledReceived, line.currency)} · paid ${shown(line.settledPaid, line.currency)}\n'
                      'Open at month end: to receive ${shown(line.openToReceive, line.currency)} · to pay ${shown(line.openToPay, line.currency)}',
                    ),
                    onTap: () => OrbitShell.of(context).nav.push<void>('people'),
                  ),
              ],
      ),
      ...section(
        'Investments · real money',
        r.investments,
        (s) => [
          ..._pnl(s, currency),
          if (s.writeOffs case final writeOff?) entries('Write-offs', amount(writeOff.minor), writeOff.lines, currency),
          if (s.ipoAdjustments case final ipo?) entries('IPO adjustments', amount(ipo.minor), ipo.lines, currency),
          if (s.byKind[LeftOutKind.trading] case final trading?)
            entries('Trading result', amount(trading.minor), trading.lines, currency, tone: toneOf(trading.minor)),
        ],
      ),
      ...section(
        'Practice · not real money',
        r.practice,
        (items) => [
          caption('Virtual money from practice portfolios. Never counted in income, spending or investments.'),
          for (final item in items)
            switch (item) {
              PaperPeriodDamaged(:final name, :final message) => ListTile(title: Text(name), subtitle: Text(message)),
              PaperPeriodRow() => ListTile(
                title: Text(item.name),
                subtitle: Text(
                  'Closed this month: net ${practice(item.netRealisedPaise)} (charges ${practice(item.realisedChargesPaise)})'
                  ' · ${item.tradeCount} ${item.tradeCount == 1 ? 'order' : 'orders'}, charges ${practice(item.chargesPaise)}\n'
                  '${item.unrealisedPaise == null
                      ? 'Open positions: unavailable, a price is missing'
                      : item.pricesAt == null
                      ? 'No open positions'
                      : 'Open positions: ${practice(item.unrealisedPaise!)} at typed prices'}'
                  ' · virtual cash ${practice(item.cashPaise)}',
                ),
              ),
            },
        ],
      ),
      card('Needs attention', [
        if (r.attention.isEmpty && (r.capturedWaiting is SectionHidden<int> || r.capturedWaiting is SectionReady<int>))
          empty('No issues found for this review.'),
        if (r.capturedWaiting case SectionUnavailable<int>(:final reason))
          reason == ReviewCaptureModel.unavailable
              ? ErrorState(
                  message: reason,
                  compact: true,
                  onRetry: captures.refresh,
                  retryLabel: 'Retry captured payments',
                )
              : unavailable(reason),
        for (final item in r.attention)
          if (item.kind == AttentionKind.capturedWaiting)
            ListTile(title: Text(item.message), onTap: () => OrbitShell.of(context).nav.push<void>('capture'))
          else if (item.kind == AttentionKind.sharedReview)
            ListTile(title: Text(item.message), onTap: () => OrbitShell.of(context).nav.push<void>('people/review'))
          else
            entries(item.message, item.amount == null ? '' : amount(item.amount!), item.lines, currency),
      ]),
      ...section(
        'Added after the month ended',
        r.late,
        (late) => [
          entries(
            '${late.lines.length} late ${late.lines.length == 1 ? 'entry' : 'entries'}',
            amount(late.expense),
            late.lines,
            currency,
            note: 'Income ${amount(late.income)} · spending ${amount(late.expense)}',
          ),
          caption('Imported entries may carry their original last-changed time or the import time.'),
        ],
      ),
      if (noteState.loaded)
        card('Since you reviewed', [
          if (r.summary is! SectionReady<ReviewSummary> && noteState.notes[month.toString()]?.reviewedAt != null)
            body('Current totals are unavailable; changes since review cannot be compared.')
          else
            ..._since(r.sinceReviewed, currency),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.l, vertical: OrbitSpacing.s),
            child: FilledButton(
              onPressed: marking || MonthlyReviewEngine.fingerprint(r, ledger) == null ? null : () => mark(r, ledger),
              child: Text(marking ? 'Saving…' : 'Mark as reviewed'),
            ),
          ),
        ]),
    ];
  }

  List<Widget> _since(SinceReviewed since, String currency) => switch (since) {
    NotReviewed() => [body('You have not marked this month as reviewed.')],
    BoundariesChanged() => [
      body('Month boundaries changed since you reviewed. Mark again to remember the new period.'),
    ],
    UnchangedSinceReview(:final reviewedAt) => [
      body('No changes since your review on ${LocalDate.fromEpochMs(reviewedAt)}.'),
    ],
    ChangedSinceReview(:final reviewedAt, :final changes) => [
      body('Changed since your review on ${LocalDate.fromEpochMs(reviewedAt)}:'),
      for (final c in changes)
        c.field == FingerprintField.entryCount
            ? LabelAmountRow(label: 'Entry count', amount: '${c.before} → ${c.after}')
            : LabelAmountRow(
                label: c.label ?? (c.field == FingerprintField.income ? 'Income' : 'Spending'),
                amount: '${shown(c.before, currency)} → ${shown(c.after, currency)}',
              ),
    ],
  };

  Widget _notes(ReviewNotesState state) => card('My notes', [
    if (!state.loaded)
      state.error != null
          ? ErrorState(message: state.error!, compact: true, onRetry: notes.refresh, retryLabel: 'Retry notes')
          : caption('Loading notes…')
    else ...[
      body(
        state.notes[month.toString()]?.note.isNotEmpty == true
            ? state.notes[month.toString()]!.note
            : 'No note for this month.',
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.s),
          child: TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => _NoteDialog(
                repository: notes,
                month: month.toString(),
                initial: state.notes[month.toString()]?.note ?? '',
                generation: LedgerScope.read(context).runtime.datasetGeneration.value,
              ),
            ),
            child: const Text('Edit note'),
          ),
        ),
      ),
    ],
  ]);

  Future<void> mark(MonthlyReview review, LedgerView ledger) async {
    final fingerprint = MonthlyReviewEngine.fingerprint(review, ledger);
    if (fingerprint == null) return;
    final generation = LedgerScope.read(context).runtime.datasetGeneration.value;
    setState(() => marking = true);
    try {
      await notes.markReviewed(review.month.toString(), fingerprint, expectedDatasetGeneration: generation);
      if (mounted) OrbitShell.showMessage(context, 'Month marked as reviewed.');
    } catch (e) {
      if (mounted) OrbitShell.showMessage(context, _saveError(e));
    } finally {
      if (mounted) setState(() => marking = false);
    }
  }
}

String _saveError(Object error) =>
    error is StateError ? error.message.toString() : 'Could not save the review. Try again.';

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.repository, required this.month, required this.initial, required this.generation});
  final ReviewRepository repository;
  final String month, initial;
  final int generation;
  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final controller = TextEditingController(text: widget.initial);
  bool saving = false;
  String? error;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Note · ${widget.month}'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: controller,
            minLines: 3,
            maxLines: 8,
            maxLength: ReviewNote.maxNoteLength,
            decoration: const InputDecoration(labelText: 'Monthly note'),
          ),
          if (error != null) Text(error!),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
      FilledButton(onPressed: saving ? null : save, child: Text(saving ? 'Saving…' : 'Save')),
    ],
  );
  Future<void> save() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.repository.saveNote(widget.month, controller.text, expectedDatasetGeneration: widget.generation);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => error = _saveError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
