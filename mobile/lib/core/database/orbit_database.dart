import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:orbit/core/database/ledger_v15_migration.dart';

part 'orbit_database.g.dart';

/// Room's identity hash for orbit.db version 13 (Orbit 0.4.1). The Flutter app keeps writing it.
/// From 0.5 on it means "the core tables are exactly 0.4.1's": no 0.5 feature changes a core table
/// (R1 ruling 2), so the hash stays valid at every version and is still checked on every open.
const roomIdentityHash = '01217d23b7963207438ef2e9cfb91654';

/// Room's last schema version (Orbit 0.4.1, Flutter 0.4.2). Older files are refused.
const roomSchemaVersion = 13;

/// The schema version this build writes.
const orbitSchemaVersion = 16;

/// The 0.4.1 tables, covered by [roomIdentityHash]. Everything else is a table added from 0.5 on.
const coreTables = {
  'groups',
  'accounts',
  'categories',
  'txs',
  'recurring',
  'currencies',
  'bookmarks',
  'budgets',
  'tags',
  'memos',
  'trash',
  'restore_receipt',
  'saved_searches',
  'goals',
  'goal_allocations',
  'goal_events',
  'categorisation_rules',
  'shared_records',
  'investment_records',
};

/// One upgrade step: run when an existing file is older than [version].
class SchemaStep {
  const SchemaStep(this.version, this.name, this.run);
  final int version;
  final String name;
  final Future<void> Function(Migrator m) run;
}

/// Upgrade steps, oldest first; the last one's version is [orbitSchemaVersion].
///
/// 0.5 (R1 ruling 22, option b): one step for the whole release. A feature adds its own `.drift` file
/// with `CREATE TABLE IF NOT EXISTS` / `CREATE INDEX IF NOT EXISTS` and one `include` line below; it
/// writes no step. After 0.5 ships, a change to a version 14 table needs a new numbered step.
final orbitSchemaSteps = <SchemaStep>[
  SchemaStep(14, 'Orbit 0.5: create every table and index this build declares', (m) => m.createAll()),
  SchemaStep(15, 'Orbit 0.6: system categories and balance adjustments', (m) async {
    final db = m.database as OrbitDatabase;
    db.ledgerUpgradeCounts = await migrateLedgerToV15(db);
  }),
  SchemaStep(16, 'Orbit 0.6: device-only gateway policy and activity', (m) async {
    final db = m.database as OrbitDatabase;
    await m.createTable(db.agentRemoteGrants);
    await m.createTable(db.agentRemoteActivity);
    await m.createIndex(db.indexAgentRemoteActivityCreatedAt);
  }),
];

/// Thrown when orbit.db cannot be opened or upgraded by this build. The file is left exactly as it was;
/// the app shows a message and offers nothing that deletes data.
class UnsupportedDatabase implements Exception {
  UnsupportedDatabase(this.message);
  final String message;
  @override
  String toString() => 'UnsupportedDatabase: $message';
}

/// Opens [db] (running the upgrade and the checks) and throws [UnsupportedDatabase] if it cannot be used.
/// With a background connection (`NativeDatabase.createInBackground`, as the app uses) drift delivers the
/// refusal as a remote exception that keeps only its text; it is turned back into [UnsupportedDatabase]
/// here so the app shows its message instead of failing on a blank screen (the 0.4.2 behaviour).
Future<void> openChecked(OrbitDatabase db) async {
  try {
    await db.customSelect('SELECT 1').get();
  } on UnsupportedDatabase {
    rethrow;
  } catch (e) {
    const prefix = 'UnsupportedDatabase: ';
    final text = e.toString();
    if (text.startsWith(prefix)) throw UnsupportedDatabase(text.substring(prefix.length));
    rethrow;
  }
}

@DriftDatabase(
  include: {
    '../../features/trading/data/trading.drift',
    '../../features/capture/data/capture.drift',
    '../../features/budgets/data/budgets.drift',
    '../../features/paper/data/paper.drift',
    '../../features/agent/data/agent.drift',
    '../../features/goals/data/goals.drift',
    '../../features/shared_money/data/sources/sources.drift',
    '../../features/review/data/review.drift',
    'entry_sources.drift',
    'schema.drift',
  },
)
class OrbitDatabase extends _$OrbitDatabase {
  OrbitDatabase(super.e, {@visibleForTesting List<SchemaStep>? steps}) : _steps = steps ?? orbitSchemaSteps;

  final List<SchemaStep> _steps;
  LedgerUpgradeCounts? ledgerUpgradeCounts;

