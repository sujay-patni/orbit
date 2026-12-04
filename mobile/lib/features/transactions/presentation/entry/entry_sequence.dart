// F3: which picker the entry form opens, and which one follows a choice. Pure functions over the draft so the
// sequence is tested without widgets (PLAN §5, §9).
import 'package:orbit/shared/ledger/domain/entry_draft.dart';

/// The picker shown over the bottom of the form. The order is part of the restorable route state.
enum EntryPanel { none, amount, category, account, toAccount, fee }

EntryPanel _panelFor(DraftField? field) => switch (field) {
  DraftField.amount => EntryPanel.amount,
  DraftField.account => EntryPanel.account,
  DraftField.toAccount => EntryPanel.toAccount,
  DraftField.category => EntryPanel.category,
  null => EntryPanel.none,
};

/// F9 L9: a new entry opens on its first empty field, so a filled account (from an account's page, a bookmark,
/// a card payment) goes straight to the category. "Input from amount" keeps [EntryDraft.firstEmptyField]'s
/// amount-first order; otherwise the order is account, destination or category, then amount.
EntryPanel firstEmptyPanel(EntryDraft d, {required bool amountFirst}) {
  final missing = d.firstEmptyField;
  if (amountFirst || missing != DraftField.amount) return _panelFor(missing);
  final field = [DraftField.account, DraftField.toAccount, DraftField.category].where(
    (f) =>
        !d.fixed.contains(f) &&
        switch (f) {
          DraftField.account => d.accountId == null,
          DraftField.toAccount => d.isTransfer && d.toAccountId == null,
          _ => !d.isTransfer && d.categoryId == null,
        },
  );
  return _panelFor(field.firstOrNull ?? DraftField.amount);
}

/// After Done on the amount: the next missing choice, or nothing (PLAN §3.6: the keyboard never opens by itself).
EntryPanel afterAmount(EntryDraft d) {
  if (d.isTransfer) {
    if (d.accountId == null) return EntryPanel.account;
    return d.toAccountId == null ? EntryPanel.toAccount : EntryPanel.none;
  }
  if (d.categoryId == null) return EntryPanel.category;
  return d.accountId == null ? EntryPanel.account : EntryPanel.none;
}

/// After a category is picked. [fresh] is a new entry whose sequence is not amount-first.
EntryPanel afterCategory(EntryDraft d, {required bool fresh}) {
  if (d.accountId == null) return EntryPanel.account;
  return fresh && d.expr.trim().isEmpty ? EntryPanel.amount : EntryPanel.none;
}

/// After the source account ([from]) or the destination account is picked.
EntryPanel afterAccount(EntryDraft d, {required bool from, required bool fresh}) {
  if (from) {
    if (d.isTransfer && d.toAccountId == null) return EntryPanel.toAccount;
    if (fresh && !d.isTransfer && d.categoryId == null) return EntryPanel.category;
  }
  return fresh && d.expr.trim().isEmpty ? EntryPanel.amount : EntryPanel.none;
}
