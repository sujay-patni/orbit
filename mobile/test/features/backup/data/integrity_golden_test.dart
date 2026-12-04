import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Compare data integrity findings with `test/golden/integrity.json`.
void main() {
  final cases = ((jsonDecode(File('test/golden/integrity.json').readAsStringSync()) as Map)['cases'] as List)
      .cast<Map<String, dynamic>>();

  test('fixture exercises most finding codes', () {
    final codes = {
      for (final c in cases)
        for (final f in (c['findings'] as List).cast<Map<String, Object?>>()) f['code'],
    };
    expect(codes.length, greaterThanOrEqualTo(20), reason: '$codes');
    expect(cases.where((c) => c['canReplace'] == true), isNotEmpty);
    expect(cases.where((c) => c['canReplace'] == false), isNotEmpty);
  });

  for (final (i, c) in cases.indexed) {
    test('case $i: findings, order, counts and samples match the reference', () {
      final r = DataIntegrity.inspect(Backup.fromJson(c['json'] as String));
      final actual = [
        for (final f in r.findings)
          {
            'code': f.code,
            'severity': f.severity == Severity.blocking ? 'BLOCKING' : 'WARNING',
            'table': f.table,
            'message': f.message,
            'count': f.count,
            'sampleIds': f.sampleIds,
          },
      ];
      expect(actual, c['findings']);
      expect(r.canReplace, c['canReplace']);
      expect(r.blockingCount, c['blocking']);
      expect(r.warningCount, c['warning']);
    });
  }

  OrbitData base({List<Currency>? currencies, List<Tx> txs = const []}) => OrbitData(
    groups: const [AccountGroup(id: 'g', name: 'G', kind: 'cash', sortOrder: 0)],
    accounts: const [Account(id: 'a', name: 'A', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0)],
    categories: const [],
    txs: txs,
    recurring: const [],
    currencies: currencies ?? const [Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true)],
  );

  test('non-finite rate and original amount are blocking (cannot travel in JSON)', () {
    final bad = base(
      currencies: const [Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: double.nan, main: true)],
    );
    expect(DataIntegrity.inspect(bad).findings.single.code, 'invalid_rate');
    const tx = Tx(
      id: 't',
      type: TxType.expense,
      date: 0,
      accountId: 'a',
      amount: 1,
      originalAmount: double.infinity,
      createdAt: 0,
      updatedAt: 0,
    );
    final r = DataIntegrity.inspect(base(txs: [tx]));
    expect(r.findings.map((f) => f.code), ['invalid_original_amount']);
    expect(r.canReplace, isFalse);
    expect(DataIntegrity.inspect(base()).findings, isEmpty);
  });
}
