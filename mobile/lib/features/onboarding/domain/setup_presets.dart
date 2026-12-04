/// First-run presets (F8 PLAN §2.3): synthetic and region-neutral, reviewed in Git. No brand, bank or
/// country names. Kept as plain data so contributors can review the lists without reading screen code.
library;

import 'package:orbit/shared/ledger/domain/models.dart';

/// A currency setup can offer: ISO code, English name, the symbol Orbit shows.
typedef CurrencyChoice = ({String code, String name, String symbol});

const List<CurrencyChoice> currencyChoices = [
  (code: 'AED', name: 'UAE Dirham', symbol: 'AED '),
  (code: 'AUD', name: 'Australian Dollar', symbol: r'A$'),
  (code: 'BRL', name: 'Brazilian Real', symbol: r'R$'),
  (code: 'CAD', name: 'Canadian Dollar', symbol: r'C$'),
  (code: 'CHF', name: 'Swiss Franc', symbol: 'CHF '),
  (code: 'CNY', name: 'Chinese Yuan', symbol: 'CN¥'),
  (code: 'EUR', name: 'Euro', symbol: '€'),
  (code: 'GBP', name: 'British Pound', symbol: '£'),
  (code: 'HKD', name: 'Hong Kong Dollar', symbol: r'HK$'),
  (code: 'IDR', name: 'Indonesian Rupiah', symbol: 'Rp'),
  (code: 'INR', name: 'Indian Rupee', symbol: '₹'),
  (code: 'MXN', name: 'Mexican Peso', symbol: r'MX$'),
  (code: 'MYR', name: 'Malaysian Ringgit', symbol: 'RM'),
  (code: 'NZD', name: 'New Zealand Dollar', symbol: r'NZ$'),
  (code: 'PHP', name: 'Philippine Peso', symbol: '₱'),
  (code: 'PKR', name: 'Pakistani Rupee', symbol: 'Rs '),
  (code: 'SAR', name: 'Saudi Riyal', symbol: 'SAR '),
  (code: 'SEK', name: 'Swedish Krona', symbol: 'SEK '),
  (code: 'SGD', name: 'Singapore Dollar', symbol: r'S$'),
  (code: 'THB', name: 'Thai Baht', symbol: '฿'),
  (code: 'USD', name: 'US Dollar', symbol: r'$'),
  (code: 'ZAR', name: 'South African Rand', symbol: 'R '),
];

/// Every currency above has two decimals (0- and 3-decimal currencies are a known 0.6 limit, R1 ruling).
CurrencyChoice? currencyChoice(String code) => currencyChoices.where((c) => c.code == code).firstOrNull;

/// The device region's currency, for the suggestion on the currency step (D1). Null when unknown.
String? currencyForRegion(String? countryCode) => switch (countryCode?.toUpperCase()) {
  'AE' => 'AED',
  'AU' => 'AUD',
  'BR' => 'BRL',
  'CA' => 'CAD',
  'CH' => 'CHF',
  'CN' => 'CNY',
  'AT' || 'BE' || 'DE' || 'ES' || 'FI' || 'FR' || 'GR' || 'IE' || 'IT' || 'LU' || 'NL' || 'PT' => 'EUR',
  'GB' => 'GBP',
  'HK' => 'HKD',
  'ID' => 'IDR',
  'IN' => 'INR',
  'MX' => 'MXN',
  'MY' => 'MYR',
  'NZ' => 'NZD',
  'PH' => 'PHP',
  'PK' => 'PKR',
  'SA' => 'SAR',
  'SE' => 'SEK',
  'SG' => 'SGD',
  'TH' => 'THB',
  'US' => 'USD',
  'ZA' => 'ZAR',
  _ => null,
};

/// One account preset: its group kind, the group's name, the account's suggested name.
typedef AccountPreset = ({String kind, String groupName, String name, bool byDefault});

/// Only the five account types Orbit offers (0.6 F4 PLAN §18.12, §18.15: "Only these 5"); Shared accounts are
/// set up from People, so setup offers the other four.
const List<AccountPreset> accountPresets = [
  (kind: GroupKind.bank, groupName: 'Accounts', name: 'Bank account', byDefault: true),
  (kind: GroupKind.cash, groupName: 'Cash', name: 'Cash', byDefault: true),
  (kind: GroupKind.card, groupName: 'Cards', name: 'Credit card', byDefault: false),
  (kind: GroupKind.investment, groupName: 'Investments', name: 'Investment account', byDefault: false),
];

/// The group setup creates for [kind]: the preset's name, else the name Add account offers for it.
String groupNameFor(String kind) =>
    accountPresets.where((p) => p.kind == kind).firstOrNull?.groupName ??
    GroupKind.choices.where((c) => c.$1 == kind).firstOrNull?.$2 ??
    'Accounts';

/// A category tree: top-level name → sub-category names.
typedef CategoryTree = List<(String, List<String>)>;

enum CategorySet { starter, detailed, none }

const CategoryTree starterExpense = [
  ('Food', ['Groceries', 'Eating out']),
  ('Home', ['Rent', 'Utilities']),
  ('Transport', []),
  ('Health', []),
  ('Shopping', []),
  ('Entertainment', []),
  ('Education', []),
  ('Travel', []),
  ('Gifts', []),
  ('Other', []),
];

const CategoryTree starterIncome = [('Salary', []), ('Business', []), ('Interest', []), ('Other', [])];

const CategoryTree detailedExpense = [
  ('Food', ['Groceries', 'Eating out', 'Coffee & snacks', 'Delivery']),
  ('Home', ['Rent', 'Mortgage', 'Utilities', 'Internet & phone', 'Repairs', 'Furniture']),
  ('Transport', ['Fuel', 'Public transport', 'Taxi', 'Parking', 'Vehicle service']),
  ('Health', ['Doctor', 'Medicine', 'Insurance', 'Fitness']),
  ('Shopping', ['Clothes', 'Electronics', 'Household']),
  ('Entertainment', ['Streaming', 'Events', 'Hobbies']),
  ('Education', ['Fees', 'Books', 'Courses']),
  ('Travel', ['Flights', 'Stays', 'Activities']),
  ('Family', ['Children', 'Pets', 'Care']),
  ('Gifts & giving', ['Gifts', 'Donations']),
  ('Personal care', []),
  ('Fees & charges', []),
  ('Taxes', []),
  ('Other', []),
];

const CategoryTree detailedIncome = [
  ('Salary', ['Bonus']),
  ('Business', []),
  ('Interest', []),
  ('Dividends', []),
  ('Rent received', []),
  ('Refunds', []),
  ('Gifts received', []),
  ('Other', []),
];

(CategoryTree, CategoryTree) categoryTrees(CategorySet set) => switch (set) {
  CategorySet.starter => (starterExpense, starterIncome),
  CategorySet.detailed => (detailedExpense, detailedIncome),
  CategorySet.none => (const <(String, List<String>)>[], const <(String, List<String>)>[]),
};
