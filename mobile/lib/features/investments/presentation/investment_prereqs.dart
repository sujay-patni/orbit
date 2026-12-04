/// Investments' prerequisite gates and shared money display (0.6 F5 PLAN §4).
///
library;

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart' show AmountPrivacy;
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:orbit/shared/prerequisites/prereq_rules.dart';
import 'package:orbit/shared/prerequisites/prereq_widgets.dart';

const setupRoute = 'investments/setup';
const ipoPlatformKind = 'ipo';

IconData kindIcon(AssetKind k) => switch (k) {
  AssetKind.stock => Icons.show_chart,
  AssetKind.mf => Icons.pie_chart_outline,
  AssetKind.other => Icons.savings_outlined,
};

/// The ledger's symbol for the investment currency (INR, D5), or its code.
String investmentSymbol(BuildContext context) {
  final scope = context.getInheritedWidgetOfExactType<LedgerScope>();
  final symbol = scope?.notifier?.state.currencies
      .where((c) => c.code == InvestmentLedger.currency)
      .firstOrNull
      ?.symbol;
  return symbol == null || symbol.isEmpty ? InvestmentLedger.currency : symbol;
}

OrbitNumberFormat investmentNumbers(BuildContext context) =>
    OrbitFormat.maybeOf(context)?.numbers ??
    OrbitNumberFormat(grouping: OrbitNumberFormat.defaultGroupingFor(InvestmentLedger.currency));

/// An INR amount (paise) through F1's money text: grouped, tabular, one line, privacy-masked.
Widget investmentMoney(
  BuildContext context,
  int minor, {
  MoneyTextTone tone = MoneyTextTone.neutral,
  MoneyTextSize size = MoneyTextSize.row,
  AlignmentGeometry alignment = AlignmentDirectional.centerEnd,
}) => MoneyText(
  minor,
  currency: InvestmentLedger.currency,
  currencySymbol: investmentSymbol(context),
  format: investmentNumbers(context),
  tone: tone,
  size: size,
  alignment: alignment,
);

/// Profit or loss: the sign is always shown ("+₹200.00", "-₹50.00") with the income/expense tone, never colour alone.
Widget investmentPnl(BuildContext context, int minor, {MoneyTextSize size = MoneyTextSize.row}) => MoneyText(
  minor,
  currency: InvestmentLedger.currency,
  currencySymbol: '${minor > 0 ? '+' : ''}${investmentSymbol(context)}',
  format: investmentNumbers(context),
  tone: pnlTone(minor),
  size: size,
);

/// A signed P/L as a row's 12 sp secondary line (DESIGN-OVERHAUL §3.2): sign always shown, income/expense token
/// colour, tabular figures, privacy-masked.
Widget investmentPnlLine(BuildContext context, int minor) {
  final value = investmentNumbers(context).formatMinor(minor);
  final digits = minor < 0 ? value.substring(1) : value;
  final sign = minor > 0 ? '+' : (minor < 0 ? '-' : '');
  final tokens = OrbitTokens.of(context);
  final color = minor > 0 ? tokens.income : (minor < 0 ? tokens.expense : Theme.of(context).colorScheme.onSurface);
  final hidden = context.dependOnInheritedWidgetOfExactType<AmountPrivacy>()?.hidden ?? false;
  return Text(
    hidden ? AmountPrivacy.placeholder : '$sign${investmentSymbol(context)}$digits',
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.fade,
    textAlign: TextAlign.end,
    semanticsLabel: hidden ? 'Hidden amount' : '${InvestmentLedger.currency} $sign$digits',
    style: OrbitText.rowSecondary.copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()]),
  );
}

MoneyTextTone pnlTone(int v) => v > 0 ? MoneyTextTone.income : (v < 0 ? MoneyTextTone.expense : MoneyTextTone.neutral);

/// A one-sentence gate with one action (DESIGN-STANDARDS §2).
Widget tradeGate(
  BuildContext context, {
  required String title,
  String? message,
  String? actionLabel,
  VoidCallback? onAction,
  IconData icon = Icons.info_outline,
}) => Padding(
  padding: const EdgeInsets.all(OrbitSpacing.gutter),
  child: EmptyState(icon: icon, title: title, message: message, actionLabel: actionLabel, onAction: onAction),
);

/// First platform from the Investments home or the first trade step. The setup list stays browsable.
Widget noPlatformGate(BuildContext context) {
  final p = PrereqRules.forField(Need.platform(AssetKind.stock.name));
  return tradeGate(
    context,
    icon: Icons.account_balance_outlined,
    title: 'Set up your broker or fund platform to record trades.',
    actionLabel: p.createLabel,
    onAction: () async {
      await openPrereq(context, p);
    },
  );
}

/// Give the shared gate the exact platform type this flow needs, including IPO-only eligibility.
List<Prereq> missingInvestmentPlatform(
  BuildContext context,
  OrbitFeature feature, {
  required String kind,
  required bool hasPlatform,
}) => [
  for (final p in PrereqRules.missing(
    feature,
    prereqFactsOf(context, platformAssetKinds: {if (hasPlatform) kind}),
    assetKind: kind,
  ))
    if (p.need is PlatformNeed)
      Prereq(
        need: p.need,
        missingText: kind == ipoPlatformKind ? 'None of your platforms has an IPO account yet.' : p.missingText,
        createLabel: p.createLabel,
        createRoute: '${p.createRoute}?kind=$kind',
        helpId: p.helpId,
      )
    else
      p,
];

