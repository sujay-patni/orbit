import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/domain/parse/message_grammar.dart' as grammar;

enum TaughtField { amount, currency, account, merchant, reference, date }

typedef MessageSpan = ({int start, int end});

enum _TokenKind {
  literal,
  whitespace,
  digits,
  word,
  field,
}

class _Token {
  const _Token(this.kind, [this.literal, this.field]);

  final _TokenKind kind;
  final String? literal;
  final TaughtField? field;

  String get preview => switch (kind) {
    _TokenKind.literal => literal!,
    _TokenKind.whitespace => ' ',
    _TokenKind.digits => '{digits}',
    _TokenKind.word => '{word}',
    _TokenKind.field => '{${field!.name}}',
  };

  String get regex => switch (kind) {
    _TokenKind.literal => RegExp.escape(literal!),
    _TokenKind.whitespace => r'\s+',
    _TokenKind.digits => r'[0-9]+',
    _TokenKind.word => r'\S+',
    _TokenKind.field => switch (field!) {
      TaughtField.amount => r'((?:(?:[A-Za-z]{2,3}\.?|[₹$€£])\s*)?[0-9][0-9,]*(?:\.[0-9]+)?)',
      TaughtField.currency => r'([A-Za-z]{2,3}\.?|[₹$€£])',
      TaughtField.account => r'([0-9]{3,4})',
      TaughtField.merchant => r'([^\r\n]{2,120}?)',
      TaughtField.reference => r'([A-Za-z0-9-]{6,40})',
      TaughtField.date => r'([A-Za-z0-9./:-]{4,32})',
    },
  };
}

/// A device-local template. It contains no digit runs or values of typed fields.
class TaughtPattern {
  TaughtPattern._(this.direction, this.accountKind, this._tokens, this._expression);

  static const _maxMessageLength = 4096;
  static final _pieces = RegExp(r'(\s+|[0-9]+|[^\s0-9]+)');

  final PaymentDirection direction;
  final AccountKind accountKind;
  final List<_Token> _tokens;
  final RegExp _expression;

  String get preview => _tokens.map((token) => token.preview).join();

  /// Stored template: `lit:<words>`, `ws`, `digits`, `word` or `field:<name>`. No digits or slot values.
  List<String> get tokenCodes => [
    for (final token in _tokens)
      switch (token.kind) {
        _TokenKind.literal => 'lit:${token.literal}',
        _TokenKind.whitespace => 'ws',
        _TokenKind.digits => 'digits',
        _TokenKind.word => 'word',
        _TokenKind.field => 'field:${token.field!.name}',
      },
  ];

  /// Rebuilds a stored template. Null when the codes are malformed or could not have come from [teach].
  static TaughtPattern? fromTokenCodes(
    List<String> codes, {
    required PaymentDirection direction,
    required AccountKind accountKind,
  }) {
    if (codes.isEmpty || codes.length > _maxMessageLength) return null;
    final fieldsByName = {for (final f in TaughtField.values) f.name: f};
    final tokens = <_Token>[];
    final seen = <TaughtField>{};
    for (final code in codes) {
      final token = switch (code) {
        'ws' => const _Token(_TokenKind.whitespace),
        'digits' => const _Token(_TokenKind.digits),
        'word' => const _Token(_TokenKind.word),
        _ when code.startsWith('field:') => switch (fieldsByName[code.substring(6)]) {
          final field? => seen.add(field) ? _Token(_TokenKind.field, null, field) : null,
          null => null,
        },
        _ when code.startsWith('lit:') => _literal(code.substring(4)),
        _ => null,
      };
      if (token == null) return null;
      tokens.add(token);
    }
    if (!seen.contains(TaughtField.amount)) return null;
    if (!tokens.any((token) => RegExp(r'[A-Za-z]').hasMatch(token.literal ?? ''))) return null;
    final expression = RegExp(r'^' + tokens.map((token) => token.regex).join() + r'$', caseSensitive: false);
    return TaughtPattern._(direction, accountKind, List.unmodifiable(tokens), expression);
  }

  static _Token? _literal(String value) =>
      value.isEmpty || value.length > _maxMessageLength || RegExp(r'[\s0-9]').hasMatch(value)
      ? null
      : _Token(_TokenKind.literal, value);

