import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Same as the restore storage's ledgerBalances: all entries, failing beyond year 100000 (UTC).
Map<String, int> ledgerBalances(OrbitData data) {
  final end = DateTime.utc(100000, 1, 2).millisecondsSinceEpoch;
  if (data.txs.any((t) => t.date >= end)) throw ArgumentError('An entry is dated beyond the supported range');
  return balancesBeforeEpoch(data.txs, end);
}

/// Compare restore previews with `test/golden/restore_preview.json`.
void main() {
  final cases = ((jsonDecode(File('test/golden/restore_preview.json').readAsStringSync()) as Map)['cases'] as List)
      .cast<Map<String, dynamic>>();

  test('fixture covers blocked, overflow, reordered and non-comparable cases', () {
    expect(cases.where((c) => c['canReplace'] == false), isNotEmpty);
    expect(cases.where((c) => c['sameFingerprint'] == true), isNotEmpty);
    expect(cases.where((c) => c['identitiesComparable'] == false), isNotEmpty);
    expect(cases.where((c) => (c['incomingCodes'] as List).contains('balance_unavailable')), isNotEmpty);
  });

  for (final (i, c) in cases.indexed) {
    test('case $i matches the restore preview reference', () {
      final current = Backup.fromJson(c['current'] as String), incoming = Backup.fromJson(c['incoming'] as String);
      final cur = RestoreSnapshot(
        current,
        current.settings ?? const Settings(),
        c['trashCount'] as int,
        trashFingerprint: c['trashFingerprint'] as String,
      );
      final inc = RestoreSnapshot(incoming, incoming.settings ?? const Settings(), 0);
      final p = RestorePreviewService.compare(
        cur,
        inc,
        ledgerBalances,
        identitiesComparable: c['identitiesComparable'] as bool,
        warnings: (c['warningsIn'] as List).cast<String>(),
        generatedRecurringCount: c['generated'] as int,
      );
      expect([
        for (final t in p.tables) [t.table, t.before, t.after, t.added, t.removed, t.changed, t.unchanged],
      ], c['tables']);
      expect([
        for (final a in p.accounts) [a.id, a.name, a.beforeCurrency, a.afterCurrency, a.before, a.after, a.delta],
      ], c['accounts']);
      expect([
        for (final s in p.settings) [s.key, s.before, s.after],
      ], c['settings']);
      expect(p.currentReport.findings.map((f) => f.code).toList(), c['currentCodes']);
      expect(p.incomingReport.findings.map((f) => f.code).toList(), c['incomingCodes']);
      expect(p.warnings, c['warnings']);
      expect(p.canReplace, c['canReplace']);
      expect(p.firstDate, c['firstDate']);
      expect(p.lastDate, c['lastDate']);
      expect(p.trashCount, c['trashCount']);
      final same = RestorePreviewService.fingerprint(
        RestoreSnapshot(
          incoming,
          inc.settings,
          c['trashCount'] as int,
          trashFingerprint: c['trashFingerprint'] as String,
        ),
      );
      expect(p.baselineFingerprint == same, c['sameFingerprint']);
    });
  }

  test('fingerprint ignores order and export time, but sees any field or trash change', () {
    final d = Backup.fromJson(cases.first['current'] as String);
    final s = d.settings ?? const Settings();
    final base = RestorePreviewService.fingerprint(RestoreSnapshot(d, s, 0));
    final reordered = OrbitData(
      groups: d.groups.reversed.toList(),
      accounts: d.accounts.reversed.toList(),
      categories: d.categories,
      txs: d.txs.reversed.toList(),
      recurring: d.recurring,
      currencies: d.currencies,
      bookmarks: d.bookmarks,
      budgets: d.budgets,
      tags: d.tags,
      memos: d.memos,
    );
    expect(RestorePreviewService.fingerprint(RestoreSnapshot(reordered, s, 0)), base);
    expect(RestorePreviewService.fingerprint(RestoreSnapshot(d, s.copyWith(carryOver: !s.carryOver), 0)), isNot(base));
    expect(RestorePreviewService.fingerprint(RestoreSnapshot(d, s, 1, trashFingerprint: 'x')), isNot(base));
    expect(() => RestorePreviewService.fingerprint(RestoreSnapshot(d, s, 1)), throwsA(anything));
    expect(
      RestorePreviewService.trashFingerprint(const [TrashedTx(id: 'a', json: '{}', deletedAt: 1)]),
      isNot(RestorePreviewService.trashFingerprint(const [TrashedTx(id: 'a', json: '{}', deletedAt: 2)])),
    );
  });
}
