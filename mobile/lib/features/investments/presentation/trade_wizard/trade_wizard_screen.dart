import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart' show showOrbitDatePicker;
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/report/sell_preview.dart';
import 'package:orbit/features/investments/presentation/investment_prereqs.dart';
import 'package:orbit/features/investments/presentation/investment_ui_state.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/features/investments/presentation/pnl_widgets.dart';
import 'package:orbit/features/investments/presentation/trade_wizard/trade_wizard_controller.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show Tx;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:orbit/shared/prerequisites/prereq_rules.dart';
import 'package:orbit/shared/prerequisites/prereq_widgets.dart';
import 'package:uuid/uuid.dart';

/// Record trade (0.6 F5 PLAN §2): one question per step, prior answers as rows that jump back to their
/// step, Back always goes one step back. Route and query names are unchanged (`investments/new`).
/// With [editTradeId] it edits that recorded trade (PLAN r2 B1); [platformId] presets the platform (B2).
class TradeWizardScreen extends StatefulWidget {
  const TradeWizardScreen({
    super.key,
    this.instrumentId,
    this.initialSide = TradeSide.buy,
    this.platformId,
    this.editTradeId,
    this.unaccountedAccountId,
  });
  final String? instrumentId;
  final TradeSide initialSide;
  final String? platformId;
  final String? editTradeId;

  /// Opened from an account's Unaccounted page: the trade uses that account's Unaccounted.
  final String? unaccountedAccountId;

  @override
  State<TradeWizardScreen> createState() => _TradeWizardScreenState();
}

class _TradeWizardScreenState extends State<TradeWizardScreen> with InvestmentSavedUi<TradeWizardScreen> {
  static const route = 'investments/new';
  final wizard = TradeWizardController(newId: () => const Uuid().v4());
  late final Map<TradeField, TextEditingController> fields = {
    for (final f in TradeField.values) f: TextEditingController(),
  };

  /// Money fields use F1's MoneyField (grouped, right-aligned, ORB-009 pristine rule); prices stay decimal text.
  static const moneyFields = {TradeField.amount, TradeField.charges, TradeField.pnl};
  late final Map<TradeField, AmountController> amounts = {for (final f in moneyFields) f: AmountController()};
  bool prefilled = false, showErrors = false, saving = false, answersOpen = false;
  String? error;

  /// Editing a trade that can't be edited (or no longer exists): why.
  String? editBlocked;

  @override
  String get uiPrefix => 'trade';
  @override
  Map<String, Object?> get savedFields => {'wizard': wizard.toMap(), 'prefilled': prefilled};
  @override
  void restoreFields() {
    final saved = readUi<Map<String, Object?>?>('wizard', null);
    if (saved != null) {
      wizard.restore(saved);
      prefilled = true;
    }
    prefilled = readUi('prefilled', prefilled);
    _syncFields();
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    for (final c in amounts.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncFields() {
    for (final f in TradeField.values) {
      final c = fields[f]!, v = wizard.text[f]!;
      if (c.text != v) c.text = v;
    }
    for (final MapEntry(key: f, value: c) in amounts.entries) {
      final text = wizard.text[f]!;
      final minor = f == TradeField.pnl ? signedRupeesToPaise(text) : rupeesToPaise(text);
      if (c.valueMinor != minor) c.setMinor(minor);
    }
  }

  /// "1234.5" → the text the controller parses ("1234.50"); keeps the wizard's text-based rules.
  static String minorText(int minor) {
    final a = minor.abs();
    return '${minor < 0 ? '-' : ''}${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')}';
  }

