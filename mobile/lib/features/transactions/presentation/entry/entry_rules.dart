// F3: categorisation rules for a new entry, moved out of the 0.5 screen unchanged. Rules suggest category,
// account and tags only for fields the user has not chosen; Dismiss or a lost match puts the earlier values back.
import 'package:orbit/features/rules/rules.dart'
    show
        CategorisationRule,
        EntryRuleAdapter,
        EntryRuleFields,
        EntryRuleOutcome,
        RuleAccount,
        RuleCategory,
        RuleDraftState,
        RuleEvaluator,
        RuleField,
        RuleNoMatch,
        RuleTargets;
import 'package:orbit/shared/ledger/domain/entry_draft.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';

/// The source of a draft value.
enum EntryChoiceOrigin {
  defaultValue,
  history,
  preset,
  bookmark,
  explicit,

  /// Filled by a categorisation rule; a later rule or a lost match may replace or undo it.
  rule;

  bool get acceptsSuggestion => this == defaultValue || this == history || this == rule;
}

/// The rule claims on one draft. [origins] is the controller's map, shared by reference.
class EntryRuleBinding {
  EntryRuleBinding(this.origins);

  Map<String, EntryChoiceOrigin> origins;
  List<CategorisationRule> rules = const [];
  RuleDraftState state = const RuleDraftState();
  Map<String, EntryChoiceOrigin> base = {};

  static const _fieldKey = {RuleField.category: 'category', RuleField.account: 'account', RuleField.tags: 'tags'};

  Set<RuleField> _openFields() => {
    for (final f in RuleField.values)
      if (origins[_fieldKey[f]]!.acceptsSuggestion) f,
  };

  EntryRuleFields _fields(EntryDraft d) =>
      EntryRuleFields(d.categoryId, d.accountId, d.tags.split(',').where((t) => t.isNotEmpty).toList());

  void _apply(EntryDraft d, EntryRuleOutcome out) {
    final before = state.filled;
    // Undone fills get their earlier origin back; new fills remember it.
    for (final f in before.difference(out.filled)) {
      if (origins[_fieldKey[f]] == EntryChoiceOrigin.rule) {
        origins[_fieldKey[f]!] = base.remove(f.code) ?? EntryChoiceOrigin.defaultValue;
      }
    }
    for (final f in out.filled) {
      if (origins[_fieldKey[f]] != EntryChoiceOrigin.rule) {
        base[f.code] = origins[_fieldKey[f]]!;
        origins[_fieldKey[f]!] = EntryChoiceOrigin.rule;
      }
    }
    d.categoryId = out.fields.categoryId;
    d.accountId = out.fields.accountId;
    d.tags = out.fields.tagIds.join(',');
    state = out.state;
  }

  /// The editor's fields were replaced: drop rule claims, first undoing their fills when [undoFills].
  void reset(EntryDraft d, {bool undoFills = false}) {
    if (undoFills) _apply(d, EntryRuleAdapter.apply(const RuleNoMatch(), _fields(d), _openFields(), state));
    for (final f in RuleField.values) {
      if (origins[_fieldKey[f]] == EntryChoiceOrigin.rule) origins[_fieldKey[f]!] = EntryChoiceOrigin.defaultValue;
    }
    state = const RuleDraftState();
    base = {};
  }

  /// Dismiss: undo what the matching rule filled.
  void dismiss(EntryDraft d) => _apply(d, EntryRuleAdapter.dismiss(_fields(d), _openFields(), state));

  RuleTargets _targets(LedgerView s) => RuleTargets(
    accounts: {for (final a in s.accounts) a.id: RuleAccount(a.currency, available: !a.deleted && !a.hidden)},
    categories: {for (final c in s.categories) c.id: RuleCategory(c.type, available: !c.archived && !c.isSystem)},
    tags: {for (final t in s.tags) t.id},
  );

  /// Re-evaluates the rules; true when the draft changed.
  bool run(EntryDraft d, LedgerView s, int? amountMinor, {String? merchant, String? source}) {
    // Rules match on the user's own inputs only; a rule- or history-filled account never feeds back in.
    final origin = origins['account']!;
    final ruleAccount =
        origin == EntryChoiceOrigin.preset ||
            origin == EntryChoiceOrigin.bookmark ||
            origin == EntryChoiceOrigin.explicit
        ? d.accountId
        : null;
    final currency =
        d.currency ?? (ruleAccount == null ? null : s.accountById[ruleAccount]?.currency) ?? s.mainCurrency;
    final input = EntryRuleAdapter.input(
      d.type,
      d.note,
      d.description,
      amountMinor,
      currency,
      ruleAccount,
      merchant: merchant,
      source: source,
    );
    final out = EntryRuleAdapter.apply(
      RuleEvaluator.evaluate(rules, input, _targets(s)),
      _fields(d),
      _openFields(),
      state,
    );
    if (out.fields == _fields(d) && out.state == state) return false;
    _apply(d, out);
    return true;
  }
}
