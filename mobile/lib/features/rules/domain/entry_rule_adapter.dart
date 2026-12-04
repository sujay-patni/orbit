import 'package:orbit/features/rules/domain/categorisation_rule.dart';

/// The draft fields a rule may fill. Tag IDs keep the editor's order.
class EntryRuleFields {
  const EntryRuleFields(this.categoryId, this.accountId, this.tagIds);
  final String? categoryId, accountId;
  final List<String> tagIds;

  EntryRuleFields copyWith({String? categoryId, String? accountId, List<String>? tagIds}) =>
      EntryRuleFields(categoryId ?? this.categoryId, accountId ?? this.accountId, tagIds ?? this.tagIds);

  @override
  bool operator ==(Object other) =>
      other is EntryRuleFields &&
      other.categoryId == categoryId &&
      other.accountId == accountId &&
      other.tagIds.length == tagIds.length &&
      Iterable<int>.generate(tagIds.length).every((i) => other.tagIds[i] == tagIds[i]);
  @override
  int get hashCode => Object.hash(categoryId, accountId, Object.hashAll(tagIds));
}

/// Per-draft rule state. [base] holds the values a rule replaced, so a lost match or a dismissal can
/// put them back.
class RuleDraftState {
  const RuleDraftState({
    this.ruleId,
    this.ruleRevision = 0,
    this.ruleName = '',
    this.filled = const {},
    this.base,
    this.dismissedRuleId,
    this.needsReview,
  });
  final String? ruleId;
  final int ruleRevision;
  final String ruleName;
  final Set<RuleField> filled;
  final EntryRuleFields? base;
  final String? dismissedRuleId;
  final String? needsReview;

  /// One line for the editor: "From rule: Swiggy", or why the winning rule could not suggest.
  String? get explanation => needsReview ?? (filled.isNotEmpty ? 'From rule: $ruleName' : null);

  RuleDraftState copyWith({
    String? ruleId,
    int? ruleRevision,
    String? ruleName,
    Set<RuleField>? filled,
    EntryRuleFields? base,
    String? needsReview,
  }) => RuleDraftState(
    ruleId: ruleId ?? this.ruleId,
    ruleRevision: ruleRevision ?? this.ruleRevision,
    ruleName: ruleName ?? this.ruleName,
    filled: filled ?? this.filled,
    base: base ?? this.base,
    dismissedRuleId: dismissedRuleId,
    needsReview: needsReview ?? this.needsReview,
  );

  List<String?> toSaveable() => [
    ruleId,
    ruleRevision.toString(),
    ruleName,
    filled.map((f) => f.code).join(','),
    base?.categoryId,
    base?.accountId,
    base?.tagIds.join(','),
    base == null ? '0' : '1',
    dismissedRuleId,
    needsReview,
  ];

  static RuleDraftState fromSaveable(List<String?> v) => RuleDraftState(
    ruleId: v[0],
    ruleRevision: int.parse(v[1]!),
    ruleName: v[2]!,
    filled: v[3]!.split(',').where((s) => s.isNotEmpty).map(RuleField.fromCode).toSet(),
    base: v[7] == '1' ? EntryRuleFields(v[4], v[5], (v[6] ?? '').split(',').where((s) => s.isNotEmpty).toList()) : null,
    dismissedRuleId: v[8],
    needsReview: v[9],
  );

  @override
  bool operator ==(Object other) =>
      other is RuleDraftState &&
      other.ruleId == ruleId &&
      other.ruleRevision == ruleRevision &&
      other.ruleName == ruleName &&
      other.filled.length == filled.length &&
      other.filled.containsAll(filled) &&
      other.base == base &&
      other.dismissedRuleId == dismissedRuleId &&
      other.needsReview == needsReview;
  @override
  int get hashCode =>
      Object.hash(ruleId, ruleRevision, ruleName, Object.hashAllUnordered(filled), base, dismissedRuleId, needsReview);
}

class EntryRuleOutcome {
  const EntryRuleOutcome(this.fields, this.state);
  final EntryRuleFields fields;
  final RuleDraftState state;

  /// Fields the editor should mark as filled by a rule.
  Set<RuleField> get filled => state.filled;

