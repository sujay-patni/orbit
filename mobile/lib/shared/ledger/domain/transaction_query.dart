import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/shared/ledger/domain/amount_calculator.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

/// The mode is persisted: loading a preset must never reinterpret OR as AND.
enum SelectionMode {
  allCriteria('ALL_CRITERIA'),
  anyAccountOrCategory('ANY_ACCOUNT_OR_CATEGORY');

  const SelectionMode(this.code);
  final String code;
  static SelectionMode fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown selection mode $c'));
}

class AmountRange {
  const AmountRange({required this.currency, this.minimum, this.maximum});
  final String currency;
  final int? minimum, maximum;
  @override
  bool operator ==(Object other) =>
      other is AmountRange && other.currency == currency && other.minimum == minimum && other.maximum == maximum;
  @override
  int get hashCode => Object.hash(currency, minimum, maximum);
}

class TransactionQuery {
  const TransactionQuery({
    this.text = '',
    this.accounts = const {},
    this.categories = const {},
    this.tags = const {},
    this.types = const {},
    this.start,
    this.end,
    this.amount,
    this.selectionMode = SelectionMode.allCriteria,
  });
  final String text;
  final Set<String> accounts, categories, tags, types;
  final LocalDate? start, end;
  final AmountRange? amount;
  final SelectionMode selectionMode;

  bool get active =>
      text.trim().isNotEmpty ||
      accounts.isNotEmpty ||
      categories.isNotEmpty ||
      tags.isNotEmpty ||
      types.isNotEmpty ||
      start != null ||
      end != null ||
      amount != null;

  TransactionQuery copyWith({
    String? text,
    Set<String>? accounts,
    Set<String>? categories,
    Set<String>? tags,
    Set<String>? types,
    Object? start = _absent,
    Object? end = _absent,
    Object? amount = _absent,
    SelectionMode? selectionMode,
  }) => TransactionQuery(
    text: text ?? this.text,
    accounts: accounts ?? this.accounts,
    categories: categories ?? this.categories,
    tags: tags ?? this.tags,
    types: types ?? this.types,
    start: start == _absent ? this.start : start as LocalDate?,
    end: end == _absent ? this.end : end as LocalDate?,
    amount: amount == _absent ? this.amount : amount as AmountRange?,
    selectionMode: selectionMode ?? this.selectionMode,
  );

  @override
  bool operator ==(Object other) =>
      other is TransactionQuery &&
      other.text == text &&
      _setEq(other.accounts, accounts) &&
      _setEq(other.categories, categories) &&
      _setEq(other.tags, tags) &&
      _setEq(other.types, types) &&
      other.start == start &&
      other.end == end &&
      other.amount == amount &&
      other.selectionMode == selectionMode;
  @override
  int get hashCode => Object.hash(
    text,
    Object.hashAllUnordered(accounts),
    Object.hashAllUnordered(categories),
    Object.hashAllUnordered(tags),
    Object.hashAllUnordered(types),
    start,
    end,
    amount,
    selectionMode,
  );
}

const _absent = Object();
bool _setEq(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);

/// Applied results are immutable; an invalid draft must never become an unconstrained query.
class QueryIssue {
  const QueryIssue(this.field, this.message);
  final String field, message;
  @override
  bool operator ==(Object other) => other is QueryIssue && other.field == field && other.message == message;
  @override
  int get hashCode => Object.hash(field, message);
  @override
  String toString() => '$field: $message';
}

/// Search-specific parsing. Entry-form parseMoney retains its existing behaviour.
abstract final class QueryInput {
  static final _decimal = RegExp(
    r'^-?(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+|[0-9]{1,2}(?:,[0-9]{2})*,[0-9]{3})(?:\.[0-9]{1,2})?$',
  );

  static ({int? value, String? error}) minorUnits(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return (value: null, error: null);
    if (!_decimal.hasMatch(s)) return (value: null, error: 'Enter a signed number with up to two decimal places.');
    try {
      return (value: ExactDecimal.parse(s.replaceAll(',', '')).movePointRight(2).toIntExact(), error: null);
    } on ArithmeticException {
      return (value: null, error: 'Amount is outside the supported range.');
    }
  }

