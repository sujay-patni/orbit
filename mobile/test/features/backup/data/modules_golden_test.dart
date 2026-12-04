import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/goals/data/goals_module.dart';

/// Compare portable module codecs with `test/golden/modules.json`.
void main() {
  final golden = jsonDecode(File('test/golden/modules.json').readAsStringSync()) as Map<String, dynamic>;
  final today = LocalDate.parse(golden['today'] as String);
  final cases = (golden['cases'] as List).cast<Map<String, dynamic>>();

  test('fixture has accepted and refused sections for every module', () {
    for (final name in PortableModules.names) {
      final mine = cases.where((c) => c['module'] == name);
      expect(
        mine.where((c) => (c['snapshotFindings'] as List).isEmpty && (c['rows'] as Map).isNotEmpty),
        isNotEmpty,
        reason: name,
      );
      expect(mine.where((c) => (c['snapshotFindings'] as List).isNotEmpty), isNotEmpty, reason: name);
    }
  });

  for (final (i, c) in cases.indexed) {
    test('case $i (${c['module']}): rows and findings match the reference', () {
      final name = c['module'] as String;
      final records = (c['records'] as List).cast<Map<String, dynamic>>();
      final snapshot = PortableModules.fromBackup(name, records);
      final expectedRows = (c['rows'] as Map).cast<String, String>();
      expect(snapshot.rows.keys.toSet(), expectedRows.keys.toSet());
      for (final k in expectedRows.keys) {
        expect(jsonDecode(snapshot.rows[k]!), jsonDecode(expectedRows[k]!), reason: k);
      }
      String sev(Severity s) => s == Severity.blocking ? 'BLOCKING' : 'WARNING';
      expect([for (final f in snapshot.findings) '${f.code}/${sev(f.severity)}/${f.count}'], c['snapshotFindings']);
      final ledger = Backup.fromJson(c['ledger'] as String);
      final findings = name == GoalsModule.moduleName
          ? GoalsModule.staticFindings(snapshot, ledger, today: today)
          : PortableModules.findings(snapshot, ledger);
      expect([
        for (final f in findings) [f.code, sev(f.severity), f.count, f.sampleIds],
      ], c['findings']);
    });
  }

  test('an unknown module is a blocking finding, never dropped', () {
    final s = PortableModules.fromBackup('bills', [
      <String, dynamic>{'id': 'x'},
    ]);
    expect(s.rows, isEmpty);
    expect(s.findings.single.code, 'unknown_module');
    expect(s.findings.single.severity, Severity.blocking);
  });
}
