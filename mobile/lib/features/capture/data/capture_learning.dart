/// "Use this next time" (F1 phase C, PLAN 2.5 and 8.6). After you correct a captured payment in the editor,
/// Orbit offers a normal rule: this merchant, from this source, gets the category you chose. The rule is
/// saved through `RulesRepository.save` like any other; nothing here is trusted. Trust is a separate switch
/// in Capture settings.
library;

import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/data/capture_matcher.dart';
import 'package:orbit/features/capture/data/capture_proposer.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/rules/rules.dart'
    show CategorisationRule, RuleActions, RuleCodec, RuleConditions, RuleTextField, RulesModule, RulesRepository;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart' show newId;

/// What the offer would create: payments to [merchant] from [source] of [type] get [categoryId].
class LearnSuggestion {
  const LearnSuggestion({required this.merchant, required this.source, required this.type, required this.categoryId});
  final String merchant, source, type, categoryId;
}

abstract final class CaptureLearning {
  /// An offer when the saved entry's category differs from the one Orbit proposed. None when a rule already
  /// matched (a new rule would sit below it and never apply: edit that rule instead), for transfers, refunds
  /// and reversals, without a category, or when the merchant text is too generic to be a rule.
  static LearnSuggestion? suggest(CaptureItem item, CaptureProposal proposed, Tx saved) {
    final p = item.payment;
    final merchant = p.counterparty?.trim() ?? '';
    final category = saved.categoryId;
    if (proposed.rule != null ||
        category == null ||
        SystemCategories.contains(category) ||
        category == proposed.categoryId) {
      return null;
    }
    if (p.kind != PaymentKind.expense && p.kind != PaymentKind.income) return null;
    if (saved.type != TxType.expense && saved.type != TxType.income) return null;
    if (merchant.length > 200 || !CaptureProposer.usableRuleText(merchant)) return null;
    return LearnSuggestion(
      merchant: merchant,
      source: CaptureProposer.ruleSource(p),
      type: saved.type == TxType.income ? 'income' : 'expense',
      categoryId: category,
    );
  }

  /// The rule for [s]. Its name is the merchant, made unique against [takenNames] (case-insensitive).
  static CategorisationRule rule(LearnSuggestion s, {required String id, required Iterable<String> takenNames}) {
    final taken = {for (final n in takenNames) n.toLowerCase()};
    final base = s.merchant.length > 70 ? s.merchant.substring(0, 70).trim() : s.merchant;
    var name = base;
    for (var n = 2; taken.contains(name.toLowerCase()); n++) {
      name = '$base ($n)';
    }
    return CategorisationRule(
      id: id,
      name: name,
      conditions: RuleConditions(type: s.type, text: s.merchant, textField: RuleTextField.merchant, source: s.source),
      actions: RuleActions(categoryId: s.categoryId),
    );
  }
}

/// Reads what Review saved and creates the rule on request.
class CaptureLearner {
  CaptureLearner(this.store, this.repository, this.rules, {String Function()? ids}) : _ids = ids ?? newId;
  final LedgerStore store;
  final CaptureRepository repository;
  final RulesRepository rules;
  final String Function() _ids;

  /// The rule proposal for [item] as it stands now (call before Review opens the editor).
  Future<CaptureProposal> proposal(CaptureItem item) async {
    final db = store.runtime.db;
    final ledger = await OrbitDao(db).snapshot();
    final all = RuleCodec.decodeRows({for (final r in await db.select(db.categorisationRules).get()) r.id: r.ruleJson});
    final purchase = ledger.txs.where((t) => t.id == item.match.refundOf).firstOrNull;
    return CaptureProposer.propose(item, rules: all, targets: RulesModule.targets(ledger), purchase: purchase);
  }

  /// After Review: the offer, if the item was saved through the editor and its category was corrected.
  Future<LearnSuggestion?> afterReview(CaptureItem item, CaptureProposal before) async {
    final now = await repository.item(item.id);
    if (now == null || now.state != ItemState.saved) return null;
    final linked = await store.sourceEntries(CaptureApprovals.sourceKind, item.paymentKey);
    final ids = [
      for (final (id, state) in linked?.$2 ?? const [])
        if (state == SourceEntryState.active) id,
    ];
    if (ids.length != 1) return null;
    final saved = (await OrbitDao(store.runtime.db).snapshot()).txs.where((t) => t.id == ids.single).firstOrNull;
    return saved == null ? null : CaptureLearning.suggest(item, before, saved);
  }

  /// The category's name for the offer ("gets Food").
  String categoryName(String id) => store.state.categoryById[id]?.name ?? 'this category';

  Future<CategorisationRule> create(LearnSuggestion s) async {
    final existing = await rules.rules.first;
    return rules.save(CaptureLearning.rule(s, id: _ids(), takenNames: existing.map((r) => r.name)), null);
  }
}
