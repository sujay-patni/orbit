// Ported from app/src/test/java/app/orbit/rules/RuleEvaluatorTest.kt and EntryRuleAdapterTest.kt.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/features/rules/domain/entry_rule_adapter.dart';

void main() {
  group('RuleEvaluator', () {
    const targets = RuleTargets(
      accounts: {'bank': RuleAccount('INR'), 'dollar': RuleAccount('USD')},
      categories: {'food': RuleCategory('expense'), 'salary': RuleCategory('income')},
      tags: {'usual'},
    );
    CategorisationRule rule([
      String id = 'one',
      int position = 0,
      RuleActions actions = const RuleActions(categoryId: 'food'),
    ]) => CategorisationRule(
      id: id,
      name: 'Swiggy $id',
      position: position,
      conditions: const RuleConditions(type: 'expense', text: 'Swiggy'),
      actions: actions,
    );
    RuleInput input() =>
        const RuleInput(type: 'expense', note: 'SWIGGY order', amount: 45000, currency: 'INR', accountId: 'bank');
    RuleSuggestion suggested(RuleEvaluation r) => (r as RuleSuggested).suggestion;
    RuleConditions cond(
      CategorisationRule r, {
      RuleAmountRange? amount,
      RuleTextField? textField,
      String? accountId,
      String? source,
    }) => RuleConditions(
      type: r.conditions.type,
      text: r.conditions.text,
      textField: textField ?? r.conditions.textField,
      accountId: accountId ?? r.conditions.accountId,
      source: source ?? r.conditions.source,
      amount: amount ?? r.conditions.amount,
    );

    test('first match wins without combining actions', () {
      final first = rule('one', 1);
      final second = rule('two', 2, const RuleActions(tagIds: {'usual'}));
      final result = suggested(RuleEvaluator.evaluate([second, first], input(), targets));
      expect(result.ruleId, 'one');
      expect(result.actions.categoryId, 'food');
      expect(result.actions.tagIds, isEmpty);
    });

    test('all manual fields and source account stay protected', () {
      final r = rule('one', 0, const RuleActions(categoryId: 'food', tagIds: {'usual'}, accountId: 'bank'));
      final result = suggested(
        RuleEvaluator.evaluate([r], input().copyWith(protectedFields: RuleField.values.toSet()), targets),
      );
      expect(result.actions, const RuleActions());
      final source = suggested(RuleEvaluator.evaluate([r], input().copyWith(sourceAccountFixed: true), targets));
      expect(source.actions.accountId, isNull);
      expect(source.actions.categoryId, 'food');
    });

    test('missing targets block the winning rule instead of falling through', () {
      final broken = rule('one', 0, const RuleActions(categoryId: 'deleted'));
      final result = RuleEvaluator.evaluate([broken, rule('two', 2)], input(), targets);
      expect(result, isA<RuleNeedsReview>());
      expect((result as RuleNeedsReview).ruleId, 'one');
    });

    test('currency and inclusive magnitude bounds are required', () {
      final base = rule();
      final r = base.copyWith(
        conditions: cond(base, amount: const RuleAmountRange(currency: 'INR', minimum: 45000, maximum: 45000)),
      );
      expect(RuleEvaluator.evaluate([r], input(), targets), isA<RuleSuggested>());
      expect(RuleEvaluator.evaluate([r], input().copyWith(amount: -45000), targets), isA<RuleSuggested>());
      for (final i in [
        input().copyWith(currency: 'USD'),
        input().copyWith(amount: null),
        input().copyWith(amount: -9223372036854775808),
        input().copyWith(amount: 45001),
      ]) {
        expect(RuleEvaluator.evaluate([r], i, targets), const RuleNoMatch());
      }
    });

    test('missing merchant does not fall back to note, and disabled rules do not run', () {
      final base = rule();
      final merchant = base.copyWith(conditions: cond(base, textField: RuleTextField.merchant));
      expect(RuleEvaluator.evaluate([merchant], input(), targets), const RuleNoMatch());
      expect(RuleEvaluator.evaluate([rule().copyWith(enabled: false)], input(), targets), const RuleNoMatch());
      expect(RuleEvaluator.evaluate([rule()], input().copyWith(type: 'transfer'), targets), const RuleNoMatch());
    });

    test('matching trims and ignores case', () {
      expect(RuleEvaluator.evaluate([rule()], input().copyWith(note: '  SWIGGY  '), targets), isA<RuleSuggested>());
    });

    test('suggested account never mutates stable input', () {
      final stable = input();
      final first = rule('one', 0, const RuleActions(categoryId: 'food', accountId: 'bank'));
      final base = rule('two', 1);
      final conditional = base.copyWith(conditions: cond(base, accountId: 'dollar'));
      final result = RuleEvaluator.evaluate([first, conditional], stable, targets);
      expect(RuleEvaluator.evaluate([first, conditional], stable, targets), result);
      expect(stable.accountId, 'bank');
    });

    test('wrong-type category and cross-currency account need repair', () {
      expect(
        RuleEvaluator.evaluate([rule('one', 0, const RuleActions(categoryId: 'salary'))], input(), targets),
        isA<RuleNeedsReview>(),
      );
      expect(
        RuleEvaluator.evaluate([rule('one', 0, const RuleActions(accountId: 'dollar'))], input(), targets),
        isA<RuleNeedsReview>(),
      );
    });

    test('save rechecks rule revision, priority and current targets', () {
      final r = rule();
      final i = input();
      final suggestion = suggested(RuleEvaluator.evaluate([r], i, targets));
      expect(RuleEvaluator.validateForSave(suggestion, i, [r], targets), isEmpty);
      for (final changed in [
        <CategorisationRule>[],
        [r.copyWith(enabled: false)],
        [r.copyWith(revision: 2)],
        [rule('new', 0), r.copyWith(position: 1)],
      ]) {
        expect(RuleEvaluator.validateForSave(suggestion, i, changed, targets), isNotEmpty);
      }
      expect(RuleEvaluator.validateForSave(suggestion, i, [r], targets.copyWith(categories: {})), isNotEmpty);
    });

    test('all conditions must match, and equal priorities use the stable id', () {
      final base = rule();
      final conditional = base.copyWith(
        conditions: cond(base, accountId: 'bank', source: 'manual'),
      );
      expect(RuleEvaluator.evaluate([conditional], input(), targets), const RuleNoMatch());
      expect(RuleEvaluator.evaluate([conditional], input().copyWith(source: 'manual'), targets), isA<RuleSuggested>());
      expect(suggested(RuleEvaluator.evaluate([rule('b'), rule('a')], input(), targets)).ruleId, 'a');
    });
  });

  group('EntryRuleAdapter', () {
    const all = {RuleField.category, RuleField.account, RuleField.tags};
    const empty = EntryRuleFields(null, null, []);
    RuleSuggested suggested({
      String id = 'swiggy',
      String? category = 'food',
      String? account,
      Set<String> tags = const {},
    }) => RuleSuggested(
      RuleSuggestion(id, 3, 'Swiggy', RuleActions(categoryId: category, tagIds: tags, accountId: account)),
    );

    test('fills open fields and explains', () {
      final out = EntryRuleAdapter.apply(
        suggested(account: 'card', tags: {'usual'}),
        empty,
        all,
        const RuleDraftState(),
      );
      expect(out.fields, const EntryRuleFields('food', 'card', ['usual']));
      expect(out.filled, all);
      expect(out.state.explanation, 'From rule: Swiggy');
    });

    test('never touches fields the user chose', () {
      const current = EntryRuleFields('travel', 'bank', ['mine']);
      final out = EntryRuleAdapter.apply(suggested(account: 'card', tags: {'usual'}), current, {
        RuleField.tags,
      }, const RuleDraftState());
      expect(out.fields, const EntryRuleFields('travel', 'bank', ['mine', 'usual']));
      expect(out.filled, {RuleField.tags});
    });

    test('overrides a history fill and restores it when the match is lost', () {
      const history = EntryRuleFields('groceries', null, []);
      final applied = EntryRuleAdapter.apply(suggested(), history, all, const RuleDraftState());
      expect(applied.fields.categoryId, 'food');
      final lost = EntryRuleAdapter.apply(const RuleNoMatch(), applied.fields, all, applied.state);
      expect(lost.fields, history);
      expect(lost.state.explanation, isNull);
    });

    test('a user override after the rule sticks when the match is lost', () {
      final applied = EntryRuleAdapter.apply(suggested(), empty, all, const RuleDraftState());
      final changed = applied.fields.copyWith(categoryId: 'travel');
      final lost = EntryRuleAdapter.apply(
        const RuleNoMatch(),
        changed,
        all.difference({RuleField.category}),
        applied.state,
      );
      expect(lost.fields.categoryId, 'travel');
    });

    test('reapplying the same rule is stable', () {
      final first = EntryRuleAdapter.apply(suggested(tags: {'usual'}), empty, all, const RuleDraftState());
      final again = EntryRuleAdapter.apply(suggested(tags: {'usual'}), first.fields, all, first.state);
      expect(again, first);
    });

    test('switching rules starts from the base, not the old rule', () {
      final first = EntryRuleAdapter.apply(suggested(account: 'card'), empty, all, const RuleDraftState());
      final second = EntryRuleAdapter.apply(
        suggested(id: 'zomato', category: 'dining'),
        first.fields,
        all,
        first.state,
      );
      expect(second.fields, const EntryRuleFields('dining', null, []));
    });

    test('dismiss restores and ignores that rule for the draft', () {
      final applied = EntryRuleAdapter.apply(suggested(), empty, all, const RuleDraftState());
      final dismissed = EntryRuleAdapter.dismiss(applied.fields, all, applied.state);
      expect(dismissed.fields, empty);
      expect(EntryRuleAdapter.apply(suggested(), dismissed.fields, all, dismissed.state).fields, empty);
      expect(
        EntryRuleAdapter.apply(suggested(id: 'zomato'), dismissed.fields, all, dismissed.state).fields.categoryId,
        'food',
      );
    });

    test('needs-review fills nothing and says why', () {
      final out = EntryRuleAdapter.apply(
        const RuleNeedsReview('swiggy', 'Swiggy', ['Suggested account is unavailable.']),
        empty,
        all,
        const RuleDraftState(),
      );
      expect(out.fields, empty);
      expect(out.state.explanation, contains('Suggested account is unavailable.'));
    });

    test('state survives save and restore', () {
      final applied = EntryRuleAdapter.apply(
        suggested(account: 'card', tags: {'a', 'b'}),
        const EntryRuleFields('x', null, ['t']),
        all,
        const RuleDraftState(dismissedRuleId: 'old'),
      ).state;
      expect(RuleDraftState.fromSaveable(applied.toSaveable()), applied);
      expect(RuleDraftState.fromSaveable(const RuleDraftState().toSaveable()), const RuleDraftState());
    });

    test('input uses only the user\'s account', () {
      final input = EntryRuleAdapter.input('expense', 'Swiggy order', '', 45000, 'INR', null);
      expect(input.accountId, isNull);
      expect(input.amount, 45000);
    });
  });
}