  @override
  bool operator ==(Object other) => other is EntryRuleOutcome && other.fields == fields && other.state == state;
  @override
  int get hashCode => Object.hash(fields, state);
}

/// Applies the winning rule to a new-entry draft. Pure: the editor supplies stable inputs and which
/// fields are still open to suggestions; everything the user chose stays.
abstract final class EntryRuleAdapter {
  /// Matching uses only the user's own inputs. A rule-filled or history-filled account is never fed back in.
  /// [merchant] / [source]: a prefill's rule hints (F1 capture: the payee as written and `capture:<provider>`),
  /// so merchant- and source-conditioned rules match a captured payment opened in the editor.
  static RuleInput input(
    String type,
    String note,
    String description,
    int? amountMinor,
    String? currency,
    String? userAccountId, {
    String? merchant,
    String? source,
  }) => RuleInput(
    type: type,
    note: note,
    description: description,
    merchant: merchant,
    source: source,
    accountId: userAccountId,
    amount: amountMinor,
    currency: currency,
  );

  static EntryRuleOutcome apply(
    RuleEvaluation evaluation,
    EntryRuleFields current,
    Set<RuleField> open,
    RuleDraftState state,
  ) {
    // A field the user has since changed is theirs now: keep it and forget the rule's claim on it.
    final stillFilled = state.filled.intersection(open);
    final reverted = _revert(current, stillFilled, state.base);
    final cleared = RuleDraftState(dismissedRuleId: state.dismissedRuleId);
    switch (evaluation) {
      case RuleNoMatch():
        return EntryRuleOutcome(reverted, cleared);
      case RuleNeedsReview(:final ruleId, :final ruleName, :final issues):
        return EntryRuleOutcome(
          reverted,
          cleared.copyWith(
            ruleId: ruleId,
            ruleName: ruleName,
            needsReview: 'Rule $ruleName needs review: ${issues.join(' ')}',
          ),
        );
      case RuleSuggested(:final suggestion):
        final s = suggestion;
        if (s.ruleId == state.dismissedRuleId) return EntryRuleOutcome(reverted, cleared);
        final a = s.actions;
        final filled = <RuleField>{
          if (a.categoryId != null && open.contains(RuleField.category)) RuleField.category,
          if (a.accountId != null && open.contains(RuleField.account)) RuleField.account,
          if (a.tagIds.isNotEmpty && open.contains(RuleField.tags) && !reverted.tagIds.toSet().containsAll(a.tagIds))
            RuleField.tags,
        };
        final sortedTags = a.tagIds.toList()..sort();
        final fields = EntryRuleFields(
          filled.contains(RuleField.category) ? a.categoryId : reverted.categoryId,
          filled.contains(RuleField.account) ? a.accountId : reverted.accountId,
          filled.contains(RuleField.tags)
              ? [...reverted.tagIds, ...sortedTags.where((t) => !reverted.tagIds.contains(t))]
              : reverted.tagIds,
        );
        return EntryRuleOutcome(
          fields,
          RuleDraftState(
            ruleId: s.ruleId,
            ruleRevision: s.ruleRevision,
            ruleName: s.ruleName,
            filled: filled,
            base: filled.isNotEmpty ? reverted : null,
            dismissedRuleId: state.dismissedRuleId,
          ),
        );
    }
  }

  /// Puts back what the rule replaced and ignores that rule for the rest of this draft.
  static EntryRuleOutcome dismiss(EntryRuleFields current, Set<RuleField> open, RuleDraftState state) =>
      EntryRuleOutcome(
        _revert(current, state.filled.intersection(open), state.base),
        RuleDraftState(dismissedRuleId: state.ruleId ?? state.dismissedRuleId),
      );

  static EntryRuleFields _revert(EntryRuleFields current, Set<RuleField> fields, EntryRuleFields? base) {
    if (base == null || fields.isEmpty) return current;
    return EntryRuleFields(
      fields.contains(RuleField.category) ? base.categoryId : current.categoryId,
      fields.contains(RuleField.account) ? base.accountId : current.accountId,
      fields.contains(RuleField.tags) ? base.tagIds : current.tagIds,
    );
  }
}