const _inrAccountNeed = AccountNeed(currency: InvestmentLedger.currency);

Prereq investmentAccountPrereq(String kind) => PrereqRules.of(OrbitFeature.investmentSetup).firstWhere(
  (p) => switch (p.need) {
    AccountNeed(:final kinds) => kinds?.contains(kind) ?? false,
    _ => false,
  },
);

/// Live INR accounts remain eligible regardless of group. Already mapped IDs are excluded because
/// one platform cannot use the same account twice. An archived current selection can still be kept.
List<AccountOption> investmentAccountOptions(
  LedgerView ledger, {
  String? selectedId,
  Set<String> excluded = const {},
  Map<String, int>? balances,
}) {
  final groups = {for (final g in ledger.groups) g.id: g.name};
  final retained = ledger.accountById[selectedId];
  return [
    for (final a in [
      ..._inrAccountNeed.matching(ledger),
      if (retained != null && retained.hidden && !retained.deleted && retained.currency == InvestmentLedger.currency)
        retained,
    ])
      if (!excluded.contains(a.id))
        AccountOption(
          id: a.id,
          name: a.name,
          currency: a.currency,
          group: groups[a.groupId],
          archived: a.hidden,
          balanceMinor: balances?[a.id],
        ),
  ];
}

/// An INR account through F1's two-level account picker (account group → account, with today's balance;
/// DESIGN-OVERHAUL §3.7). Used where a form moves or blocks money: IPO "Money blocked from", a trade's
/// "Paid from" / "Received in".
Future<String?> pickInrAccount(
  BuildContext context, {
  required String title,
  String? selectedId,
  Set<String> excluded = const {},
}) {
  final ledger = LedgerScope.read(context).state;
  return showAccountSelector(
    context,
    title: title,
    selectedId: selectedId,
    accounts: investmentAccountOptions(
      ledger,
      selectedId: selectedId,
      excluded: excluded,
      balances: balancesThrough(ledger.txs, LocalDate.today()),
    ),
    empty: const PickerEmpty(title: 'No INR accounts yet'),
  );
}

enum _AccountPickerAction { create }

Future<String?> pickInvestmentAccount(
  BuildContext context,
  LedgerView ledger, {
  required String title,
  required String presetKind,
  String? selectedId,
  Set<String> excluded = const {},
}) async {
  final accounts = investmentAccountOptions(ledger, selectedId: selectedId, excluded: excluded);
  final p = investmentAccountPrereq(presetKind);
  final picked = await showOrbitPickerSheet<Object>(
    context,
    tall: true,
    builder: (context, select, close) => AccountSelectorBody(
      accounts: accounts,
      selectedId: selectedId,
      title: title,
      empty: PickerEmpty(
        title: p.missingText,
        actionLabel: p.createLabel,
        onAction: () => select(_AccountPickerAction.create),
      ),
      onSelect: select,
      onClose: close,
    ),
  );
  if (picked is String) return picked;
  if (picked != _AccountPickerAction.create || !context.mounted) return null;
  return createInvestmentAccount(context, p);
}

Future<String?> createInvestmentAccount(BuildContext context, Prereq p) async {
  final store = LedgerScope.read(context);
  final generation = store.stateGeneration;
  final ledger = store.state;
  if (!ledger.currencies.any((c) => c.code == InvestmentLedger.currency)) {
    final rate = await _promptInrRate(context, ledger.mainCurrency);
    if (!context.mounted || rate == null) return null;
    final failure = await store.addSecondaryCurrencyIfMissing(
      Currency(code: InvestmentLedger.currency, name: 'Indian Rupee', symbol: '₹', rate: rate, main: false),
      expectedMainCurrency: ledger.mainCurrency,
      expectedDatasetGeneration: generation,
    );
    if (!context.mounted) return null;
    if (failure != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure)));
      return null;
    }
  }
  final id = await openPrereq(context, p);
  if (!context.mounted || id == null || store.runtime.datasetGeneration.value != generation) return null;
  final account = (await store.dao.allAccounts()).where((a) => a.id == id).firstOrNull;
  return account != null && account.currency == InvestmentLedger.currency && !account.deleted && !account.hidden
      ? id
      : null;
}

Future<double?> _promptInrRate(BuildContext context, String mainCurrency) {
  var text = '';
  return showDialog<double>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final rate = double.tryParse(text.trim());
        final valid = rate != null && rate.isFinite && rate > 0;
        return AlertDialog(
          title: const Text('Add INR exchange rate'),
          content: TextField(
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '$mainCurrency for 1 ${InvestmentLedger.currency}',
              errorText: text.isNotEmpty && !valid ? 'Enter a rate above zero.' : null,
            ),
            onChanged: (value) => update(() => text = value),
            onSubmitted: valid ? (_) => Navigator.pop(context, rate) : null,
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(onPressed: valid ? () => Navigator.pop(context, rate) : null, child: const Text('Continue')),
          ],
        );
      },
    ),
  );
}
