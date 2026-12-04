import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/preconditions.dart';

/// Rules only propose fields for a new draft. They never mutate ledger rows.
class CategorisationRule {
  const CategorisationRule({
    required this.id,
    required this.name,
    this.enabled = true,
    this.position = 0,
    this.revision = 1,
    required this.conditions,
    required this.actions,
  });
  final String id, name;
  final bool enabled;
  final int position, revision;
  final RuleConditions conditions;
  final RuleActions actions;

  CategorisationRule copyWith({
    String? name,
    bool? enabled,
    int? position,
    int? revision,
    RuleConditions? conditions,
    RuleActions? actions,
  }) => CategorisationRule(
    id: id,
    name: name ?? this.name,
    enabled: enabled ?? this.enabled,
    position: position ?? this.position,
    revision: revision ?? this.revision,
    conditions: conditions ?? this.conditions,
    actions: actions ?? this.actions,
  );

  @override
  bool operator ==(Object other) =>
      other is CategorisationRule &&
      other.id == id &&
      other.name == name &&
      other.enabled == enabled &&
      other.position == position &&
      other.revision == revision &&
      other.conditions == conditions &&
      other.actions == actions;
  @override
  int get hashCode => Object.hash(id, name, enabled, position, revision, conditions, actions);
}

/// Use [code] for the stable names stored in JSON.
enum RuleTextField {
  noteOrDescription('NOTE_OR_DESCRIPTION'),
  merchant('MERCHANT');

  const RuleTextField(this.code);
  final String code;
  static RuleTextField fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown text field $c'));
}

enum RuleField {
  category('CATEGORY'),
  tags('TAGS'),
  account('ACCOUNT');

  const RuleField(this.code);
  final String code;
  static RuleField fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown field $c'));
}

class RuleAmountRange {
  const RuleAmountRange({required this.currency, this.minimum, this.maximum});
  final String currency;
  final int? minimum, maximum;
  @override
  bool operator ==(Object other) =>
      other is RuleAmountRange && other.currency == currency && other.minimum == minimum && other.maximum == maximum;
  @override
  int get hashCode => Object.hash(currency, minimum, maximum);
}

class RuleConditions {
  const RuleConditions({
    required this.type,
    required this.text,
    this.textField = RuleTextField.noteOrDescription,
    this.accountId,
    this.source,
    this.amount,
  });
  final String type, text;
  final RuleTextField textField;
  final String? accountId, source;
  final RuleAmountRange? amount;
  @override
  bool operator ==(Object other) =>
      other is RuleConditions &&
      other.type == type &&
      other.text == text &&
      other.textField == textField &&
      other.accountId == accountId &&
      other.source == source &&
      other.amount == amount;
  @override
  int get hashCode => Object.hash(type, text, textField, accountId, source, amount);
}

class RuleActions {
  const RuleActions({this.categoryId, this.tagIds = const {}, this.accountId});
  final String? categoryId;
  final Set<String> tagIds;
  final String? accountId;
  @override
  bool operator ==(Object other) =>
      other is RuleActions &&
      other.categoryId == categoryId &&
      other.accountId == accountId &&
      other.tagIds.length == tagIds.length &&
      other.tagIds.containsAll(tagIds);
  @override
  int get hashCode => Object.hash(categoryId, accountId, Object.hashAllUnordered(tagIds));
}

/// Input captured BEFORE applying any rule outputs. Never feed a suggested account back into this.
class RuleInput {
  const RuleInput({
    required this.type,
    required this.note,
    this.description = '',
    this.merchant,
    this.source,
    this.accountId,
    this.amount,
    this.currency,
    this.protectedFields = const {},
    this.sourceAccountFixed = false,
  });
  final String type, note, description;
  final String? merchant, source, accountId;
  final int? amount;
  final String? currency;
  final Set<RuleField> protectedFields;
  final bool sourceAccountFixed;

  RuleInput copyWith({
    String? type,
    String? note,
    Object? accountId = _absent,
    Object? amount = _absent,
    Object? currency = _absent,
    Object? source = _absent,
    Set<RuleField>? protectedFields,
    bool? sourceAccountFixed,
  }) => RuleInput(
    type: type ?? this.type,
    note: note ?? this.note,
    description: description,
    merchant: merchant,
    source: source == _absent ? this.source : source as String?,
    accountId: accountId == _absent ? this.accountId : accountId as String?,
    amount: amount == _absent ? this.amount : amount as int?,
    currency: currency == _absent ? this.currency : currency as String?,
    protectedFields: protectedFields ?? this.protectedFields,
    sourceAccountFixed: sourceAccountFixed ?? this.sourceAccountFixed,
  );
}

