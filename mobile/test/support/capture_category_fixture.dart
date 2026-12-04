import 'package:orbit/features/rules/data/rule_store.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import 'ledger_fixture.dart';

/// Supply the categorisation rules that make these synthetic merchants eligible for one-tap approval.
Future<void> categoriseCapturedMerchants(TestLedger ledger, Iterable<String> merchants) async {
  final rules = RuleStore(ledger.runtime, expectedDatasetGeneration: ledger.runtime.datasetGeneration.value);
  for (final merchant in merchants) {
    await rules.save(
      CategorisationRule(
        id: 'capture-fixture-$merchant',
        name: 'Categorise $merchant',
        conditions: RuleConditions(
          type: TxType.expense,
          text: merchant,
          textField: RuleTextField.merchant,
          source: 'capture',
        ),
        actions: RuleActions(categoryId: Fx.food.id),
      ),
      null,
    );
  }
}
