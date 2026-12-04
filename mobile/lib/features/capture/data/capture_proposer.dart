/// Item → proposed entry (PLAN 8.3 `capture_proposer.dart`). Pure. Category and tags come from the existing
/// rule engine with `RuleInput(merchant:, source: 'capture:<provider>', sourceAccountFixed: true)`; the
/// mapped account is never replaced by a rule. Saving the proposal goes through F10's saving contract
/// (PENDING: F10 slice A); nothing here writes.
library;

import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/rules/rules.dart'
    show CategorisationRule, RuleEvaluator, RuleInput, RuleNeedsReview, RuleSuggested, RuleSuggestion, RuleTargets;
import 'package:orbit/shared/ledger/domain/models.dart';

class CaptureProposal {
  const CaptureProposal({
    required this.type,
    required this.accountId,
    this.toAccountId,
    required this.amount,
    required this.note,
    this.categoryId,
    this.tagIds = const {},
    this.rule,
    this.ruleIssues = const [],
    this.problems = const [],
  });

  /// [TxType] code.
  final String type;
  final String? accountId, toAccountId;

  /// Minor units. A refund or reversal is a negative expense (D6).
  final int amount;

  /// The merchant / payee as written (PLAN agreement 12: merchant goes into the note).
  final String note;
  final String? categoryId;
  final Set<String> tagIds;

  /// The rule that filled category / tags, if any.
  final RuleSuggestion? rule;
  final List<String> ruleIssues;

  /// Why this cannot be saved as it is (missing account, missing other side of a transfer, ...).
  final List<String> problems;

  bool get complete => problems.isEmpty;
}

abstract final class CaptureProposer {
  static String ruleSource(ParsedPayment p) => '${RuleEvaluator.captureSource}:${p.providerId}';

  /// [otherAccountId]: the other side of a transfer (from the matched transfer pair), if known.
  /// [purchase]: the entry `item.match.refundOf` names (D6); a refund then takes its category and tags.
  static CaptureProposal propose(
    CaptureItem item, {
    required List<CategorisationRule> rules,
    required RuleTargets targets,
    String? otherAccountId,
    Tx? purchase,
  }) {
    final p = item.payment;
    final account = item.match.accountId;
    final note = p.counterparty ?? '';
    final problems = <String>[if (account == null) 'Choose the account'];

    final (String type, String? from, String? to, int amount) = switch (p.kind) {
      PaymentKind.expense => (TxType.expense, account, null, p.amount),
      PaymentKind.income => (TxType.income, account, null, p.amount),
      PaymentKind.refund || PaymentKind.reversal => (TxType.expense, account, null, -p.amount),
      PaymentKind.cardRepayment || PaymentKind.walletTopUp =>
        p.direction == PaymentDirection.debit
            ? (TxType.transfer, account, otherAccountId, p.amount)
            : (TxType.transfer, otherAccountId, account, p.amount),
    };
    // A matched transfer pair turns an expense / income into one transfer, debit side first.
    final paired = item.match.transferWith != null && otherAccountId != null && type != TxType.transfer;
    final finalType = paired ? TxType.transfer : type;
    final finalFrom = paired ? (p.direction == PaymentDirection.debit ? account : otherAccountId) : from;
    final finalTo = paired ? (p.direction == PaymentDirection.debit ? otherAccountId : account) : to;
    if (finalType == TxType.transfer && (finalFrom == null || finalTo == null)) {
      problems.add('Choose the other account of this transfer');
    }

    RuleSuggestion? rule;
    var issues = const <String>[];
    if (finalType != TxType.transfer) {
      final evaluated = RuleEvaluator.evaluate(
        rules,
        RuleInput(
          type: TxType.expense == finalType ? 'expense' : 'income',
          note: note,
          merchant: p.counterparty,
          source: ruleSource(p),
          accountId: account,
          amount: amount.abs(),
          currency: p.currency,
          sourceAccountFixed: true,
        ),
        targets,
      );
      if (evaluated is RuleSuggested) rule = evaluated.suggestion;
      if (evaluated is RuleNeedsReview) issues = evaluated.issues;
    }
    // D6: a refund in the original category, linked to its purchase. The purchase's own choices win over a rule.
    final refund = p.kind == PaymentKind.refund || p.kind == PaymentKind.reversal;
    final purchaseCategory = purchase?.categoryId;
    final target = targets.categories[purchaseCategory];
    if (refund &&
        purchase != null &&
        purchase.id == item.match.refundOf &&
        !SystemCategories.contains(purchaseCategory) &&
        target != null &&
        target.available &&
        target.type == finalType) {
      return CaptureProposal(
        type: finalType,
        accountId: finalFrom,
        toAccountId: finalTo,
        amount: amount,
        note: note,
        categoryId: purchaseCategory,
        tagIds: {
          for (final t in purchase.tags.split(','))
            if (t.isNotEmpty) t,
        },
        problems: problems,
      );
    }
    return CaptureProposal(
      type: finalType,
      accountId: finalFrom,
      toAccountId: finalTo,
      amount: amount,
      note: note,
      categoryId: SystemCategories.contains(rule?.actions.categoryId) ? null : rule?.actions.categoryId,
      tagIds: rule?.actions.tagIds ?? const {},
      rule: rule,
      ruleIssues: issues,
      problems: problems,
    );
  }

  /// D3: trusted rules auto-save expenses and income only, from a mapped account, with no duplicate
  /// candidate or any other warning, in the base currency, up to the cap (default 2,000.00 in it; F8 region neutrality).
  /// Transfers, card repayments, refunds and review-only readings are always reviewed.
  static bool autoSaveEligible(
    CaptureItem item,
    CaptureProposal proposal,
    CaptureConfig config, {
    required String baseCurrency,
  }) {
    final p = item.payment;
    if (!config.settings.enabled || item.state != ItemState.open) return false;
    if (p.kind != PaymentKind.expense && p.kind != PaymentKind.income) return false;
    if (p.providerId == 'generic' || p.providerId == 'taught' || p.reviewOnly) return false;
    if (item.match.warnings.isNotEmpty || !proposal.complete || proposal.ruleIssues.isNotEmpty) return false;
    final rule = proposal.rule;
    if (rule == null || proposal.categoryId == null) return false;
    final trust = config.trusted[rule.ruleId];
    if (trust == null || trust.ruleRevision != rule.ruleRevision) return false;
    final cap = trust.cap < config.settings.autoSaveCap ? trust.cap : config.settings.autoSaveCap;
    return p.currency == baseCurrency && p.amount <= cap;
  }

  /// "Use this next time": refuses generic words as rule text (PLAN 8.6).
  static bool usableRuleText(String text) {
    final t = text.trim().toLowerCase();
    if (t.length < 3) return false;
    const generic = {
      'payment',
      'upi',
      'transfer',
      'paid',
      'debit',
      'credit',
      'pos',
      'imps',
      'neft',
      'rtgs',
      'purchase',
      'bank',
      'card',
    };
    return !generic.contains(t) && !RegExp(r'^[\d\s*x]+$').hasMatch(t);
  }
}
