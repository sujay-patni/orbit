// Captures and checks the 0.5 trade-path parity fixture (0.6 F5 PLAN §8.2). Regenerate only on an
// unchanged ledger with ORBIT_WRITE_PARITY=1; any later difference is a calculation change.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'trade_parity.dart';

void main() {
  test('0.5 form drafts replay to the captured trades, entries, holdings and P/L', () {
    final actual = replayParity(legacyDrafts());
    final file = File(parityFixturePath);
    if (Platform.environment['ORBIT_WRITE_PARITY'] == '1') {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(actual)}\n');
    }
    final expected = jsonDecode(file.readAsStringSync());
    expect(jsonDecode(jsonEncode(actual)), expected);
  });
}
