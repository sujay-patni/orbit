/// Indian market rules (F8 PLAN §5.1c). Investments and trading follow Indian exchanges, so their
/// ledgers are in rupees whatever the person's base currency is. This is the one place that says so;
/// everywhere else uses the person's base currency.
abstract final class IndiaMarket {
  static const currency = 'INR';
}
