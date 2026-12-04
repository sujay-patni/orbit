/// Small shared pieces for the 0.6 F4 People screens. F1 components only; no money rules here.
library;

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/features/shared_money/domain/sources/shared_accounts.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/people_forms.dart' show peopleMessage;
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// A People page: the app's page frame around F1's scaffold (centred title, one header, insets once).
Widget sharedPage({
  required String route,
  required String title,
  required Widget body,
  List<OrbitHeaderAction> actions = const [],
  Widget? floatingAction,
  Widget? bottomBar,
  VoidCallback? onBack,
}) => PageFrame(
  route: route,
  ownsBar: false,
  onBack: onBack,
  child: OrbitScaffold(
    title: title,
    leading: OrbitLeading.back,
    onLeading: onBack,
    actions: actions,
    floatingAction: floatingAction,
    bottomBar: bottomBar,
    resizeForKeyboard: true,
    body: body,
  ),
);

OrbitNumberFormat sharedNumbers(BuildContext context, String currency) =>
    OrbitFormat.maybeOf(context)?.numbers ??
    OrbitNumberFormat(grouping: OrbitNumberFormat.defaultGroupingFor(currency));

Widget sharedMoney(
  BuildContext context,
  int minor,
  String currency, {
  MoneyTextTone tone = MoneyTextTone.neutral,
  MoneyTextSize size = MoneyTextSize.row,
}) => MoneyText(
  minor,
  currency: currency,
  currencySymbol: currencySymbolOf(context, currency),
  format: sharedNumbers(context, currency),
  tone: tone,
  size: size,
);

/// The ledger's symbol for [currency] ("₹"), or null to show the code.
String? currencySymbolOf(BuildContext context, String currency) {
  final scope = context.getInheritedWidgetOfExactType<LedgerScope>();
  final symbol = scope?.notifier?.state.currencies.where((c) => c.code == currency).firstOrNull?.symbol;
  return symbol == null || symbol.isEmpty ? null : symbol;
}

/// "owes you" / "you owe" / "settled": the words always go with the amount (never colour alone).
String balanceWords(int amount) => amount > 0 ? 'owes you' : (amount < 0 ? 'you owe' : 'settled');

/// Shared accounts where you record by hand (every one except Splitwise, whose bills come from Sync).
List<SharedAccount> manualAccounts(SourcesUiReady ready) => [
  for (final a in ready.accounts)
    if (a.kind.manual) a,
];

/// The name a shared account is shown with: its account's name, else the default's name.
String sharedName(SourcesUiReady ready, SourceKind? kind) =>
    kind == null ? 'Shared account' : ready.account(kind)?.name ?? kind.defaultName ?? 'Shared account';

/// Each person's or group's balances (per shared account and currency, positive: they owe you).
Map<String, List<CounterpartyBalance>> balancesById(SourcesUiReady ready) {
  final out = <String, List<CounterpartyBalance>>{};
  for (final b in ready.balances) {
    if (b.counterpartyId case final id?) out.putIfAbsent(id, () => []).add(b);
  }
  return out;
}

/// Total per currency of [id]'s balances, optionally only in shared account [kind]. For a group this is the
/// group's own balance (PLAN §18.3 F: members' shares never add to it).
Map<String, int> partyBalance(SourcesUiReady ready, String id, {SourceKind? kind}) {
  final out = <String, int>{};
  for (final b in balancesById(ready)[id] ?? const <CounterpartyBalance>[]) {
    if (kind != null && b.source != kind) continue;
    out[b.currency] = addExact(out[b.currency] ?? 0, b.amount);
  }
  out.removeWhere((_, v) => v == 0);
  return out;
}

/// A group's balance: its own line (bills, loans and assignments with the group), per currency.
Map<String, int> groupBalance(SourcesUiReady ready, Counterparty group) => partyBalance(ready, group.id);

/// The currency of [source]'s account, when it has one.
String? appCurrency(SourcesUiReady ready, SourceKind source) => ready.account(source)?.currency;

String? accountName(OrbitData ledger, String? id) => ledger.accounts.where((a) => a.id == id).firstOrNull?.name;

/// Leading avatar with the first letter (people) or a group icon.
Widget partyAvatar(BuildContext context, Counterparty c) {
  final scheme = Theme.of(context).colorScheme;
  return CircleAvatar(
    radius: 20,
    backgroundColor: scheme.secondaryContainer,
    foregroundColor: scheme.onSecondaryContainer,
    child: c.group
        ? const Icon(Icons.group_outlined, size: 20)
        : Text(c.name.trim().isEmpty ? '?' : c.name.trim().characters.first.toUpperCase()),
  );
}

/// Right-aligned balance with its words, one line each, for list rows.
class BalanceTrailing extends StatelessWidget {
  const BalanceTrailing({super.key, required this.balances});

  /// currency → amount (positive: they owe you).
  final Map<String, int> balances;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (balances.isEmpty) {
      return Text('settled', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final e in balances.entries) ...[
          Text(
            balanceWords(e.value),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          sharedMoney(
            context,
            e.value.abs(),
            e.key,
            tone: e.value > 0 ? MoneyTextTone.income : MoneyTextTone.expense,
          ),
        ],
      ],
    );
  }
}

/// Plain message for a thrown rule or anything else.
String sharedMessage(Object e, String fallback) => peopleMessage(e, fallback);
