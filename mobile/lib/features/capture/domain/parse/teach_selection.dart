import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/domain/parse/taught_pattern.dart';

/// What a tap on a word does in Teach Orbit (PLAN 4.3).
enum TeachMode { amount, account, merchant, reference, hide }

/// One tappable piece of the message: a number, a word or a punctuation mark.
typedef TeachToken = ({int start, int end, String text});

/// The person's taps on one message, turned into [TaughtPattern.teach] inputs. Immutable.
class TeachSelection {
  const TeachSelection(this.text, {this.fields = const {}, this.hidden = const {}});

  final String text;
  final Map<TaughtField, MessageSpan> fields;

  /// Token starts the person turned into wildcards (for example a name in "Dear Asha").
  final Set<int> hidden;

  static final _pieces = RegExp(r'[0-9][0-9,]*(?:\.[0-9]+)?|[A-Za-z₹$€£][A-Za-z0-9@_-]*(?:[.@][A-Za-z0-9_-]+)*\.?|\S');

  List<TeachToken> get tokens => [
    for (final m in _pieces.allMatches(text)) (start: m.start, end: m.end, text: m[0]!),
  ];

  static TaughtField? fieldOf(TeachMode mode) => switch (mode) {
    TeachMode.amount => TaughtField.amount,
    TeachMode.account => TaughtField.account,
    TeachMode.merchant => TaughtField.merchant,
    TeachMode.reference => TaughtField.reference,
    TeachMode.hide => null,
  };

  /// What [token] is marked as, if anything.
  TeachMode? markOf(TeachToken token) {
    if (hidden.contains(token.start)) return TeachMode.hide;
    for (final e in fields.entries) {
      if (token.start < e.value.end && token.end > e.value.start) {
        return TeachMode.values.firstWhere((m) => fieldOf(m) == e.key);
      }
    }
    return null;
  }

  /// A tap on [token] in [mode]. Tapping a marked token again clears it; a tap next to the current
  /// merchant extends it over several words ("BOOK HUT").
  TeachSelection tap(TeachToken token, TeachMode mode) {
    if (mode == TeachMode.hide) {
      final next = {...hidden};
      if (!next.remove(token.start)) next.add(token.start);
      return TeachSelection(text, fields: _without(token), hidden: next);
    }
    final field = fieldOf(mode)!;
    final current = fields[field];
    final span = _spanFor(token, field);
    if (span == null) return this;
    final next = Map.of(_without(token));
    final hiddenNext = {...hidden}..remove(token.start);
    if (current != null && current.start <= span.start && current.end >= span.end) {
      next.remove(field);
      return TeachSelection(text, fields: next, hidden: hiddenNext);
    }
    if (field == TaughtField.merchant && current != null && _adjacent(current, span)) {
      next[field] = (
        start: span.start < current.start ? span.start : current.start,
        end: span.end > current.end ? span.end : current.end,
      );
    } else {
      next[field] = span;
    }
    return TeachSelection(text, fields: next, hidden: hiddenNext);
  }

  /// The token's span for [field]: the last three or four digits for an account ("XX1234" → "1234").
  MessageSpan? _spanFor(TeachToken token, TaughtField field) {
    if (field == TaughtField.account) {
      final digits = RegExp(r'[0-9]{3,4}$').firstMatch(token.text);
      return digits == null ? null : (start: token.start + digits.start, end: token.end);
    }
    if (field == TaughtField.amount && !RegExp(r'[0-9]').hasMatch(token.text)) return null;
    final trimmed = token.text.endsWith('.') && field != TaughtField.amount ? token.text.length - 1 : token.text.length;
    return trimmed == 0 ? null : (start: token.start, end: token.start + trimmed);
  }

  bool _adjacent(MessageSpan a, MessageSpan b) {
    final (first, second) = a.start < b.start ? (a, b) : (b, a);
    return first.end <= second.start && text.substring(first.end, second.start).trim().isEmpty;
  }

  Map<TaughtField, MessageSpan> _without(TeachToken token) => {
    for (final e in fields.entries)
      if (!(token.start < e.value.end && token.end > e.value.start)) e.key: e.value,
  };

  List<MessageSpan> get wildcards => [
    for (final t in tokens)
      if (hidden.contains(t.start)) (start: t.start, end: t.end),
  ];

  /// The compiled pattern, or null while the selection cannot reproduce the message.
  TaughtPattern? compile({
    required PaymentDirection direction,
    required String? baseCurrency,
    Set<String> configuredCurrencies = const {},
    AccountKind accountKind = AccountKind.bank,
  }) => TaughtPattern.teach(
    text,
    fields: fields,
    direction: direction,
    baseCurrency: baseCurrency,
    configuredCurrencies: configuredCurrencies,
    accountKind: accountKind,
    wildcards: wildcards,
  );
}
