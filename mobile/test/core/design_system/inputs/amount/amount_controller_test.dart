import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_controller.dart';

void main() {
  late AmountController amount;
  setUp(() => amount = AmountController());
  tearDown(() => amount.dispose());

  test('A: backspace clears a saved whole amount', () {
    amount.setMinor(125000);
    amount.key('⌫');
    expect(amount.text, isEmpty);
    expect(amount.pristine, isFalse);
    expect(amount.valueMinor, isNull);
  });

  test('B: a digit replaces a saved decimal amount', () {
    amount.setMinor(1250);
    amount.key('5');
    expect(amount.text, '5');
    expect(amount.valueMinor, 500);
  });

  test('C: keys edit per character and reopening rearms replacement', () {
    amount.setMinor(1250);
    amount.key('⌫');
    amount.key('7');
    amount.key('3');
    amount.key('⌫');
    expect(amount.text, '7');
    expect(amount.pristine, isFalse);
    amount.open();
    expect(amount.pristine, isTrue);
    amount.key('⌫');
    expect(amount.text, isEmpty);
  });

  for (final (key, expected) in [
    ('00', '0'),
    ('.', '0.'),
    ('C', ''),
    ('+', '12.50+'),
    ('−', '12.50−'),
    ('×', '12.50×'),
    ('÷', '12.50÷'),
    ('=', '12.5'),
  ]) {
    test('pristine $key gives "$expected"', () {
      amount.setMinor(1250);
      amount.key(key, calculator: true);
      expect(amount.text, expected);
      expect(amount.pristine, isFalse);
    });
  }

  test('sign toggles without consuming pristine', () {
    amount.setMinor(1250);
    amount.key('±');
    expect(amount.text, '−12.50');
    expect(amount.valueMinor, -1250);
    expect(amount.pristine, isTrue);
    amount.key('±');
    expect(amount.text, '12.50');
    expect(amount.pristine, isTrue);
    amount.key('5');
    expect(amount.text, '5');
  });

  test('standard keys cap fractional digits and calculator mode permits more', () {
    amount.key('1');
    amount.key('2');
    amount.key('.');
    amount.key('3');
    amount.key('4');
    expect(amount.text, '12.34');
    amount.key('5');
    expect(amount.text, '12.34');
    amount.key('5', calculator: true);
    expect(amount.text, '12.345');
    amount.commit();
    expect(amount.text, '12.35');
    expect(amount.valueMinor, 1235);
  });

  test('normal keys handle leading decimal, operators and double zero', () {
    amount.key('+', calculator: true);
    expect(amount.text, '');
    amount.key('.');
    expect(amount.text, '0.');
    amount.key('5');
    expect(amount.valueMinor, 50);
    amount.key('00');
    expect(amount.text, '0.50');
    amount.key('+', calculator: true);
    amount.key('×', calculator: true);
    expect(amount.text, '0.50×');
    amount.key('2', calculator: true);
    amount.key('=', calculator: true);
    expect(amount.text, '1');
  });

  test('restored unfinished text stays intact until an edit', () {
    amount.setExpression('1250+');
    expect(amount.text, '1250+');
    expect(amount.valueMinor, isNull);
    amount.commit();
    expect(amount.text, '1250+');
    amount.open();
    amount.key('÷', calculator: true);
    expect(amount.text, '1250÷');
  });

  test('minor unit prefills and commit keep large values exact', () {
    amount.setMinor(9007199254740993);
    expect(amount.text, '90071992547409.93');
    expect(amount.valueMinor, 9007199254740993);
    amount.commit();
    expect(amount.text, '90071992547409.93');
    amount.setMinor(-1);
    expect(amount.text, '-0.01');
    amount.setMinor(null);
    expect(amount.text, '');
    expect(amount.pristine, isFalse);
  });
}