  /// Compiles a template from the person's selections and verifies that it matches the original text.
  /// Offsets are UTF-16 code units, matching Dart strings and the visible message.
  static TaughtPattern? teach(
    String text, {
    required Map<TaughtField, MessageSpan> fields,
    required PaymentDirection direction,
    required String? baseCurrency,
    Set<String> configuredCurrencies = const {},
    AccountKind accountKind = AccountKind.bank,
    List<MessageSpan> wildcards = const [],
  }) {
    if (!fields.containsKey(TaughtField.amount) || text.isEmpty || text.length > _maxMessageLength) return null;
    final replacements = [
      for (final entry in fields.entries) (entry.value, _Token(_TokenKind.field, null, entry.key)),
      for (final span in wildcards) (span, const _Token(_TokenKind.word)),
    ]..sort((a, b) => a.$1.start.compareTo(b.$1.start));

    final tokens = <_Token>[];
    void addLiteral(String literal) {
      for (final piece in _pieces.allMatches(literal)) {
        final value = piece[0]!;
        final first = value.codeUnitAt(0);
        tokens.add(
          value.trim().isEmpty
              ? const _Token(_TokenKind.whitespace)
              : first >= 48 && first <= 57
              ? const _Token(_TokenKind.digits)
              : _Token(_TokenKind.literal, value),
        );
      }
    }

    var end = 0;
    for (final (span, token) in replacements) {
      if (span.start < end || span.end <= span.start || span.end > text.length) return null;
      addLiteral(text.substring(end, span.start));
      tokens.add(token);
      end = span.end;
    }
    addLiteral(text.substring(end));
    // Require source wording, so a template cannot turn any number or any merchant into a payment.
    if (!tokens.any((token) => RegExp(r'[A-Za-z]').hasMatch(token.literal ?? ''))) return null;
    final expression = RegExp(r'^' + tokens.map((token) => token.regex).join() + r'$', caseSensitive: false);
    final pattern = TaughtPattern._(direction, accountKind, List.unmodifiable(tokens), expression);
    final read = pattern._readFields(text);
    if (read == null ||
        fields.entries.any((entry) => read[entry.key] != text.substring(entry.value.start, entry.value.end))) {
      return null;
    }
    if (_amount(read, baseCurrency, configuredCurrencies) == null || _blocked(text)) return null;
    return pattern;
  }

  ParsedPayment? read(
    CaptureMessage message, {
    required String issuer,
    required String? baseCurrency,
    Set<String> configuredCurrencies = const {},
  }) {
    if (_blocked(message.text)) return null;
    final fields = _readFields(message.text);
    if (fields == null) return null;
    final amount = _amount(fields, baseCurrency, configuredCurrencies);
    if (amount == null) return null;
    final kind = grammar.kind(message.text, direction);
    final account = fields[TaughtField.account];
    return ParsedPayment(
      providerId: 'taught',
      direction: direction,
      kind: kind,
      amount: amount.minor,
      currency: amount.currency,
      occurredAt: message.receivedAt,
      account: account == null ? null : AccountHint(issuer: issuer, kind: accountKind, last4: account),
      counterparty: fields[TaughtField.merchant],
      reference: fields[TaughtField.reference],
    );
  }

  static bool _blocked(String text) {
    final normal = grammar.normalise(text);
    return grammar.notAPayment(normal, hasVerb: grammar.hasPaymentVerb(normal)) != null ||
        grammar.hasPromotionLanguage(normal);
  }

  Map<TaughtField, String>? _readFields(String text) {
    if (text.length > _maxMessageLength) return null;
    final match = _expression.firstMatch(text);
    if (match == null) return null;
    final fields = <TaughtField, String>{};
    var index = 0;
    for (final token in _tokens) {
      if (token.field case final field?) fields[field] = match[++index]!;
    }
    return fields;
  }

  static grammar.FoundAmount? _amount(
    Map<TaughtField, String> fields,
    String? baseCurrency,
    Set<String> configuredCurrencies,
  ) {
    final price = fields[TaughtField.amount]!;
    final explicitCurrency = fields[TaughtField.currency];
    if (explicitCurrency != null && !RegExp(r'^[0-9]').hasMatch(price)) return null;
    final value = explicitCurrency == null ? price : '$explicitCurrency $price';
    final parsed = grammar.genericAmounts(
      'Paid $value',
      baseCurrency: baseCurrency,
      configuredCurrencies: configuredCurrencies,
    );
    return !parsed.unsupported && parsed.amounts.length == 1 ? parsed.amounts.single : null;
  }
}
