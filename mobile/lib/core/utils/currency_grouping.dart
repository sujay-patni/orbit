/// Currencies whose usual written form groups digits in lakhs and crores (1,23,45,678).
///
/// This is a fact about each currency, not a default currency. F8's grouping setting overrides it.
const _lakhGroupingCurrencies = {'INR'};

bool usesLakhGrouping(String currency) => _lakhGroupingCurrencies.contains(currency);