  Widget _moneyField(TradeField f, String label, {String? error, String? helper, bool negative = false}) {
    final theme = Theme.of(context);
    return Column(
      key: ValueKey('trade-${f.name}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MoneyField(
          controller: amounts[f]!,
          label: label,
          currency: CurrencyOption(InvestmentLedger.currency, investmentSymbol(context)),
          format: investmentNumbers(context),
          allowNegative: negative,
          error: error,
          onChanged: (m) => _change(() => wizard.setText(f, m == null ? '' : minorText(m))),
        ),
        if (helper != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
            child: Text(
              helper,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  void _change(VoidCallback change) => changeUi(() {
    change();
    error = null;
    _syncFields();
  });

  void _back() {
    if (saving) return;
    if (wizard.back()) {
      _change(() {
        showErrors = false;
        answersOpen = false;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<InvestmentView>(
    valueListenable: investments(context).view,
    builder: (context, view, _) {
      final ledger = LedgerScope.of(context).state;
      if (!prefilled && view.ready) {
        prefilled = true;
        if (widget.editTradeId case final id?) {
          final t = view.snapshot.trades.where((t) => t.id == id).firstOrNull;
          if (t == null) {
            editBlocked = 'This trade no longer exists.';
          } else if (InvestmentLedger.editIssue(view.snapshot, t) case final issue?) {
            editBlocked = issue;
          } else {
            wizard.prefillEdit(view.snapshot, orbitData(ledger), t);
          }
        } else if (widget.instrumentId case final id?) {
          wizard.prefill(view.snapshot, id, widget.initialSide);
        } else if (widget.unaccountedAccountId case final id?) {
          if (!wizard.presetUnaccounted(view.snapshot, id, widget.initialSide)) {
            wizard.presetPlatformId = widget.platformId;
          }
        } else {
          wizard.presetPlatformId = widget.platformId;
        }
        _syncFields();
        saveFields();
      }
      return AmountEditorReveal(
        child: PageFrame(
          route: route,
          ownsBar: false,
          onBack: _back,
          child: OrbitScaffold(
            title: widget.editTradeId != null ? 'Edit trade' : 'Record trade',
            leading: OrbitLeading.back,
            onLeading: _back,
            resizeForKeyboard: true,
            bottomBar: editBlocked != null ? null : _bottomBar(view.snapshot, ledger),
            body: !view.ready
                ? const LoadingState()
                : view.error != null
                ? ErrorState(message: view.error!)
                : editBlocked != null
                ? ErrorState(message: editBlocked!)
                : AbsorbPointer(absorbing: saving, child: _body(view.snapshot, ledger)),
          ),
        ),
      );
    },
  );

  // ------------------------------------------------------------------ layout

  Widget _body(InvestmentSnapshot s, LedgerView ledger) {
    final theme = Theme.of(context);
    return ListView(
      key: ValueKey('trade-step-${wizard.step.name}'),
      padding: const EdgeInsets.only(bottom: OrbitSpacing.l),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.m, OrbitSpacing.gutter, 0),
          child: Text(
            wizard.editing ? 'Editing a recorded trade' : 'Step ${wizard.number} of ${TradeWizardController.total}',
            style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        if (wizard.step.index > 0) _answers(s),
        Padding(
          padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.m, OrbitSpacing.gutter, OrbitSpacing.s),
          child: Semantics(header: true, child: Text(_question, style: theme.textTheme.titleLarge)),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
            child: ValidationMessage(error!),
          ),
        ...switch (wizard.step) {
          TradeStep.side => _sideStep(),
          TradeStep.kind => _kindStep(s),
          TradeStep.platform => _platformStep(s),
          TradeStep.holding => _holdingStep(s),
          TradeStep.details => _detailsStep(s, ledger),
          TradeStep.review => _reviewStep(s, ledger),
        },
      ],
    );
  }

  String get _question => switch (wizard.step) {
    TradeStep.side => 'Buy or sell?',
    TradeStep.kind => wizard.side == TradeSide.sell ? 'What are you selling?' : 'What are you buying?',
    TradeStep.platform => 'Which platform?',
    TradeStep.holding => 'Which holding?',
    TradeStep.details => 'Details',
    TradeStep.review => 'Review',
  };

  /// Prior answers: each a labelled row that goes back to its step (R1: no new F1 header component).
  Widget _answers(InvestmentSnapshot s) {
    final platform = s.platforms.where((p) => p.id == wizard.platformId).firstOrNull;
    final holding = wizard.instrument(s);
    final rows = <(TradeStep, String, String?)>[
      (
        TradeStep.side,
        'Buy or sell',
        switch (wizard.side) {
          TradeSide.buy => 'Buy',
          TradeSide.sell => 'Sell',
          null => null,
        },
      ),
      (TradeStep.kind, 'Kind', wizard.kind == null ? null : kindLabel(wizard.kind!)),
      (TradeStep.platform, 'Platform', platform?.name),
      (TradeStep.holding, 'Holding', wizard.newHolding ? '${holding?.name} (new)' : holding?.name),
    ];
    final answered = [
      for (final r in rows)
        if (r.$1.index < wizard.step.index && r.$3 != null && r.$1 != TradeStep.details) r,
    ];
    // Details and review: one summary row (keeps the fields on screen); tapping it lists each answer.
    if (wizard.step.index >= TradeStep.details.index && !answersOpen) {
      return OrbitSection(
        children: [
          OrbitListRow(
            headline: answered.map((r) => r.$3).join(' · '),
            supporting: 'Your answers',
            trailing: const Icon(Icons.expand_more),
            semanticLabel: wizard.editing
                ? 'Your answers: ${answered.map((r) => r.$3).join(', ')}'
                : 'Your answers: ${answered.map((r) => r.$3).join(', ')}. Show them to change one',
            onTap: () => setState(() => answersOpen = true),
          ),
        ],
      );
    }
    return OrbitSection(
      children: [
        for (final (step, label, value) in rows)
          if (step.index < wizard.step.index && value != null && step != TradeStep.details)
            wizard.locked(step)
                ? OrbitListRow(headline: value, supporting: label, semanticLabel: '$label: $value')
                : OrbitListRow(
                    headline: value,
                    supporting: label,
                    chevron: true,
                    semanticLabel: 'Change $label: $value',
                    onTap: () => _change(() {
                      wizard.goTo(step);
                      showErrors = false;
                      answersOpen = false;
                    }),
                  ),
        if (wizard.editing)
          Padding(
            padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, 0, OrbitSpacing.gutter, OrbitSpacing.s),
            child: Text(
              'To move this trade to another holding, delete it and record it again.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Widget? _bottomBar(InvestmentSnapshot s, LedgerView ledger) {
    Widget bar(Widget child) => Padding(padding: const EdgeInsets.all(OrbitSpacing.gutter), child: child);
    switch (wizard.step) {
      case TradeStep.holding when wizard.newHolding:
        return bar(
          OrbitButton.primary(
            label: 'Next',
            onPressed: () => _change(() {
              if (!wizard.confirmNewHolding()) showErrors = true;
            }),
          ),
        );
      case TradeStep.details:
        return bar(
          OrbitButton.primary(
            label: 'Review',
            onPressed: () => _change(() {
              if (wizard.draft(s).errors.isNotEmpty) {
                showErrors = true;
              } else {
                showErrors = false;
                wizard.step = TradeStep.review;
              }
            }),
          ),
        );
      case TradeStep.review:
        final d = wizard.draft(s);
        final plan = wizard.plan(s, orbitData(ledger));
        final ready = plan is PlanOk && (!d.amountDiffers || wizard.amountAccepted) && !saving;
        return bar(
          OrbitButton.primary(label: saving ? 'Saving…' : 'Save', onPressed: ready ? () => _save(d) : null),
        );
      default:
        return null;
    }
  }

  // ------------------------------------------------------------------ steps 1–4

  List<Widget> _sideStep() => [
    OrbitSection(
      children: [
        for (final v in TradeSide.values)
          OrbitListRow(
            leading: Icon(v == TradeSide.buy ? Icons.add_circle_outline : Icons.remove_circle_outline),
            headline: v == TradeSide.buy ? 'Buy' : 'Sell',
            supporting: v == TradeSide.buy ? 'Add to a holding or start a new one' : 'Sell from what you hold',
            selected: wizard.side == v,
            chevron: true,
            onTap: () => _change(() => wizard.chooseSide(v)),
          ),
      ],
    ),
  ];

  /// Switches to Buy from an empty Sell list (PLAN §4: "Record a buy").
  void _recordBuy() => _change(() {
    wizard
      ..goTo(TradeStep.side)
      ..chooseSide(TradeSide.buy);
  });

  List<Widget> _kindStep(InvestmentSnapshot s) {
    if (s.platforms.isEmpty) return [noPlatformGate(context)];
    final choices = wizard.kindChoices(s);
    if (wizard.side == TradeSide.sell && choices.every((c) => !c.enabled)) {
      return [
        tradeGate(
          context,
          title: 'You have nothing to sell yet.',
          actionLabel: 'Record a buy',
          onAction: _recordBuy,
        ),
      ];
    }
    return [
      OrbitSection(
        children: [
          for (final c in choices)
            OrbitListRow(
              leading: Icon(kindIcon(c.value)),
              headline: c.label,
              supporting: c.disabledReason,
              selected: wizard.kind == c.value,
              chevron: c.enabled,
              onTap: c.enabled ? () => _change(() => wizard.chooseKind(c.value, s)) : null,
            ),
        ],
      ),
    ];
  }

  List<Widget> _platformStep(InvestmentSnapshot s) {
    final kind = wizard.kind!;
    final choices = wizard.platformChoices(s);
    if (choices.isEmpty) {
      return [
        PrereqBanner(
          missing: missingInvestmentPlatform(
            context,
            OrbitFeature.investmentBuy,
            kind: kind.name,
            hasPlatform: false,
          ),
          onCreated: (_, id) async {
            if (id == null || !mounted) return;
            final refreshed = await investments(context).snapshot();
            if (!mounted || wizard.step != TradeStep.platform || wizard.kind != kind) return;
            if (wizard.platformChoices(refreshed).any((choice) => choice.value == id && choice.enabled)) {
              _change(() => wizard.choosePlatform(id));
            }
          },
        ),
      ];
    }
    if (wizard.side == TradeSide.sell && choices.every((c) => !c.enabled)) {
      return [
        tradeGate(
          context,
          title: 'You have no ${kindPlural(kind)} to sell.',
          actionLabel: 'Record a buy',
          onAction: _recordBuy,
        ),
      ];
    }
    return [
      OrbitSection(
        children: [
          for (final c in choices)
            OrbitListRow(
              leading: const Icon(Icons.account_balance_outlined),
              headline: c.label,
              supporting: c.disabledReason,
              selected: wizard.platformId == c.value,
              chevron: c.enabled,
              onTap: c.enabled ? () => _change(() => wizard.choosePlatform(c.value)) : null,
            ),
        ],
      ),
    ];
  }

  String _holdingDetail(Holding h) {
    final q = h.quantity;
    if (!h.open) return 'Previously held';
    final held = q == null
        ? 'Invested ${shown(context, h.costPaise)}'
        : '${decimal(q)} ${h.instrument.kind == AssetKind.stock ? 'shares' : 'units'}';
    return q == null ? held : '$held · ${shown(context, h.costPaise)}';
  }

  Widget _holdingRow(Holding h) => OrbitListRow(
    leading: Icon(kindIcon(h.instrument.kind)),
    headline: h.instrument.name,
    supporting: _holdingDetail(h),
    selected: wizard.holdingId == h.instrument.id,
    chevron: true,
    onTap: () => _change(() => wizard.chooseHolding(h.instrument.id)),
  );

  /// More than six holdings (DESIGN-OVERHAUL §3.7): the platform step was level 1, so the holding list opens in
  /// F1's two-level picker — "Held now" / "Previously held" chips, search across both — instead of a long page.
  Widget _findHoldingRow(List<Holding> list) => OrbitListRow(
    key: const Key('trade-find-holding'),
    leading: const Icon(Icons.search),
    headline: 'Find a holding',
    supporting: '${list.length} on this platform',
    chevron: true,
    onTap: () async {
      final picked = await showOrbitPickerSheet<String>(
        context,
        builder: (context, select, close) => OrbitTwoLevelPicker<String>(
          title: 'Holding',
          selected: wizard.newHolding ? null : wizard.holdingId,
          groups: [
            PickerGroup(
              label: 'Held now',
              items: [
                for (final h in list.where((h) => h.open))
                  PickerItem(value: h.instrument.id, label: h.instrument.name, supporting: _holdingDetail(h)),
              ],
            ),
            PickerGroup(
              label: 'Previously held',
              items: [
                for (final h in list.where((h) => !h.open))
                  PickerItem(value: h.instrument.id, label: h.instrument.name),
              ],
            ),
          ],
          onSelect: select,
          onClose: close,
        ),
      );
      if (picked != null && mounted) _change(() => wizard.chooseHolding(picked));
    },
  );

  List<Widget> _holdingStep(InvestmentSnapshot s) {
    final list = wizard.holdingChoices(s);
    if (wizard.side == TradeSide.sell) {
      if (list.isEmpty) {
        return [
          tradeGate(
            context,
            title: 'You have no ${kindPlural(wizard.kind!)} to sell here.',
            actionLabel: 'Record a buy',
            onAction: _recordBuy,
          ),
        ];
      }
      return [
        if (list.length > OrbitTwoLevelPicker.plainUpTo)
          OrbitSection(children: [_findHoldingRow(list)])
        else
          OrbitSection(children: [for (final h in list) _holdingRow(h)]),
      ];
    }
    final current = list.where((h) => h.open).toList(), past = list.where((h) => !h.open).toList();
    return [
      if (list.length > OrbitTwoLevelPicker.plainUpTo)
        OrbitSection(title: 'Add to existing', children: [_findHoldingRow(list)])
      else ...[
        if (current.isNotEmpty)
          OrbitSection(title: 'Add to existing', children: [for (final h in current) _holdingRow(h)]),
        if (past.isNotEmpty) OrbitSection(title: 'Previously held', children: [for (final h in past) _holdingRow(h)]),
      ],
      OrbitSection(
        children: [
          OrbitListRow(
            leading: const Icon(Icons.add),
            headline: 'New holding',
            selected: wizard.newHolding,
            chevron: !wizard.newHolding,
            onTap: () => _change(wizard.startNewHolding),
          ),
          if (wizard.newHolding)
            Padding(
              padding: const EdgeInsets.all(OrbitSpacing.gutter),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: OrbitSpacing.m,
                children: [
                  _textField(TradeField.newName, 'Name', numeric: false),
                  if (wizard.kind == AssetKind.mf)
                    OrbitSegmentedControl<HoldingMode>(
                      segments: const [
                        OrbitSegment(HoldingMode.units, 'I know the units'),
                        OrbitSegment(HoldingMode.amount, 'Only the amount'),
                      ],
                      selected: wizard.newMode,
                      onChanged: (m) => _change(() => wizard.setNewMode(m)),
                    ),
                ],
              ),
            ),
        ],
      ),
    ];
  }

  // ------------------------------------------------------------------ step 5

  String? _errorOf(TradeWizardDraft d, TradeField f) => showErrors ? d.errors[f] : null;

  Widget _textField(
    TradeField f,
    String label, {
    bool numeric = true,
    bool signed = false,
    String? error,
    String? helper,
    bool money = false,
  }) => TextField(
    key: ValueKey('trade-${f.name}'),
    controller: fields[f],
    onChanged: (v) => _change(() => wizard.setText(f, v)),
    keyboardType: numeric ? TextInputType.numberWithOptions(decimal: true, signed: signed) : TextInputType.text,
    textAlign: numeric ? TextAlign.end : TextAlign.start,
    maxLines: f == TradeField.note ? null : 1,
    textCapitalization: numeric ? TextCapitalization.none : TextCapitalization.sentences,
    decoration: InputDecoration(
      border: const OutlineInputBorder(),
      labelText: label,
      prefixText: money ? '${investmentSymbol(context)} ' : null,
      helperText: helper,
      errorText: error ?? (f == TradeField.newName && showErrors ? wizard.newNameError : null),
    ),
  );

  List<Widget> _detailsStep(InvestmentSnapshot s, LedgerView ledger) {
    final i = wizard.instrument(s);
    if (i == null) return const [];
    final d = wizard.draft(s);
    final selling = wizard.side == TradeSide.sell;
    final held = wizard.heldQuantity(s);
    final unitWord = i.kind == AssetKind.stock ? 'shares' : 'units';
    final holdHelper = selling && held != null ? 'You hold ${decimal(held)} $unitWord' : null;
    final platform = s.platforms.where((p) => p.id == i.platformId).firstOrNull;
    final funding = wizard.cashAccountId ?? platform?.fundingFor(i.kind);
    final unaccounted = wizard.unaccountedAccountId;
    final holdingAccount = InvestmentLedger.investmentAccountId(s, i);
    // Unaccounted is for a platform's Stocks or Mutual funds account; an edit keeps where the money came from.
    final canUseUnaccounted =
        holdingAccount != null && i.kind != AssetKind.other && unaccounted == null && !wizard.editing;
    Widget pad(Widget w) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
      child: w,
    );
    return [
      OrbitSection(
        children: [
          OrbitListRow(
            headline: 'Date',
            supporting: dayLabel(wizard.day.startOfDayEpochMs),
            chevron: true,
            onTap: () async {
              final picked = await showOrbitDatePicker(context, wizard.day);
              if (mounted && picked != null) _change(() => wizard.day = picked);
            },
          ),
        ],
      ),
      if (i.mode == HoldingMode.units && i.kind == AssetKind.stock) ...[
        pad(_textField(TradeField.quantity, 'Shares', error: _errorOf(d, TradeField.quantity), helper: holdHelper)),
        pad(_textField(TradeField.price, 'Price per share', money: true, error: _errorOf(d, TradeField.price))),
      ] else if (i.mode == HoldingMode.units) ...[
        _moneyField(
          TradeField.amount,
          selling ? 'Amount redeemed' : 'Amount invested',
          error: _errorOf(d, TradeField.amount),
          helper: holdHelper,
        ),
        pad(
          OrbitSegmentedControl<FundInput>(
            segments: const [OrbitSegment(FundInput.nav, 'NAV'), OrbitSegment(FundInput.units, 'Units')],
            selected: wizard.fundInput,
            onChanged: (v) => _change(() => wizard.setFundInput(v)),
          ),
        ),
        if (wizard.fundInput == FundInput.nav)
          pad(
            _textField(
              TradeField.price,
              'NAV per unit',
              money: true,
              error: _errorOf(d, TradeField.price),
              helper: d.draft?.quantity == null ? null : 'Units: ${decimal(d.draft!.quantity!)}',
            ),
          )
        else
          pad(
            _textField(
              TradeField.quantity,
              'Units',
              error: _errorOf(d, TradeField.quantity),
              helper: d.draft?.price == null ? null : 'NAV: ${decimal(d.draft!.price!)}',
            ),
          ),
      ] else ...[
        _moneyField(
          TradeField.amount,
          i.kind == AssetKind.other ? 'Contribution' : (selling ? 'Amount redeemed' : 'Amount invested'),
          error: _errorOf(d, TradeField.amount),
          helper: selling ? 'Invested ${shown(context, wizard.heldCostPaise(s) ?? 0)}' : null,
        ),
        if (selling)
          _moneyField(
            TradeField.pnl,
            'Profit or loss reported by the broker',
            negative: true,
            helper: 'Use a minus sign for a loss',
            error: _errorOf(d, TradeField.pnl),
          ),
      ],
      if (i.kind != AssetKind.other && unaccounted != null)
        OrbitSection(
          children: [
            OrbitListRow(
              key: const Key('trade-cash-unaccounted'),
              headline: selling ? 'Received in' : 'Paid from',
              supporting: 'Unaccounted · ${ledger.accountById[unaccounted]?.name ?? ''}',
              supportingLines: 2,
              chevron: !wizard.editing,
              actions: [
                if (!wizard.editing)
                  OrbitRowAction(
                    label: 'Use a bank instead',
                    onSelected: () => _change(() => wizard.unaccountedAccountId = null),
                  ),
              ],
              onTap: wizard.editing ? null : () => _pickCash(ledger, funding, selling),
            ),
          ],
        ),
      if (i.kind != AssetKind.other && unaccounted == null) ...[
        pad(
          OrbitSegmentedControl<bool>(
            segments: [
              const OrbitSegment(false, 'Charges'),
              OrbitSegment(true, selling ? 'Total received' : 'Total paid'),
            ],
            selected: wizard.totalMode,
            onChanged: (v) => _change(() => wizard.totalMode = v),
          ),
        ),
        _moneyField(
          TradeField.charges,
          wizard.totalMode ? (selling ? 'Total received' : 'Total paid') : 'Charges (optional)',
          error: _errorOf(d, TradeField.charges),
        ),
        OrbitSection(
          children: [
            OrbitListRow(
              key: const Key('trade-cash'),
              headline: selling ? 'Received in' : 'Paid from',
              supporting: ledger.accounts.where((a) => a.id == funding).firstOrNull?.name ?? 'Choose',
              chevron: true,
              actions: [
                if (canUseUnaccounted)
                  OrbitRowAction(
                    label: selling ? 'Into Unaccounted' : 'From Unaccounted',
                    onSelected: () => _change(() => wizard.unaccountedAccountId = holdingAccount),
                  ),
              ],
              onTap: () => _pickCash(ledger, funding, selling),
            ),
          ],
        ),
      ],
      pad(_textField(TradeField.note, 'Note (optional)', numeric: false)),
    ];
  }

  /// A bank or wallet for this trade only; the platform's default account stays as it is (R.13).
  Future<void> _pickCash(LedgerView ledger, String? selected, bool selling) async {
    final picked = await pickInrAccount(context, title: selling ? 'Received in' : 'Paid from', selectedId: selected);
    if (picked != null && mounted) {
      _change(() {
        wizard.cashAccountId = picked;
        wizard.unaccountedAccountId = null;
      });
    }
  }

  // ------------------------------------------------------------------ step 6

  List<Widget> _reviewStep(InvestmentSnapshot s, LedgerView ledger) {
    final d = wizard.draft(s);
    final draft = d.draft, i = wizard.instrument(s);
    if (draft == null || i == null) return const [];
    final plan = wizard.plan(s, orbitData(ledger));
    final selling = draft.side == TradeSide.sell;
    Widget money(int minor, {MoneyTextTone tone = MoneyTextTone.neutral}) =>
        investmentMoney(context, minor, tone: tone);
    ReviewRowWidget row(String label, Widget value) => ReviewRowWidget(label: label, value: value);
    final headline = switch ((draft.quantity, i.kind)) {
      (final ExactDecimal q, AssetKind.stock) => '${selling ? 'Sell' : 'Buy'} ${decimal(q)} shares of ${i.name}',
      (final ExactDecimal q, _) => '${selling ? 'Sell' : 'Buy'} ${decimal(q)} units of ${i.name}',
      _ => '${selling ? 'Redeem from' : (i.kind == AssetKind.other ? 'Contribute to' : 'Invest in')} ${i.name}',
    };
    final trade = plan is PlanOk ? plan.trade : null;
    final cashId = trade?.cashAccountId;
    final viaUnaccounted = trade?.origin == TradeOrigin.unaccounted;
    return [
      if (plan is PlanFailed)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
          child: ValidationMessage(
            plan.reason.contains('on this date') ? '${plan.reason}. Change the date or the quantity.' : plan.reason,
          ),
        ),
      OrbitSection(
        title: headline,
        children: [
          if (draft.price != null)
            row(i.kind == AssetKind.stock ? 'Price per share' : 'NAV per unit', Text(priceShown(context, draft.price))),
          if (trade != null) ...[
            row(selling ? 'Sale value' : 'Value', money(trade.grossPaise)),
            if (i.kind != AssetKind.other && !viaUnaccounted) row('Charges', money(trade.chargesPaise)),
            if (i.kind != AssetKind.other && !viaUnaccounted)
              row(
                selling ? 'Total received' : 'Total paid',
                money(selling ? trade.grossPaise - trade.chargesPaise : trade.grossPaise + trade.chargesPaise),
              ),
            row(
              selling ? 'Received in' : 'Paid from',
              Text(
                [
                  if (viaUnaccounted) 'Unaccounted',
                  ledger.accounts.where((a) => a.id == cashId).firstOrNull?.name ?? '',
                ].join(' · '),
              ),
            ),
          ],
          row('Date', Text(dayLabel(draft.at))),
          if (trade != null && viaUnaccounted)
            Padding(
              key: const Key('trade-unaccounted-note'),
              padding: const EdgeInsets.fromLTRB(
                OrbitSpacing.gutter,
                OrbitSpacing.s,
                OrbitSpacing.gutter,
                OrbitSpacing.s,
              ),
              child: Text(
                selling
                    ? 'No money moves. The sale value goes back to Unaccounted.'
                    : 'No money moves. ${shown(context, trade.grossPaise)} leaves Unaccounted.',
                style: OrbitText.dim(context, OrbitText.caption),
              ),
            ),
          if (d.newInstrument != null) row('New holding', Text(d.newInstrument!.name)),
          if (draft.note.trim().isNotEmpty) row('Note', Text(draft.note.trim())),
        ],
      ),
      if (d.amountDiffers)
        OrbitSection(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.m, OrbitSpacing.gutter, 0),
              child: ValidationMessage(
                'Units × NAV comes to ${shown(context, d.recordedPaise!)}, not the ${shown(context, d.enteredPaise!)} you entered.',
              ),
            ),
            SwitchListTile(
              value: wizard.amountAccepted,
              title: Text('Record ${shown(context, d.recordedPaise!)}'),
              onChanged: (v) => _change(() => wizard.amountAccepted = v),
            ),
          ],
        ),
      if (plan is PlanOk && trade != null) ...[
        OrbitSection(
          title: wizard.editing ? 'Entries after the edit' : 'Entries Orbit will add',
          children: [
            for (final leg in trade.legs)
              if (_legTx(plan, ledger, leg.txId) case final tx?)
                OrbitListRow(
                  headline: roleLabel(leg.role),
                  supporting: [
                    ledger.accounts.where((a) => a.id == tx.accountId).firstOrNull?.name,
                    if (tx.toAccountId != null) ledger.accounts.where((a) => a.id == tx.toAccountId).firstOrNull?.name,
                  ].whereType<String>().join(' → '),
                  trailing: money(tx.amount),
                ),
          ],
        ),
        if (plan.replanned.isNotEmpty)
          OrbitSection(
            key: const ValueKey('trade-also-updates'),
            title: 'Also updates',
            children: [
              for (final r in plan.replanned)
                OrbitListRow(
                  headline: [
                    r.sale.quantity == null ? 'Sale' : 'Sale of ${r.sale.quantity}',
                    dayLabel(r.sale.at),
                  ].join(' · '),
                  supporting: '${_pnlText(r.beforePnlPaise)} → ${_pnlText(r.afterPnlPaise)}',
                ),
            ],
          ),
        if (selling && draft.quantity != null)
          OrbitSection(
            padding: const EdgeInsets.all(OrbitSpacing.gutter),
            dividers: false,
            children: [
              SellLotTable(
                SellPreview.of(
                  wizard.planningSnapshot(s, d.newInstrument),
                  orbitData(ledger),
                  i.id,
                  soldOn: LocalDate.fromEpochMs(draft.at),
                  quantity: draft.quantity!,
                  saleValuePaise: trade.grossPaise,
                  sellChargesPaise: trade.chargesPaise,
                ),
              ),
            ],
          ),
        if (selling && plan.saleCostPaise != null)
          OrbitSection(
            children: [
              row('Cost of what you sold', money(plan.saleCostPaise!)),
              () {
                final pnl = trade.grossPaise - trade.chargesPaise - plan.saleCostPaise!;
                return row(
                  pnl >= 0 ? 'Realised profit' : 'Realised loss',
                  money(
                    pnl,
                    tone: pnl > 0 ? MoneyTextTone.income : (pnl < 0 ? MoneyTextTone.expense : MoneyTextTone.neutral),
                  ),
                );
              }(),
            ],
          ),
        if (selling && draft.brokerPnlPaise != null)
          OrbitSection(
            children: [
              row(
                draft.brokerPnlPaise! >= 0 ? 'Profit reported by the broker' : 'Loss reported by the broker',
                investmentPnl(context, draft.brokerPnlPaise!),
              ),
            ],
          ),
      ],
    ];
  }

  /// An entry the plan writes, else the one already in the ledger (an edit keeps unchanged entries).
  static Tx? _legTx(PlanOk plan, LedgerView ledger, String id) =>
      plan.upsertTxs.where((t) => t.id == id).firstOrNull ?? ledger.txs.where((t) => t.id == id).firstOrNull;

  String _pnlText(int? paise) => switch (paise) {
    null => '—',
    >= 0 => 'profit ${shown(context, paise)}',
    _ => 'loss ${shown(context, -paise)}',
  };

  Future<void> _save(TradeWizardDraft d) async {
    if (saving || d.draft == null) return;
    _change(() => saving = true);
    if (wizard.editing) return _saveEdit(d.draft!);
    final r = await investments(context).recordTrade(d.draft!, newInstrument: d.newInstrument);
    if (!mounted) return;
    if (r is InvestmentFailed) {
      _change(() {
        saving = false;
        error = r.reason;
      });
      return;
    }
    OrbitShell.showMessage(context, 'Trade saved');
    Navigator.of(context).pop();
  }

  Future<void> _saveEdit(TradeDraft draft) async {
    final repo = investments(context);
    final r = await repo.editTrade(wizard.editTradeId!, draft);
    if (!mounted) return;
    if (r is! InvestmentEdited) {
      _change(() {
        saving = false;
        error = r is InvestmentFailed ? r.reason : 'Not saved';
      });
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final updates = r.replanned.length;
    unawaited(
      SaveFeedback.show(
        context,
        message: updates == 0
            ? 'Trade updated'
            : 'Trade updated, with $updates later ${updates == 1 ? 'sale' : 'sales'}',
        onUndo: () async {
          final undone = await repo.undoEdit(r.undo);
          if (undone is InvestmentFailed) messenger.showSnackBar(SnackBar(content: Text(undone.reason)));
        },
      ),
    );
    Navigator.of(context).pop();
  }
}

/// A label and its value on one line, value right-aligned (review rows).
class ReviewRowWidget extends StatelessWidget {
  const ReviewRowWidget({super.key, required this.label, required this.value});
  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: OrbitSpacing.m),
            Flexible(
              child: Align(alignment: AlignmentDirectional.centerEnd, child: value),
            ),
          ],
        ),
      ),
    );
  }
}
