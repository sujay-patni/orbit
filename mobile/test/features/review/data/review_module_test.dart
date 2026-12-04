import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/review/data/review_module.dart';
import 'package:orbit/features/review/domain/review_note.dart';

void main() {
  final valid = ReviewModule.toJson(
    const ReviewNote(month: '2026-10', note: 'Synthetic note', updatedAt: 100),
  );
  test('codec preserves plain text and deterministic fingerprint totals', () {
    const fingerprint = ReviewFingerprint(
      monthStartDay: 25,
      monthStartWeekend: 'prevFriday',
      income: 1000,
      spending: -200,
      entryCount: 2,
      categories: {'z': -200, 'a': 0},
    );
    final record = ReviewModule.toJson(
      const ReviewNote(
        month: '2026-10',
        note: '₹ notes\n"quoted"',
        reviewedAt: 200,
        fingerprint: fingerprint,
        updatedAt: 200,
      ),
    );
    final snapshot = ReviewModule.fromBackup([record]);
    expect(snapshot.findings, isEmpty);
    expect(
      ReviewModule.decode(snapshot.rows)['2026-10']!.fingerprint,
      fingerprint,
    );
    expect(
      ReviewModule.decode(snapshot.rows)['2026-10']!.note,
      '₹ notes\n"quoted"',
    );
    expect(fingerprint.encode(), contains('"categories":{"a":0,"z":-200}'));
  });
  test('duplicate months are a blocking finding', () {
    final snapshot = ReviewModule.fromBackup([valid, valid]);
    expect(snapshot.rows, isEmpty);
    expect(snapshot.findings.single.severity, Severity.blocking);
  });
  test('key mismatch is refused', () {
    expect(
      () => ReviewModule.decode({'2026-11': jsonEncode(valid)}),
      throwsFormatException,
    );
  });
  for (final entry in <String, Object?>{
    'month': '2026-00',
    'note': 42,
    'updatedAt': -1,
    'reviewedAt': 100,
    'fingerprint': '{}',
  }.entries) {
    test('damaged ${entry.key} is blocking and never silently dropped', () {
      final snapshot = ReviewModule.fromBackup([
        {...valid, entry.key: entry.value},
      ]);
      expect(snapshot.rows, isEmpty);
      expect(snapshot.findings.single.code, 'review_notes_integrity');
    });
  }
}
