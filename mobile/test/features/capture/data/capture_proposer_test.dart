// Synthetic payments only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_proposer.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const _t = 1767225600000;
const _card = AccountHint(issuer: 'hdfc', kind: AccountKind.card, last4: '4321');
const targets = RuleTargets(
  accounts: {'card': RuleAccount('INR'), 'bank': RuleAccount('INR')},
  categories: {'food': RuleCategory('expense'), 'salary': RuleCategory('income')},
  tags: {'eatout'},
);
const swiggy = CategorisationRule(
  id: 'r1',
  name: 'Swiggy',
  revision: 2,
  conditions: RuleConditions(type: 'expense', text: 'swiggy', textField: RuleTextField.merchant, source: 'capture'),
  actions: RuleActions(categoryId: 'food', tagIds: {'eatout'}),
);

CaptureItem item(
  PaymentKind kind, {
  int amount = 45000,
  PaymentDirection dir = PaymentDirection.debit,
  String? account = 'card',
  Set<MatchWarning> warnings = const {},
  String? pair,
  bool reviewOnly = false,
}) {
  final p = ParsedPayment(
    providerId: 'hdfc',
    direction: dir,
    kind: kind,
    amount: amount,
    account: _card,
    counterparty: 'SWIGGY',
    occurredAt: _t,
    reviewOnly: reviewOnly,
  );
  return CaptureItem(
    id: 'i',
    paymentKey: 'k',
    evidence: [Evidence(eventId: 'e', sourceKind: CaptureSourceKind.sms, paymentKey: 'k', payment: p)],
    match: MatchInfo(accountId: account, warnings: warnings, transferWith: pair),
    createdAt: _t,
    updatedAt: _t,
  );
}

const trusted = CaptureConfig(
  settings: CaptureSettings(enabled: true),
  trusted: {'r1': TrustedRule('r1', 2, 200000)},
);

void main() {
  test('expense: mapped account kept, merchant in note, category and tags from a capture rule', () {
    final p = CaptureProposer.propose(item(PaymentKind.expense), rules: [swiggy], targets: targets);
    expect((p.type, p.accountId, p.amount, p.note, p.categoryId), (TxType.expense, 'card', 45000, 'SWIGGY', 'food'));
    expect(p.tagIds, {'eatout'});
    expect(p.rule?.ruleId, 'r1');
    expect(p.complete, isTrue);
  });

  test('refund is a negative expense in the original category (D6)', () {
    final p = CaptureProposer.propose(
      item(PaymentKind.refund, dir: PaymentDirection.credit, amount: 19900),
      rules: [swiggy],
      targets: targets,
    );
    expect((p.type, p.amount, p.categoryId), (TxType.expense, -19900, 'food'));
  });

  test('card repayment needs the other account; with it, a transfer bank → card', () {
    final bankDebit = item(PaymentKind.cardRepayment, account: 'bank');
    expect(CaptureProposer.propose(bankDebit, rules: const [], targets: targets).problems, [
      'Choose the other account of this transfer',
    ]);
    final p = CaptureProposer.propose(bankDebit, rules: const [], targets: targets, otherAccountId: 'card');
    expect((p.type, p.accountId, p.toAccountId, p.complete), (TxType.transfer, 'bank', 'card', true));
  });

  test('matched transfer pair turns a credit into a transfer from the other account', () {
    final credit = item(PaymentKind.income, dir: PaymentDirection.credit, account: 'bank', pair: 'other');
    final p = CaptureProposer.propose(credit, rules: const [], targets: targets, otherAccountId: 'card');
    expect((p.type, p.accountId, p.toAccountId), (TxType.transfer, 'card', 'bank'));
  });

  test('no account: not complete', () {
    expect(
      CaptureProposer.propose(item(PaymentKind.expense, account: null), rules: const [], targets: targets).problems,
      ['Choose the account'],
    );
  });

  group('auto-save (D3)', () {
    bool eligible(CaptureItem i, [CaptureConfig? c]) => CaptureProposer.autoSaveEligible(
      i,
      CaptureProposer.propose(i, rules: [swiggy], targets: targets),
      c ?? trusted,
      baseCurrency: 'INR',
    );
    test('trusted rule, mapped, no warning, under the cap', () => expect(eligible(item(PaymentKind.expense)), isTrue));
    test('over the cap', () => expect(eligible(item(PaymentKind.expense, amount: 200001)), isFalse));
    test('rule edited since trusted', () {
      const c = CaptureConfig(
        settings: CaptureSettings(enabled: true),
        trusted: {'r1': TrustedRule('r1', 1, 200000)},
      );
      expect(eligible(item(PaymentKind.expense), c), isFalse);
    });
    test('any warning, refund, review-only or capture off', () {
      expect(eligible(item(PaymentKind.expense, warnings: {MatchWarning.typedCandidate})), isFalse);
      expect(eligible(item(PaymentKind.refund, dir: PaymentDirection.credit)), isFalse);
      expect(eligible(item(PaymentKind.expense, reviewOnly: true)), isFalse);
      expect(eligible(item(PaymentKind.expense), const CaptureConfig()), isFalse);
    });
  });

  test('generic words are refused as rule text', () {
    for (final w in ['UPI', 'payment', 'transfer', 'xx4321', 'ab']) {
      expect(CaptureProposer.usableRuleText(w), isFalse, reason: w);
    }
    expect(CaptureProposer.usableRuleText('Swiggy'), isTrue);
  });
}