const _absent = Object();

class RuleAccount {
  const RuleAccount(this.currency, {this.available = true});
  final String currency;
  final bool available;
}

class RuleCategory {
  const RuleCategory(this.type, {this.available = true});
  final String type;
  final bool available;
}

class RuleTargets {
  const RuleTargets({required this.accounts, required this.categories, required this.tags});
  final Map<String, RuleAccount> accounts;
  final Map<String, RuleCategory> categories;
  final Set<String> tags;

  RuleTargets copyWith({
    Map<String, RuleAccount>? accounts,
    Map<String, RuleCategory>? categories,
    Set<String>? tags,
  }) => RuleTargets(
    accounts: accounts ?? this.accounts,
    categories: categories ?? this.categories,
    tags: tags ?? this.tags,
  );
}

class RuleSuggestion {
  const RuleSuggestion(this.ruleId, this.ruleRevision, this.ruleName, this.actions);
  final String ruleId;
  final int ruleRevision;
  final String ruleName;
  final RuleActions actions;
  @override
  bool operator ==(Object other) =>
      other is RuleSuggestion &&
      other.ruleId == ruleId &&
      other.ruleRevision == ruleRevision &&
      other.ruleName == ruleName &&
      other.actions == actions;
  @override
  int get hashCode => Object.hash(ruleId, ruleRevision, ruleName, actions);
}

sealed class RuleEvaluation {
  const RuleEvaluation();
}

class RuleNoMatch extends RuleEvaluation {
  const RuleNoMatch();
  @override
  bool operator ==(Object other) => other is RuleNoMatch;
  @override
  int get hashCode => 0;
}

class RuleSuggested extends RuleEvaluation {
  const RuleSuggested(this.suggestion);
  final RuleSuggestion suggestion;
  @override
  bool operator ==(Object other) => other is RuleSuggested && other.suggestion == suggestion;
  @override
  int get hashCode => suggestion.hashCode;
}

/// The winning rule needs repair; never silently substitute a lower-priority rule.
class RuleNeedsReview extends RuleEvaluation {
  const RuleNeedsReview(this.ruleId, this.ruleName, this.issues);
  final String ruleId, ruleName;
  final List<String> issues;
}

bool _blank(String s) => s.trim().isEmpty;

abstract final class RuleValidation {
  static void validate(CategorisationRule rule) {
    require(!_blank(rule.id), 'Missing rule ID.');
    require(
      rule.name == rule.name.trim() && rule.name.isNotEmpty && rule.name.length <= 80,
      'Use a rule name of 1–80 characters.',
    );
    require(rule.position >= 0 && rule.revision > 0, 'Invalid rule order or revision.');
    final c = rule.conditions;
    require(c.type == 'income' || c.type == 'expense', 'Rules support income and expense drafts.');
    require(
      c.text == c.text.trim() && c.text.isNotEmpty && c.text.length <= 200,
      'Enter matching text of 1–200 characters.',
    );
    require(c.accountId == null || !_blank(c.accountId!), 'Invalid condition account.');
    require(c.source == null || !_blank(c.source!), 'Invalid source.');
    final r = c.amount;
    if (r != null) {
      require(!_blank(r.currency) && r.currency == r.currency.trim(), 'Choose the amount currency.');
      require(r.minimum != null || r.maximum != null, 'Enter an amount limit.');
      require(r.minimum == null || r.minimum! >= 0, 'Minimum must be non-negative.');
      require(r.maximum == null || r.maximum! >= 0, 'Maximum must be non-negative.');
      require(r.minimum == null || r.maximum == null || r.minimum! <= r.maximum!, 'Minimum exceeds maximum.');
    }
    final a = rule.actions;
    require(a.categoryId == null || !_blank(a.categoryId!), 'Invalid category.');
    require(a.accountId == null || !_blank(a.accountId!), 'Invalid action account.');
    require(a.tagIds.every((t) => !_blank(t) && !t.contains(',')), 'Invalid tag.');
    require(a.categoryId != null || a.accountId != null || a.tagIds.isNotEmpty, 'Choose at least one suggestion.');
  }