  static LocalDate? date(String raw) {
    final s = raw.trim();
    return s.isEmpty ? null : LocalDate.parse(s);
  }

  static String? name(String raw) {
    final s = raw.trim();
    return s.isNotEmpty && s.length <= 80 ? s : null;
  }

  static (AmountRange?, List<QueryIssue>) amount(String minimum, String maximum, String currency) {
    final low = minorUnits(minimum);
    final high = minorUnits(maximum);
    final issues = [
      if (low.error != null) QueryIssue('minimum', low.error!),
      if (high.error != null) QueryIssue('maximum', high.error!),
      if (low.error == null &&
          high.error == null &&
          low.value != null &&
          high.value != null &&
          low.value! > high.value!)
        const QueryIssue('amount', 'Minimum must not exceed maximum.'),
    ];
    if (issues.isNotEmpty) return (null, issues);
    return (
      low.value == null && high.value == null
          ? null
          : AmountRange(currency: currency, minimum: low.value, maximum: high.value),
      const <QueryIssue>[],
    );
  }

  static String input(int? minor) =>
      minor == null ? '' : ExactDecimal.of(BigInt.from(minor), 2).stripTrailingZeros().toPlainString();
}

/// Current saved rates only: no fallback rates or original-purchase/transfer legs.
class CurrentQueryConversion {
  CurrentQueryConversion(List<Currency> currencies)
    : _rates = {for (final c in currencies) c.code: c.main ? 1.0 : c.rate};
  final Map<String, double> _rates;

  int? convert(int minor, String sourceCurrency, String targetCurrency) {
    final from = _rates[sourceCurrency];
    final to = _rates[targetCurrency];
    if (from == null || !from.isFinite || from <= 0 || to == null || !to.isFinite || to <= 0) return null;
    if (sourceCurrency == targetCurrency) return minor;
    try {
      return convertMinor(minor, from, to);
    } catch (_) {
      return null;
    }
  }
}

/// A fresh context is required after any metadata/rate change, not only transaction mutations.
class QueryContext {
  QueryContext({
    required List<Account> accounts,
    required List<Category> categories,
    required List<Tag> tags,
    required this.currencies,
    required this.mainCurrency,
  }) : conversion = CurrentQueryConversion(currencies),
       accounts = {for (final a in accounts) a.id: a},
       categories = {for (final c in categories) c.id: c},
       tags = {for (final t in tags) t.id: t};

  final List<Currency> currencies;
  final String mainCurrency;
  final CurrentQueryConversion conversion;
  final Map<String, Account> accounts;
  final Map<String, Category> categories;
  final Map<String, Tag> tags;
  final _normalizedText = <Tx, List<String>>{};

  bool textMatches(String text, Tx t) => _normalizedText
      .putIfAbsent(t, () {
        final currency = accounts[t.accountId]?.currency ?? mainCurrency;
        return [
          t.note,
          t.description,
          categoryLabel(t.categoryId),
          accounts[t.accountId]?.name ?? '',
          accounts[t.toAccountId]?.name ?? '',
          money(t.amount, currency),
          ...t.tags.split(',').map((id) => tags[id]?.name ?? ''),
        ].map((s) => s.toLowerCase()).toList();
      })
      .any((s) => s.contains(text));

  Category? topCategory(String? id) {
    final c = categories[id];
    if (c == null) return null;
    return (c.parentId == null ? null : categories[c.parentId]) ?? c;
  }

  String categoryLabel(String? id) {
    final c = categories[id];
    if (c == null) return 'Modified Bal.';
    final p = c.parentId == null ? null : categories[c.parentId];
    return p != null ? '${p.name}/${c.name}' : c.name;
  }
}

class QueryResult {
  const QueryResult(this.rows, [this.issues = const []]);
  final List<Tx> rows;
  final List<QueryIssue> issues;
}

abstract final class TransactionQueryEvaluator {
  static const _types = {TxType.income, TxType.expense, TxType.transfer};
  static const _adjustments = {'none:${TxType.income}', 'none:${TxType.expense}'};

