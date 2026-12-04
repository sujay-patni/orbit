// F3 (ORB-008): the entry form's field checks. Pure, so the messages are tested without widgets. Category text
// comes from F2's `categoryIssue`, so the form and the store say the same thing.
import 'package:orbit/shared/ledger/domain/models.dart' show Category, Tx, TxType, categoryIssue;

/// A form field that can carry an inline message, in the form's visual order.
enum EntryField { account, toAccount, category, amount, fee }

abstract final class EntryMessages {
  static const amount = 'Enter an amount above zero.';
  static const account = 'Choose an account.';
  static const toAccount = 'Choose two different accounts.';
  static String fee(String currency) => 'Re-enter the fee in $currency, or remove it.';
}

/// Every invalid field and its message, in visual order (the first one's picker opens on Save).
///
/// [requireCategory] is false for a bookmark, which may leave the category open.
Map<EntryField, String> validateEntry({
  required String type,
  required String? accountId,
  required String? toAccountId,
  required String? categoryId,
  required int? amountMinor,
  required String? feeExpr,
  required String? feeCurrency,
  required String accountCurrency,
  required Iterable<Category> categories,
  Tx? existing,
  bool requireCategory = true,
}) {
  final transfer = type == TxType.transfer;
  final errors = <EntryField, String>{};
  if (accountId == null) errors[EntryField.account] = EntryMessages.account;
  if (transfer && (toAccountId == null || toAccountId == accountId)) {
    errors[EntryField.toAccount] = EntryMessages.toAccount;
  }
  if (!transfer && (requireCategory || categoryId != null)) {
    final issue = categoryIssue(
      type,
      categoryId,
      categories,
      existing: existing != null,
      previousCategoryId: existing?.categoryId,
    );
    if (issue != null) errors[EntryField.category] = issue;
  }
  if (amountMinor == null || amountMinor == 0) errors[EntryField.amount] = EntryMessages.amount;
  if (transfer && (feeExpr ?? '').trim().isNotEmpty && feeCurrency != accountCurrency) {
    errors[EntryField.fee] = EntryMessages.fee(accountCurrency);
  }
  return errors;
}
