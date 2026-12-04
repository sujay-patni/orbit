import 'package:orbit/features/rules/domain/categorisation_rule.dart';

/// Rule repositories use the shared restore boundary.
abstract interface class RulesRepository {
  Stream<List<CategorisationRule>> get rules;
  Future<CategorisationRule> save(
    CategorisationRule rule,
    int? expectedRevision,
  );
  Future<void> delete(String id, int expectedRevision);
  Future<void> reorder(List<String> ids, Map<String, int> expectedRevisions);
}
