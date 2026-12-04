import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/features/rules/domain/entry_rule_adapter.dart';

/// Rule sources for capture (PLAN 8.6): `capture:<provider>` exactly, or `capture` for any capture source.
void main() {
  const targets = RuleTargets(
    accounts: {'bank': RuleAccount('INR')},
    categories: {'food': RuleCategory('expense')},
    tags: {},
  );
  CategorisationRule rule(String? source) => CategorisationRule(
    id: 'r',
    name: 'Swiggy',
    conditions: RuleConditions(type: 'expense', text: 'Swiggy', textField: RuleTextField.merchant, source: source),
    actions: const RuleActions(categoryId: 'food'),
  );
  RuleInput input(String? source) => RuleInput(
    type: 'expense',
    note: 'SWIGGY',
    merchant: 'SWIGGY',
    source: source,
    accountId: 'bank',
    sourceAccountFixed: true,
  );
  bool hit(String? ruleSource, String? inputSource) =>
      RuleEvaluator.evaluate([rule(ruleSource)], input(inputSource), targets) is RuleSuggested;

  test('family code matches every capture provider, not manual entries', () {
    expect(hit('capture', 'capture:hdfc'), isTrue);
    expect(hit('capture', 'capture:gpay'), isTrue);
    expect(hit('capture', 'manual'), isFalse);
    expect(hit('capture', null), isFalse);
  });

  test('provider code matches only that provider', () {
    expect(hit('capture:hdfc', 'capture:hdfc'), isTrue);
    expect(hit('capture:hdfc', 'capture:icici'), isFalse);
    expect(hit('manual', 'manual'), isTrue);
    expect(hit(null, 'capture:hdfc'), isTrue);
  });

  test('the editor adapter carries the prefill hints (merchant, source) into RuleInput', () {
    final plain = EntryRuleAdapter.input('expense', 'SWIGGY', '', null, 'INR', 'bank');
    final hinted = EntryRuleAdapter.input(
      'expense',
      'SWIGGY',
      '',
      null,
      'INR',
      'bank',
      merchant: 'SWIGGY',
      source: 'capture:hdfc',
    );
    expect((plain.merchant, plain.source), (null, null));
    expect((hinted.merchant, hinted.source), ('SWIGGY', 'capture:hdfc'));
    expect(RuleEvaluator.evaluate([rule('capture')], plain, targets), isA<RuleNoMatch>());
    expect(RuleEvaluator.evaluate([rule('capture')], hinted, targets), isA<RuleSuggested>());
  });
}