  static List<QueryIssue> validate(TransactionQuery query, QueryContext context) {
    final out = <QueryIssue>[];
    if (query.start != null && query.end != null && query.start!.isAfter(query.end!)) {
      out.add(const QueryIssue('date', 'Start date must not follow end date.'));
    }
    for (final a in query.accounts.where((a) => !context.accounts.containsKey(a))) {
      out.add(QueryIssue('account', 'Account no longer exists: $a'));
    }
    for (final c in query.categories.where((c) => !context.categories.containsKey(c) && !_adjustments.contains(c))) {
      out.add(QueryIssue('category', 'Category no longer exists: $c'));
    }
    for (final t in query.tags.where((t) => !context.tags.containsKey(t))) {
      out.add(QueryIssue('tag', 'Tag no longer exists: $t'));
    }
    if (!_types.containsAll(query.types)) out.add(const QueryIssue('type', 'Unsupported transaction type.'));
    final a = query.amount;
    if (a != null) {
      if (a.minimum == null && a.maximum == null) {
        out.add(const QueryIssue('amount', 'Enter at least one amount bound.'));
      }
      if (a.minimum != null && a.maximum != null && a.minimum! > a.maximum!) {
        out.add(const QueryIssue('amount', 'Minimum must not exceed maximum.'));
      }
      if (!context.currencies.any((c) => c.code == a.currency)) {
        out.add(QueryIssue('currency', 'Currency no longer exists: ${a.currency}'));
      }
    }
    return out;
  }

  /// Blank/empty query returns all rows here; Search alone owns its intentional initial-empty UI.
  static QueryResult evaluate(
    TransactionQuery query,
    List<Tx> transactions,
    QueryContext context, {
    void Function()? checkCancellation,
  }) {
    final problems = validate(query, context);
    if (problems.isNotEmpty) return QueryResult(const [], problems);
    final text = query.text.trim().toLowerCase();
    final conversionProblems = <String>{};
    final rows = <Tx>[];
    for (final t in transactions) {
      checkCancellation?.call();
      if (!matchesSelection(query, t, context.topCategory(t.categoryId)?.id)) continue;
      if (query.types.isNotEmpty && !query.types.contains(t.type)) continue;
      if (query.tags.isNotEmpty && !t.tags.split(',').any(query.tags.contains)) continue;
      final date = LocalDate.fromEpochMs(t.date);
      if ((query.start != null && date.isBefore(query.start!)) || (query.end != null && date.isAfter(query.end!))) {
        continue;
      }
      if (text.isNotEmpty && !context.textMatches(text, t)) continue;
      final range = query.amount;
      if (range != null) {
        final code = context.accounts[t.accountId]?.currency;
        final converted = code == null ? null : context.conversion.convert(t.amount, code, range.currency);
        if (converted == null) {
          conversionProblems.add(t.accountId);
          continue;
        }
        if ((range.minimum != null && converted < range.minimum!) ||
            (range.maximum != null && converted > range.maximum!)) {
          continue;
        }
      }
      rows.add(t);
    }
    // Partial results would make totals misleading. Repair the context rather than substitute 1:1.
    if (conversionProblems.isNotEmpty) {
      return const QueryResult([], [QueryIssue('currency', 'Amount search needs valid accounts and exchange rates.')]);
    }
    return QueryResult(rows);
  }

  /// Category/account matching (AND, or OR for presets saved that way).
  static bool matchesSelection(TransactionQuery query, Tx t, String? topCategoryId) {
    final account = query.accounts.contains(t.accountId) || query.accounts.contains(t.toAccountId);
    final top = topCategoryId ?? 'none:${t.type}';
    final category =
        t.type != TxType.transfer &&
        switch (query.selectionMode) {
          SelectionMode.anyAccountOrCategory => query.categories.contains(top),
          SelectionMode.allCriteria => query.categories.contains(t.categoryId) || query.categories.contains(top),
        };
    return switch (query.selectionMode) {
      SelectionMode.anyAccountOrCategory => (query.accounts.isEmpty && query.categories.isEmpty) || account || category,
      SelectionMode.allCriteria => (query.accounts.isEmpty || account) && (query.categories.isEmpty || category),
    };
  }
}
