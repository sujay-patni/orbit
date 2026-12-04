import 'package:orbit/core/database/orbit_database.dart' show coreTables;

/// What backup and restore do with one database table (R0 DESIGN.md §3, R1 ruling 22).
final class TableRole {
  const TableRole._(this.kind, [this.module]);

  /// A 0.4.1 table ([coreTables]): backed up and restored exactly as in 0.4.2.
  static const core = TableRole._(TableRoleKind.core);

  /// Belongs to the portable module [name]: that module's `backupRows` / `replace` carry its rows.
  const TableRole.module(String name) : this._(TableRoleKind.module, name);

  /// Never leaves the device: never in a backup, emptied inside every restore's database transaction.
  /// A restore that is later rolled back leaves it empty too (the journal baseline does not hold it).
  static const deviceOnly = TableRole._(TableRoleKind.deviceOnly);

  /// Not in backups and untouched by restore. The owning feature re-checks or clears its rows when
  /// `runtime.datasetGeneration` changes (R1 ruling 2).
  static const localKept = TableRole._(TableRoleKind.localKept);

  final TableRoleKind kind;

  /// The portable module name, for [TableRoleKind.module] only.
  final String? module;

  @override
  bool operator ==(Object other) => other is TableRole && other.kind == kind && other.module == module;

  @override
  int get hashCode => Object.hash(kind, module);

  @override
  String toString() => module == null ? kind.name : 'module($module)';
}

enum TableRoleKind { core, module, deviceOnly, localKept }

/// The one declaration of every table added from 0.5 on. A feature that adds a table adds one line here
/// (R1 checks at merge). A test fails if any table the database knows has no role, or a role names a
/// table that does not exist. Core tables are not listed: they are [coreTables].
abstract final class TableRoles {
  static const Map<String, TableRole> added = {
    'monthly_review': TableRole.module('review_notes'), // F4
    'entry_sources': TableRole.module('entry_sources'), // F10
    'shared_source_records': TableRole.module('sharedSources'), // F5
    'agent_history': TableRole.module('agent_history'), // F11
    'agent_connections': TableRole.deviceOnly, // F11
    'agent_remote_grants': TableRole.deviceOnly, // G2
    'agent_remote_activity': TableRole.deviceOnly, // G2
    'goal_links': TableRole.module('goals'), // F6
    'goal_options': TableRole.module('goals'), // F6
    'trading_records': TableRole.module('trading'), // F2
    'paper_records': TableRole.module('paper'), // F2
    'budget_records': TableRole.module('budgetSettings'), // F3
    'capture_events': TableRole.localKept, // F1
    'capture_items': TableRole.localKept, // F1
    'capture_records': TableRole.module('capture'), // F1
  };

  /// The role of [table]; null for a table nobody declared (a test makes that a failure).
  static TableRole? of(String table) => coreTables.contains(table) ? TableRole.core : added[table];

  /// Tables emptied by every restore and never written to a backup.
  static Set<String> get deviceOnly => {
    for (final e in added.entries)
      if (e.value == TableRole.deviceOnly) e.key,
  };

  /// Tables that are not in backups (device-only and kept-local).
  static Set<String> get notInBackup => {
    for (final e in added.entries)
      if (e.value == TableRole.deviceOnly || e.value == TableRole.localKept) e.key,
  };
}