  @override
  int get schemaVersion => _steps.last.version;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _writeRoomMaster();
      if (schemaVersion >= 15) await seedSystemCategories(this);
      // Fresh install only (owner, 14 Nov 2026, option A): one main currency so Add Account works.
      // Never in onUpgrade: an upgraded database keeps its own currencies; a restore replaces this row.
      await customStatement(
        "INSERT INTO currencies (code, name, symbol, rate, main) VALUES ('INR', 'Indian Rupee', '₹', 1.0, 1)",
      );
    },
    onUpgrade: (m, from, to) async {
      if (from > to) {
        throw UnsupportedDatabase(
          'orbit.db was written by a newer version of Orbit (database version $from). '
          'Install that version again; nothing was changed.',
        );
      }
      if (from < roomSchemaVersion) {
        throw UnsupportedDatabase(
          'orbit.db is version $from; only version $roomSchemaVersion (Orbit 0.4.1) or '
          'later can be opened in place. Update the old app to 0.4.1 first, or restore a backup.',
        );
      }
      // drift runs onUpgrade before beforeOpen, so the layout is checked here, before any change.
      await _checkRoomHash();
      try {
        // The new tables and the new version number are committed together, or not at all.
        await transaction(() async {
          for (final step in _steps.where((s) => s.version > from && s.version <= to)) {
            await step.run(m);
          }
          await customStatement('PRAGMA user_version = $to');
        });
      } on UnsupportedDatabase {
        rethrow;
      } catch (e) {
        throw UnsupportedDatabase(
          'Orbit could not upgrade its data from version $from to $to. '
          'Nothing was changed. ($e)',
        );
      }
    },
    beforeOpen: (details) async {
      await _checkRoomHash();
      try {
        // Idempotent: picks up a table merged after an audit build already reached this version.
        await transaction(() async {
          await createMigrator().createAll();
          if (schemaVersion >= 15) await seedSystemCategories(this);
        });
      } catch (e) {
        throw UnsupportedDatabase('Orbit could not prepare its data. Nothing was changed. ($e)');
      }
      await _checkNewTableLayout();
    },
  );

  Future<void> _checkRoomHash() async {
    final hash = await _readRoomHash();
    if (hash != roomIdentityHash) {
      throw UnsupportedDatabase(
        'orbit.db layout is not the one Orbit 0.4.1 wrote '
        '(identity ${hash ?? 'missing'}). Nothing was changed.',
      );
    }
  }

  /// Tables added from 0.5 on must have exactly the columns this build declares. A table created by an
  /// earlier development build with a different shape is refused rather than written to.
  Future<void> _checkNewTableLayout() async {
    for (final table in allTables.where((t) => !coreTables.contains(t.actualTableName))) {
      final problem = await layoutProblem(table);
      if (problem != null) {
        throw UnsupportedDatabase(
          'orbit.db table ${table.actualTableName} is not the layout this build expects '
          '($problem). Nothing was changed.',
        );
      }
    }
  }

  /// Compares one table in the file with the build's declaration; null when they match.
  @visibleForTesting
  Future<String?> layoutProblem(TableInfo<Table, Object?> table) async {
    final name = table.actualTableName;
    final rows = await customSelect('PRAGMA table_info("$name")').get();
    if (rows.isEmpty) return 'missing';
    final actual = {
      for (final r in rows)
        r.read<String>('name'):
            '${r.read<String>('type').toUpperCase()}|${r.read<int>('notnull')}|${r.read<int>('pk') > 0}',
    };
    final context = GenerationContext.fromDb(this);
    final pk = {for (final c in table.$primaryKey) c.name};
    final expected = {
      for (final c in table.$columns)
        c.name: '${c.type.sqlTypeName(context).toUpperCase()}|${declaredNotNull(c) ? 1 : 0}|${pk.contains(c.name)}',
    };
    if (actual.length != expected.length || actual.keys.any((k) => !expected.containsKey(k))) {
      return 'columns ${actual.keys.join(', ')}; expected ${expected.keys.join(', ')}';
    }
    for (final e in expected.entries) {
      if (actual[e.key] != e.value) return 'column ${e.key} is ${actual[e.key]}; expected ${e.value}';
    }
    return null;
  }

  /// What SQLite reports as `notnull`: only an explicit NOT NULL counts (an `INTEGER PRIMARY KEY
  /// AUTOINCREMENT` key is reported as 0 even though it can never be null). Tables from `.drift` files
  /// carry their exact constraint text; Dart-defined tables fall back to drift's nullability.
  @visibleForTesting
  static bool declaredNotNull(GeneratedColumn c) {
    final constraints = c.$customConstraints;
    if (constraints != null) return RegExp(r'\bNOT\s+NULL\b', caseSensitive: false).hasMatch(constraints);
    return !c.$nullable;
  }

  Future<void> _writeRoomMaster() async {
    await customStatement('CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT)');
    await customStatement(
      "INSERT OR REPLACE INTO room_master_table (id,identity_hash) VALUES(42, '$roomIdentityHash')",
    );
  }

  Future<String?> _readRoomHash() async {
    final exists = await customSelect("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'room_master_table'")
        .get();
    if (exists.isEmpty) return null;
    final rows = await customSelect('SELECT identity_hash FROM room_master_table WHERE id = 42').get();
    return rows.isEmpty ? null : rows.first.read<String?>('identity_hash');
  }
}
