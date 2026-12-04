import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase;
import 'package:orbit/core/database/table_roles.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/domain/recurring_planner.dart';

/// Portable settings with a durable, checked write.
abstract interface class RestoreSettingsPort {
  Future<Settings> load();
  Future<void> saveChecked(Settings settings);
}

/// The verified pre-replacement copy that "Undo the last import" reads.
abstract interface class RestoreUndoPort {
  /// Saves the CURRENT data and settings. Called with the boundary held, so that equals the baseline.
  Future<String> saveBaseline();
  void delete(String name);
}

/// A feature module's portable rows. Capture and replace run inside the boundary; replace runs inside
/// the database transaction. [findings] checks rows against the INCOMING ledger.
abstract interface class RestoreModuleRegistration {
  String get name;
  Future<RestoreModuleSnapshot> capture();
  Future<void> replace(Map<String, String> rows);
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data);

  /// This module's sections for a backup file, keyed by module name.
  Future<Map<String, List<Map<String, dynamic>>>> backupRows();
}

/// Production [RestoreStorage]: database rows + recycle bin + registered
/// modules, portable settings, the encrypted journal and the auto-backup Undo copy. The journal payload
/// keys match earlier releases so startup recovery can finish an interrupted restore.
class OrbitRestoreStorage implements RestoreStorage {
  OrbitRestoreStorage(
    this.db,
    this.settings,
    this.undo,
    this.journal,
    this.boundary, {
    this.modules = const [],
    int Function()? clock,
    this.onSettingsChanged,
    this.afterReplacementHook,
    Set<String>? deviceOnlyTables,
  }) : dao = OrbitDao(db),
       deviceOnlyTables = deviceOnlyTables ?? TableRoles.deviceOnly,
       clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch) {
    if ({for (final m in modules) m.name}.length != modules.length) throw ArgumentError('Duplicate restore module');
  }

  final OrbitDatabase db;
  final OrbitDao dao;
  final RestoreSettingsPort settings;
  final RestoreUndoPort undo;
  final RestoreJournal journal;
  @override
  final RestoreMutationBoundary boundary;
  final List<RestoreModuleRegistration> modules;

  /// Emptied inside every restore's transaction (TableRoles.deviceOnly; tests pass their own).
  final Set<String> deviceOnlyTables;
  final int Function() clock;
  final void Function(Settings)? onSettingsChanged;
  final Future<void> Function(String operationId)? afterReplacementHook;

  Future<(RestoreSnapshot, List<TrashedTx>)> _captureWithTrash() async {
    final (data, trash, moduleRows) = await db.transaction(
      () async => (await dao.snapshot(), await dao.allTrash(), [for (final m in modules) await m.capture()]),
    );
    return (
      RestoreSnapshot(
        data,
        await settings.load(),
        trash.length,
        modules: moduleRows,
        trashFingerprint: RestorePreviewService.trashFingerprint(trash),
      ),
      trash,
    );
  }

  @override
  Future<RestoreSnapshot> capture() async => (await _captureWithTrash()).$1;

  @override
  Future<EffectiveRestore> expand(RestoreSnapshot candidate) async {
    final now = clock();
    final cutoff = recurringCutoff(now, candidate.settings);
    final plan = planDueRecurring(candidate.data, cutoff, now);
    return EffectiveRestore(
      candidate.copyWith(data: plan.applyTo(candidate.data)),
      plan.transactions.length,
      '$cutoff',
    );
  }

  @override
  String cutoffIdentity(Settings settings) => '${recurringCutoff(clock(), settings)}';

  /// Checked all-entry balances; entries dated beyond the window make it fail rather than be skipped.
  @override
  Map<String, int> ledgerBalances(OrbitData data) {
    final end = DateTime.utc(100000, 1, 2).millisecondsSinceEpoch;
    if (data.txs.any((t) => t.date >= end)) throw ArgumentError('An entry is dated beyond the supported range');
    return balancesBeforeEpoch(data.txs, end);
  }

  @override
  List<Finding> moduleFindings(RestoreModuleSnapshot module, OrbitData data) {
    for (final m in modules) {
      if (m.name == module.name) return m.findings(module, data);
    }
    return module.findings;
  }

  @override
  Future<RestoreJournalHandle> stage(String operationId, RestoreSnapshot baseline, RestoreSnapshot incoming) async {
    final (now, trash) = await _captureWithTrash();
    if (RestorePreviewService.fingerprint(now) != RestorePreviewService.fingerprint(baseline)) {
      throw StateError('Data changed before staging');
    }
    final known = {for (final m in modules) m.name};
    final unknown = [
      for (final m in incoming.modules)
        if (!known.contains(m.name)) m.name,
    ];
    if (unknown.isNotEmpty) {
      throw StateError('The backup has data this version of Orbit cannot keep: ${unknown.join(', ')}');
    }
    final undoName = await undo.saveBaseline();
    try {
      final oldReceipt = await dao.restoreReceipt();
      await journal.write(operationId, {
        'format': 1,
        'operationId': operationId,
        'baseline': Backup.toJson(now.data, now.settings),
        'baselineLocal': {'accountPickerGrouped': now.settings.accountPickerGrouped},
        'baselineModules': {for (final m in now.modules) m.name: m.rows},
        'trash': [
          for (final t in trash) [t.id, t.json, t.deletedAt],
        ],
        'oldReceipt': oldReceipt == null
            ? null
            : {'operationId': oldReceipt.operationId, 'candidateFingerprint': oldReceipt.candidateFingerprint},
        'target': Backup.settingsJson(incoming.settings),
        'undo': undoName,
      });
      await journal.setPhase(operationId, RestoreJournal.staged);
    } catch (_) {
      journal.delete(operationId);
      undo.delete(undoName);
      rethrow;
    }
    return RestoreJournalHandle(operationId);
  }

  @override
  Future<bool> replaceIfUnchanged(String expectedFingerprint, RestoreSnapshot incoming, RestoreReceipt receipt) =>
      db.transaction(() async {
        if (RestorePreviewService.fingerprint((await _captureWithTrash()).$1) != expectedFingerprint) return false;
        await dao.replaceAll(incoming.data);
        // Every portable module is checked against the incoming ledger inside the same transaction.
        for (final m in incoming.modules) {
          if (moduleFindings(m, incoming.data).any((f) => f.severity == Severity.blocking)) {
            throw StateError('Incoming ${m.name} do not match the incoming ledger.');
          }
        }
        final rows = {for (final m in incoming.modules) m.name: m.rows};
        for (final m in modules) {
          await m.replace(rows[m.name] ?? const {}); // absent in an older backup = replaced by none
        }
        // Device-only tables never come from a backup, so a restore empties them. The journal baseline
        // does not hold them, so a rolled-back restore leaves them empty as well (the safe direction).
        for (final t in deviceOnlyTables) {
          await db.customStatement('DELETE FROM "$t"');
        }
        await dao.upsertRestoreReceipt(receipt);
        return true;
      });

  @override
  Future<void> savePortableSettings(Settings incoming) async {
    // The account-picker layout is a local preference and is not in backups.
    final target = incoming.copyWith(accountPickerGrouped: (await settings.load()).accountPickerGrouped);
    await settings.saveChecked(target);
    onSettingsChanged?.call(target);
  }

  @override
  Future<void> rollback(RestoreJournalHandle handle) async {
    await journal.setPhase(handle.operationId, RestoreJournal.rollingBack);
    await _restoreBaseline(handle.operationId);
  }

  /// Idempotent: always puts back the exact baseline rows, recycle bin, modules, receipt and settings.
  Future<void> _restoreBaseline(String op) async {
    final p = await journal.read(op);
    final baseline = Backup.fromJson(p['baseline'] as String);
    final trash = [
      for (final r in (p['trash'] as List).cast<List<Object?>>())
        TrashedTx(id: r[0] as String, json: r[1] as String, deletedAt: (r[2] as num).toInt()),
    ];
    final moduleRows = (p['baselineModules'] as Map).cast<String, dynamic>();
    final oldReceipt = p['oldReceipt'] as Map?;
    await db.transaction(() async {
      await dao.replaceAll(baseline);
      await dao.putTrashRows(trash);
      for (final m in modules) {
        final rows = moduleRows[m.name] as Map?;
        await m.replace(rows == null ? const {} : rows.map((k, v) => MapEntry(k as String, v as String)));
      }
      if (oldReceipt == null) {
        await dao.clearRestoreReceipt();
      } else {
        await dao.upsertRestoreReceipt(
          RestoreReceipt(
            operationId: oldReceipt['operationId'] as String,
            candidateFingerprint: oldReceipt['candidateFingerprint'] as String,
          ),
        );
      }
    });
    final restored = (baseline.settings ?? const Settings()).copyWith(
      accountPickerGrouped: (p['baselineLocal'] as Map)['accountPickerGrouped'] as bool,
    );
    await settings.saveChecked(restored);
    onSettingsChanged?.call(restored);
    undo.delete(p['undo'] as String); // a copy of the data that is current again
    await journal.setPhase(op, RestoreJournal.rolledBack);
    journal.delete(op);
  }

  @override
  Future<void> discardUnapplied(RestoreJournalHandle handle) async {
    final op = handle.operationId;
    final name = (await journal.read(op))['undo'];
    if (name is String && name.isNotEmpty) undo.delete(name);
    await journal.setPhase(op, RestoreJournal.discarded);
    journal.delete(op);
  }

  @override
  Future<void> afterReplacement(String operationId) async => afterReplacementHook?.call(operationId);

  @override
  Future<void> complete(RestoreJournalHandle handle) async {
    // The Undo copy written at staging is now the "before" state of a finished restore; keep it.
    await journal.setPhase(handle.operationId, RestoreJournal.complete);
    journal.delete(handle.operationId);
  }

  /// Runs before any ledger state, recurring catch-up, reminders or automatic backup. A receipt matching
  /// the journal proves the database replacement committed: finish its settings. No receipt: nothing
  /// was replaced. ROLLING_BACK always restores the baseline. Unreadable journals throw (fail closed).
  @override
  Future<void> recoverBeforeStartup() async {
    journal.cleanTemporary();
    for (final op in journal.operations()) {
      final phase = journal.phase(op);
      final finished = {RestoreJournal.complete, RestoreJournal.discarded, RestoreJournal.rolledBack}.contains(phase);
      // A payload is deleted only after a finished phase is saved, so an active phase without one is damage.
      if (!finished && !journal.hasPayload(op)) throw StateError('Restore journal $op is incomplete.');
      if (finished) {
        journal.delete(op);
        continue;
      }
      if (phase == RestoreJournal.rollingBack) {
        await _restoreBaseline(op);
      } else if ((await dao.restoreReceipt())?.operationId == op) {
        final target = Backup.settingsFrom(((await journal.read(op))['target'] as Map).cast<String, dynamic>());
        await savePortableSettings(target);
        await afterReplacement(op);
        await complete(RestoreJournalHandle(op));
      } else {
        await discardUnapplied(RestoreJournalHandle(op));
      }
    }
  }
}