  static List<String> targetIssues(CategorisationRule rule, RuleInput input, RuleTargets targets) {
    final out = <String>[];
    final condAccount = rule.conditions.accountId;
    if (condAccount != null && targets.accounts[condAccount]?.available != true) {
      out.add('Matching account is unavailable.');
    }
    final cat = rule.actions.categoryId;
    if (cat != null) {
      final category = targets.categories[cat];
      if (category == null || !category.available || category.type != input.type) {
        out.add('Suggested category is unavailable for this transaction type.');
      }
    }
    final acct = rule.actions.accountId;
    if (acct != null) {
      final account = targets.accounts[acct];
      if (account == null || !account.available) {
        out.add('Suggested account is unavailable.');
      } else if (input.currency != null && account.currency != input.currency) {
        out.add('Suggested account uses a different currency.');
      } else if (input.currency == null) {
        out.add('Choose a currency before using the account suggestion.');
      }
    }
    if (!targets.tags.containsAll(rule.actions.tagIds)) out.add('A suggested tag is unavailable.');
    return out;
  }
}

const _minLong = -9223372036854775808;

abstract final class RuleEvaluator {
  /// Called inside the existing submit mutation boundary, alongside dataset/reference validation.
  static List<String> validateForSave(
    RuleSuggestion suggestion,
    RuleInput stableInput,
    List<CategorisationRule> currentRules,
    RuleTargets currentTargets,
  ) {
    final evaluated = evaluate(currentRules, stableInput, currentTargets);
    if (evaluated is RuleNeedsReview) return evaluated.issues;
    if (evaluated is! RuleSuggested || evaluated.suggestion != suggestion) {
      return const ['Rule suggestions changed. Review your entry before saving.'];
    }
    return const [];
  }

  static RuleEvaluation evaluate(List<CategorisationRule> rules, RuleInput input, RuleTargets targets) {
    if (input.type != 'income' && input.type != 'expense') return const RuleNoMatch();
    final ordered = sortedStable(rules, (a, b) {
      final c = a.position.compareTo(b.position);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    for (final rule in ordered) {
      if (!rule.enabled) continue;
      try {
        RuleValidation.validate(rule);
      } on RuleViolation {
        return RuleNeedsReview(rule.id, rule.name, const ['This rule is damaged; edit or disable it.']);
      }
      if (!_matches(rule.conditions, input)) continue;
      final issues = RuleValidation.targetIssues(rule, input, targets);
      if (issues.isNotEmpty) return RuleNeedsReview(rule.id, rule.name, issues);
      final a = rule.actions;
      final p = input.protectedFields;
      return RuleSuggested(
        RuleSuggestion(
          rule.id,
          rule.revision,
          rule.name,
          RuleActions(
            categoryId: p.contains(RuleField.category) ? null : a.categoryId,
            tagIds: p.contains(RuleField.tags) ? const {} : a.tagIds,
            accountId: p.contains(RuleField.account) || input.sourceAccountFixed ? null : a.accountId,
          ),
        ),
      );
    }
    return const RuleNoMatch();
  }

  /// Exact source, or the family code `capture` for any `capture:<provider>` (F1, PLAN 8.6).
  static bool sourceMatches(String condition, String? input) =>
      condition == input || (condition == captureSource && (input?.startsWith('$captureSource:') ?? false));

  static const captureSource = 'capture';

  static bool _matches(RuleConditions c, RuleInput input) {
    if (c.type != input.type ||
        (c.accountId != null && c.accountId != input.accountId) ||
        (c.source != null && !sourceMatches(c.source!, input.source))) {
      return false;
    }
    final needle = _normalized(c.text);
    final texts = switch (c.textField) {
      RuleTextField.noteOrDescription => [input.note, input.description],
      RuleTextField.merchant => [?input.merchant],
    };
    if (!texts.any((t) => _normalized(t).contains(needle))) return false;
    final range = c.amount;
    if (range != null) {
      final signed = input.amount;
      if (signed == null) return false;
      // Amount bounds describe magnitude; never overflow on Long.MIN_VALUE.
      if (input.currency != range.currency || signed == _minLong) return false;
      final amount = signed < 0 ? -signed : signed;
      if ((range.minimum != null && amount < range.minimum!) || (range.maximum != null && amount > range.maximum!)) {
        return false;
      }
    }
    return true;
  }

  static String _normalized(String text) => text.trim().toLowerCase();
}
