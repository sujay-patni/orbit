import 'package:flutter/foundation.dart';
import 'package:orbit/core/utils/amount_expression.dart';

/// An amount editing session. Call [open] every time a keypad opens.
class AmountController extends ChangeNotifier {
  AmountController({int? initialMinor})
    : _text = initialMinor == null ? '' : minorToInput(initialMinor),
      _pristine = initialMinor != null;

  static final _lastNumber = RegExp(r'[0-9.]+$');
  static const _operators = '+−×÷';

  String _text;
  bool _pristine;

  String get text => _text;
  bool get pristine => _pristine;
  int? get valueMinor => evaluateAmount(_text);

  void open() => _update(_text, pristine: _text.isNotEmpty);

  void setMinor(int? minor) => setExpression(minor == null ? '' : minorToInput(minor));

  /// Load raw text from a restored draft or programmatic prefill.
  void setExpression(String expression) => _update(expression, pristine: expression.isNotEmpty);

  /// Replace the text after a free-form edit (system keyboard); the value is no longer pristine.
  void edit(String text) => _update(text, pristine: false);

  void commit() {
    final minor = valueMinor;
    if (minor != null) _update(minorToInput(minor), pristine: false);
  }

  void key(String key, {bool calculator = false}) {
    if (key == '±') {
      final negative = _text.startsWith('−') || _text.startsWith('-');
      _update(negative ? _text.substring(1) : '−$_text', pristine: _pristine);
      return;
    }
    if (_pristine) {
      switch (key) {
        case '⌫' || 'C':
          _update('', pristine: false);
          return;
        case '.':
          _update('0.', pristine: false);
          return;
        case '00':
          _update('0', pristine: false);
          return;
      }
      if (key.length == 1 && '0123456789'.contains(key)) {
        _update(key, pristine: false);
        return;
      }
    }
    final next = key == '00' ? _edit(_edit(_text, '0', calculator), '0', calculator) : _edit(_text, key, calculator);
    _update(next, pristine: false);
  }

  void _update(String text, {required bool pristine}) {
    if (_text == text && _pristine == pristine) return;
    _text = text;
    _pristine = pristine;
    notifyListeners();
  }

  static String _edit(String expression, String key, bool calculator) {
    switch (key) {
      case '⌫':
        return expression.isEmpty ? expression : expression.substring(0, expression.length - 1);
      case 'C':
        return '';
      case '.':
        final last = _lastNumber.stringMatch(expression) ?? '';
        if (last.contains('.')) return expression;
        return expression + (last.isEmpty ? '0.' : '.');
      case '+' || '−' || '×' || '÷':
        if (expression.isEmpty) return expression;
        final end = expression.length - 1;
        return _operators.contains(expression[end]) ? expression.substring(0, end) + key : expression + key;
      case '=':
        return evaluateCalculator(expression) ?? '';
      default:
        final last = _lastNumber.stringMatch(expression) ?? '';
        final decimal = last.indexOf('.');
        if (!calculator && decimal >= 0 && last.length - decimal > 2) return expression;
        return expression + key;
    }
  }
}
