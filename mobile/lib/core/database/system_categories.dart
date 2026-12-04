/// Reserved ledger category IDs. An opening balance is marked by its category ID.
abstract final class SystemCategories {
  static const unaccountedIncome = 'orbit.unaccounted.income';
  static const unaccountedExpense = 'orbit.unaccounted.expense';
  static const openingIncome = 'orbit.opening.income';
  static const openingExpense = 'orbit.opening.expense';

  static const definitions = {
    unaccountedIncome: (name: 'Unaccounted', type: 'income'),
    unaccountedExpense: (name: 'Unaccounted', type: 'expense'),
    openingIncome: (name: 'Opening balance', type: 'income'),
    openingExpense: (name: 'Opening balance', type: 'expense'),
  };

  static bool contains(String? id) => definitions.containsKey(id);
  static bool isOpening(String? id) => id == openingIncome || id == openingExpense;

  static String forAdjustment(String type, {required bool opening}) => switch (type) {
    'income' => opening ? openingIncome : unaccountedIncome,
    'expense' => opening ? openingExpense : unaccountedExpense,
    _ => throw ArgumentError.value(type, 'type', 'Expected an income or expense'),
  };
}
