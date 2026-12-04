import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase;
import 'package:orbit/features/agent/agent.dart' show AgentHistoryModule;
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/features/backup/data/restore_storage.dart';
import 'package:orbit/features/budgets/budgets.dart' show BudgetsModule;
import 'package:orbit/features/capture/capture.dart' show CaptureModule;
import 'package:orbit/features/goals/goals.dart' show GoalsModule;
import 'package:orbit/features/investments/investments.dart' show InvestmentCodec, InvestmentsModule;
import 'package:orbit/features/paper/paper.dart' show PaperModule;
import 'package:orbit/features/review/review.dart' show ReviewModule;
import 'package:orbit/features/rules/rules.dart' show RulesModule;
import 'package:orbit/features/search/search.dart' show SavedSearchModule;
import 'package:orbit/features/shared_money/shared_money.dart'
    show SharedCodec, SharedModule, SourcesCodec, SourcesModule;
import 'package:orbit/features/trading/trading.dart' show TradingModule;
import 'package:orbit/shared/ledger/data/entry_sources_module.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

typedef JsonRows = List<Map<String, dynamic>>;

class _Entry {
  const _Entry(this.name, this.create, this.fromBackup, this.findings, {this.after = const {}});
  final String name;
  final RestoreModuleRegistration Function(OrbitDatabase) create;
  final RestoreModuleSnapshot Function(JsonRows) fromBackup;

  /// Checked against the incoming ledger, never the live one.
  final List<Finding> Function(RestoreModuleSnapshot, OrbitData) findings;

  /// Modules this one is restored after (R1 ruling 7). The core ledger is always restored first.
  final Set<String> after;
}

/// The one list of feature modules that travel in backups and restores.
/// Backup, auto backup, import, restore preview and restore all read this list, so a module can
/// never be left out of one of them. Same names and order as the previous Orbit release.
///
/// A feature adds its module with one `_Entry` line (R1 checks at merge); `after:` declares restore order.
abstract final class PortableModules {
  static final _entries = _inRestoreOrder(<_Entry>[
    const _Entry(
      EntrySourcesModule.moduleName,
      EntrySourcesModule.new,
      EntrySourcesModule.fromBackup,
      EntrySourcesModule.staticFindings,
    ),
    const _Entry(
      SavedSearchModule.moduleName,
      SavedSearchModule.new,
      SavedSearchModule.snapshotFromBackup,
      snapshotFindings,
    ),
    const _Entry(GoalsModule.moduleName, GoalsModule.new, GoalsModule.fromBackup, GoalsModule.staticFindings),
    const _Entry(RulesModule.moduleName, RulesModule.new, RulesModule.fromBackup, RulesModule.staticFindings),
    const _Entry(SharedCodec.name, SharedModule.new, SharedModule.fromBackup, SharedModule.staticFindings),
    const _Entry(
      InvestmentCodec.name,
      InvestmentsModule.new,
      InvestmentsModule.fromBackup,
      InvestmentsModule.staticFindings,
    ),
    const _Entry(ReviewModule.moduleName, ReviewModule.new, ReviewModule.fromBackup, ReviewModule.staticFindings),
    const _Entry(
      SourcesCodec.name,
      SourcesModule.new,
      SourcesModule.fromBackup,
      SourcesModule.staticFindings,
      after: {EntrySourcesModule.moduleName, SharedCodec.name},
    ),
    const _Entry(
      AgentHistoryModule.moduleName,
      AgentHistoryModule.new,
      AgentHistoryModule.fromBackup,
      AgentHistoryModule.staticFindings,
    ),
    const _Entry(PaperModule.moduleName, PaperModule.new, PaperModule.fromBackup, PaperModule.staticFindings),
    const _Entry(BudgetsModule.moduleName, BudgetsModule.new, BudgetsModule.fromBackup, BudgetsModule.staticFindings),
    const _Entry(CaptureModule.moduleName, CaptureModule.new, CaptureModule.fromBackup, CaptureModule.staticFindings),
    const _Entry(
      TradingModule.moduleName,
      TradingModule.new,
      TradingModule.fromBackup,
      TradingModule.staticFindings,
      after: {InvestmentCodec.name},
    ),
  ]);

  static List<_Entry> _inRestoreOrder(List<_Entry> listed) {
    final byName = {for (final e in listed) e.name: e};
    return [
      for (final n in restoreOrderOf({for (final e in listed) e.name: e.after})) byName[n]!,
    ];
  }

  /// Listed order, except that a module moves after every module it names in `after` (stable).
  /// Throws on an unknown name or a cycle, so a bad declaration fails every test run.
  @visibleForTesting
  static List<String> restoreOrderOf(Map<String, Set<String>> listed) {
    for (final e in listed.entries) {
      for (final a in e.value) {
        if (!listed.containsKey(a)) throw StateError('Module ${e.key} is restored after unknown module $a.');
      }
    }
    final out = <String>[];
    while (out.length < listed.length) {
      final next = listed.entries.where((e) => !out.contains(e.key) && out.toSet().containsAll(e.value)).firstOrNull;
      if (next == null) throw StateError('Module restore order has a cycle.');
      out.add(next.key);
    }
    return out;
  }

  /// Module names in restore order.
  static List<String> get restoreOrder => [for (final e in _entries) e.name];

  /// Module names a backup may contain; anything else is rejected before replacement.
  static final Set<String> names = {for (final e in _entries) e.name};

  /// One registration per module, in a fixed order.
  static List<RestoreModuleRegistration> create(OrbitDatabase db) => [for (final e in _entries) e.create(db)];

  /// All module rows for a backup file, from registrations made by [create].
  static Future<Map<String, JsonRows>> backupRows(List<RestoreModuleRegistration> modules) async {
    if ({for (final m in modules) m.name}.length != names.length || !modules.every((m) => names.contains(m.name))) {
      throw StateError('Every portable module must be included in a backup.');
    }
    final out = <String, JsonRows>{};
    for (final m in modules) {
      out.addAll(await m.backupRows());
    }
    return out;
  }

  /// Validated rows from a backup file; a damaged or unknown section is a blocking finding, never dropped.
  static RestoreModuleSnapshot fromBackup(String name, JsonRows rows) {
    for (final e in _entries) {
      if (e.name == name) return e.fromBackup(rows);
    }
    return RestoreModuleSnapshot(
      name,
      const {},
      findings: [
        Finding(
          'unknown_module',
          Severity.blocking,
          name,
          'The backup has data this version of Orbit cannot keep ($name).',
          rows.length,
          const [],
        ),
      ],
    );
  }

  /// Findings for one incoming module against the incoming ledger.
  static List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) {
    for (final e in _entries) {
      if (e.name == module.name) return e.findings(module, data);
    }
    return module.findings;
  }
}
