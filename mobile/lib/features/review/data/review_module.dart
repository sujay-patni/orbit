import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase;
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/features/review/domain/review_note.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Notes and reviewed snapshots travel together; no references to ledger entries.
class ReviewModule implements RestoreModuleRegistration {
  ReviewModule(this.db);
  final OrbitDatabase db;
  static const moduleName = 'review_notes';

  @override
  String get name => moduleName;

  @override
  Future<RestoreModuleSnapshot> capture() async {
    final snapshot = fromBackup([
      for (final row in await db.customSelect('SELECT * FROM monthly_review ORDER BY month').get()) row.data,
    ]);
    if (snapshot.findings.isNotEmpty) {
      throw StateError('Monthly review notes need review before backup.');
    }
    return snapshot;
  }

  @override
  Future<void> replace(Map<String, String> rows) async {
    final notes = decode(
      rows,
    ); // Validate the whole module before deleting anything.
    await db.customUpdate(
      'DELETE FROM monthly_review',
      updates: {db.monthlyReview},
    );
    for (final note in notes.values) {
      await put(db, note);
    }
  }

  static Future<void> put(OrbitDatabase db, ReviewNote note) => db
      .customUpdate(
        'INSERT INTO monthly_review (month, note, reviewedAt, fingerprint, updatedAt) VALUES (?, ?, ?, ?, ?) '
        'ON CONFLICT(month) DO UPDATE SET note=excluded.note, reviewedAt=excluded.reviewedAt, '
        'fingerprint=excluded.fingerprint, updatedAt=excluded.updatedAt',
        variables: [
          Variable<String>(note.month),
          Variable<String>(note.note),
          Variable<int>(note.reviewedAt),
          Variable<String>(note.fingerprint?.encode()),
          Variable<int>(note.updatedAt),
        ],
        updates: {db.monthlyReview},
      )
      .then((_) {});

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async {
    final snapshot = await capture();
    if (snapshot.findings.isNotEmpty) {
      throw StateError('Monthly review notes need review before backup.');
    }
    return {
      name: [
        for (final row in snapshot.rows.values) jsonDecode(row) as Map<String, dynamic>,
      ],
    };
  }

  static Map<String, dynamic> toJson(ReviewNote note) => {
    'month': note.month,
    'note': note.note,
    'reviewedAt': note.reviewedAt,
    'fingerprint': note.fingerprint?.encode(),
    'updatedAt': note.updatedAt,
  };

  static void validate(ReviewNote note) {
    if (!ReviewNote.monthPattern.hasMatch(note.month) || note.month.startsWith('0000')) {
      throw const FormatException('Invalid review month');
    }
    if (note.note.length > ReviewNote.maxNoteLength) {
      throw const FormatException('Review note is too long');
    }
    if (note.updatedAt < 0 || (note.reviewedAt != null && note.reviewedAt! < 0)) {
      throw const FormatException('Invalid review time');
    }
    if ((note.reviewedAt == null) != (note.fingerprint == null)) {
      throw const FormatException(
        'Reviewed time and totals must be saved together',
      );
    }
    final f = note.fingerprint;
    if (f != null) {
      if (f.monthStartDay < 1 ||
          f.monthStartDay > 31 ||
          !const {
            Settings.weekendNone,
            Settings.weekendPrevFriday,
            Settings.weekendNextMonday,
          }.contains(f.monthStartWeekend) ||
          f.entryCount < 0) {
        throw const FormatException('Invalid reviewed totals');
      }
    }
  }

  static ReviewNote fromJson(Map<String, dynamic> row) {
    if (row['month'] is! String ||
        row['note'] is! String ||
        row['updatedAt'] is! int ||
        !row.containsKey('reviewedAt') ||
        !row.containsKey('fingerprint') ||
        (row['reviewedAt'] != null && row['reviewedAt'] is! int) ||
        (row['fingerprint'] != null && row['fingerprint'] is! String)) {
      throw const FormatException('Invalid monthly review record');
    }
    final note = ReviewNote(
      month: row['month'] as String,
      note: row['note'] as String,
      reviewedAt: row['reviewedAt'] as int?,
      fingerprint: row['fingerprint'] == null ? null : ReviewFingerprint.decode(row['fingerprint'] as String),
      updatedAt: row['updatedAt'] as int,
    );
    validate(note);
    return note;
  }

  static Map<String, ReviewNote> decode(Map<String, String> rows) {
    final notes = <String, ReviewNote>{};
    for (final row in rows.entries) {
      final raw = jsonDecode(row.value);
      if (raw is! Map<String, dynamic>) {
        throw const FormatException('Invalid monthly review record');
      }
      final note = fromJson(raw);
      if (note.month != row.key) {
        throw const FormatException('Review month does not match its row');
      }
      notes[note.month] = note;
    }
    return notes;
  }

  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> rows) {
    try {
      final notes = [for (final row in rows) fromJson(row)];
      if (notes.map((n) => n.month).toSet().length != notes.length) {
        throw const FormatException('Duplicate review months');
      }
      return RestoreModuleSnapshot(moduleName, {
        for (final note in notes) note.month: jsonEncode(toJson(note)),
      });
    } catch (_) {
      return const RestoreModuleSnapshot(moduleName, {}, findings: [_damaged]);
    }
  }

  static const _damaged = Finding(
    'review_notes_integrity',
    Severity.blocking,
    moduleName,
    'The monthly review notes are damaged. Restore was not started.',
    1,
    [],
  );

  static List<Finding> staticFindings(
    RestoreModuleSnapshot module,
    OrbitData data,
  ) {
    if (module.findings.isNotEmpty) return module.findings;
    try {
      decode(module.rows);
      return const [];
    } catch (_) {
      return const [_damaged];
    }
  }

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);
}
