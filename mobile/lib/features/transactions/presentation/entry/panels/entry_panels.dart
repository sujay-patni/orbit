// F3: the bodies the entry form shows over its bottom in F1's `OrbitPanelHost`: the 0.5 keypad, category panel
// and account panel (PLAN §14). Choices go straight to the controller, which decides the next panel.
import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/features/transactions/presentation/entry/entry_controller.dart';
import 'package:orbit/features/transactions/presentation/entry/panels/entry_pickers.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show Category, TxType;
import 'package:orbit/shared/ledger/domain/money.dart' show symbol;
import 'package:orbit/shared/prerequisites/prereq_rules.dart';

/// What a panel body needs besides the controller.
class EntryPanelContext {
  const EntryPanelContext({
    required this.accent,
    required this.onEditCategories,
    required this.onEditAccounts,
    required this.onAddAccount,
  });

  final Color accent;
  final VoidCallback onEditCategories, onEditAccounts, onAddAccount;
}

/// The 0.5 height of the category and account panels; the host caps it further (60 %, or the space below).
const entryListPanelHeight = 350.0;

/// The category panel's choices for the draft's type: pickable categories plus an archived current choice.
List<Category> entryCategories(EntryController c) {
  final s = c.s, selected = c.d.categoryId;
  final top = s.topCategory(selected)?.id;
  return [
    ...s.pickableCategories(c.d.type),
    for (final x in s.categories)
      if (x.type == c.d.type && x.archived && !x.isSystem && (x.id == top || x.id == selected)) x,
  ];
}

/// The body for [panel]; [instance] changes on every opening so the keypad re-arms its pristine amount (ORB-009).
/// [listHeight] is the height of the category and account panels.
OrbitPickerBuilder<Object> entryPanelBuilder(
  EntryController c,
  EntryPanel panel,
  EntryPanelContext x,
  int instance, {
  double listHeight = entryListPanelHeight,
}) =>
    (context, select, close) => ListenableBuilder(
      key: ValueKey((panel, instance)),
      listenable: c,
      builder: (context, _) => switch (panel) {
        // At large text the keypad is taller than the panel's 60 % cap; it scrolls rather than overflowing.
        EntryPanel.amount => SingleChildScrollView(child: _amount(c, x, close)),
        EntryPanel.fee => SingleChildScrollView(child: _fee(c, x, close)),
        EntryPanel.category => _sized(
          listHeight,
          CategoryPanel(
            s: c.s,
            categories: entryCategories(c),
            selected: c.d.categoryId,
            onClose: close,
            onEdit: x.onEditCategories,
            onPick: select,
          ),
        ),
        EntryPanel.account ||
        EntryPanel.toAccount => _sized(listHeight, _account(c, x, panel == EntryPanel.account, close)),
        EntryPanel.none => const SizedBox.shrink(),
      },
    );

/// A list panel at [height], or less inside a smaller sheet.
Widget _sized(double height, Widget child) => LayoutBuilder(
  builder: (context, constraints) => SizedBox(
    height: constraints.maxHeight.isFinite ? (height < constraints.maxHeight ? height : constraints.maxHeight) : height,
    child: child,
  ),
);

Widget _amount(EntryController c, EntryPanelContext x, VoidCallback close) {
  final s = c.s, acct = c.accountCurrency;
  return AmountPad(
    controller: c.amount,
    currencies: [
      for (final cur in [...s.currencies]..sort((a, b) => (b.main ? 1 : 0) - (a.main ? 1 : 0))) (cur.code, cur.symbol),
    ],
    selected: c.d.currency ?? acct,
    onCurrency: c.setCurrency,
    onDone: c.amountDone,
    onClose: close,
    accent: x.accent,
  );
}

Widget _fee(EntryController c, EntryPanelContext x, VoidCallback close) {
  final acct = c.accountCurrency;
  return AmountPad(
    controller: c.fee,
    title: c.staleFee ? 'Re-enter fee in $acct' : 'Fees',
    currencies: [(acct, symbol(acct))],
    selected: acct,
    onDone: c.feeDone,
    onClose: close,
    accent: x.accent,
    allowNegative: false,
  );
}

Widget _account(EntryController c, EntryPanelContext x, bool from, VoidCallback close) {
  final rule = PrereqRules.forField(const Need.account());
  return AccountPanel(
    s: c.s,
    title: from ? (c.d.type == TxType.transfer ? 'From' : 'Accounts') : 'To',
    selected: from ? c.d.accountId : c.d.toAccountId,
    onClose: close,
    onEdit: x.onEditAccounts,
    onGrouped: c.setAccountPickerGrouped,
    onPick: (id) => c.pickAccount(id, from: from),
    empty: EmptyState(
      compact: true,
      title: rule.missingText,
      message: 'Add an account, then choose it here.',
      actionLabel: rule.createLabel,
      onAction: x.onAddAccount,
    ),
  );
}
