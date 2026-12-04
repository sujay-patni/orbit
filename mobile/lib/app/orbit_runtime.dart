import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:orbit/core/database/ledger_v15_migration.dart' show ledgerUpgradeNoticeText;
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase;
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/backup/data/restore_storage.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/onboarding/sample/sample_launcher.dart';

/// Startup gate. Nothing reads or writes the ledger until recovery resolved.
sealed class StartupState {
  const StartupState();
}

class StartupRecovering extends StartupState {
  const StartupRecovering();
}

class StartupReady extends StartupState {
  const StartupReady();
}

class StartupRecoveryFailed extends StartupState {
  const StartupRecoveryFailed(this.message);
  final String message;
}

class _SettingsPort implements RestoreSettingsPort {
  _SettingsPort(this.store);
  final SettingsStore store;
  @override
  Future<Settings> load() => store.load();
  @override
  Future<void> saveChecked(Settings settings) => store.saveChecked(settings);
}

/// Application-wide wiring: the ONE mutation boundary, the
/// settings source of truth, the restore gateway, auto backup and the startup recovery state the shell
/// waits for. Construct once in main() after the database opens.
class OrbitRuntime {
  OrbitRuntime._(
    this.db,
    this.settingsStore,
    this.filesDir, {
    required this.sampleMode,
    KeyValueStore? backupPrefs,
    JournalCipher? cipher,
    BackupKeyWrap? keyWrap,
    BackupFolder? folder,
    CaptureBridge? captureBridge,
  }) : captureBridge = sampleMode ? const NoCaptureBridge() : captureBridge ?? const NoCaptureBridge(),
       _captureWired = !sampleMode && captureBridge != null {
    portableModules = PortableModules.create(db);
    backups = AutoBackup(
      dao: OrbitDao(db),
      prefs: sampleMode ? MemoryKeyValueStore() : backupPrefs ?? SharedPrefsFile('orbit_backup'),
      localDir: Directory('${filesDir.path}/backups'),
      settings: settingsStore.load,
      modules: portableModules,
      boundary: boundary,
      recoveryReady: () => startup.value is StartupReady,
      unavailableReason: sampleMode ? sampleUnavailable : null,
      keyWrap: keyWrap ?? const KeystoreBackupKeyWrap(),
      folder: folder ?? const SafBackupFolder(),
    );
    storage = OrbitRestoreStorage(
      db,
      _SettingsPort(settingsStore),
      backups.undoPort(),
      RestoreJournal(Directory('${filesDir.path}/restore-journal'), cipher ?? const KeystoreJournalCipher()),
      boundary,
      modules: portableModules,
      onSettingsChanged: (s) => settings.value = s,
      afterReplacementHook: (_) async {
        await settingsStore.markSetupDone();
        datasetGeneration.value++;
      },
    );
    _coordinator = RestoreCoordinator(storage);
    gateway = _GatedGateway(_coordinator, this);
    datasetGeneration.addListener(processCapture);
    settings.addListener(_captureSettingsChanged);
    _replacingDataset.addListener(() {
      _captureEpoch++;
      if (!_replacingDataset.value) processCapture();
    });
    // F7 Part A: a message that arrives while Orbit is open updates Home's count without opening the inbox.
    if (_captureWired) {
      this.captureBridge.arrivals.listen((_) => processCapture());
      startup.addListener(_watchRecurringCapture);
    }
  }

  /// [filesDir] is Android Context.filesDir (OrbitPlatform.filesDir()).
  static Future<OrbitRuntime> create(
    OrbitDatabase db,
    Directory filesDir, {
    KeyValueStore? settingsFile,
    bool sampleMode = false,
    KeyValueStore? backupPrefs,
    JournalCipher? cipher,
    BackupKeyWrap? keyWrap,
    BackupFolder? folder,
    CaptureBridge? captureBridge,
  }) async {
    final store = SettingsStore(
      settingsFile ?? SharedPrefsFile(sampleMode ? SampleLauncher.settingsName : SettingsStore.fileName),
    );
    final r = OrbitRuntime._(
      db,
      store,
      filesDir,
      sampleMode: sampleMode,
      backupPrefs: backupPrefs,
      cipher: cipher,
      keyWrap: keyWrap,
      folder: folder,
      captureBridge: captureBridge,
    );
    r.settings.value = await store.load();
    if (!sampleMode) await r.backups.refresh();
    return r;
  }

  final OrbitDatabase db;
  final SettingsStore settingsStore;
  final Directory filesDir;
  final bool sampleMode;
  final boundary = RestoreMutationBoundary();
  late final List<RestoreModuleRegistration> portableModules;
  late final AutoBackup backups;
  late final OrbitRestoreStorage storage;
  late final RestoreCoordinator _coordinator;

  /// Every confirmed replacement goes through here. A commit needing recovery closes the ledger gate.
  late final RestoreGateway gateway;

  /// Closed to remote reads and approvals for the entire Restore commit, including rollback.
  ValueListenable<bool> get replacingDataset => _replacingDataset;
  final _replacingDataset = ValueNotifier(false);
  int _replacementsInProgress = 0;

  /// Current portable + local settings; restore, undo and recovery publish here.
  final settings = ValueNotifier<Settings>(const Settings());

  /// +1 after every completed replacement (restore, undo, recovery); screens drop transient queries.
  final datasetGeneration = ValueNotifier<int>(0);

  final startup = ValueNotifier<StartupState>(const StartupRecovering());
  bool _started = false;

  final ledgerUpgradeNotice = ValueNotifier<String?>(null);
  File get _ledgerUpgradeFile => File('${filesDir.path}/ledger-v15-upgrade');

  Future<void> _loadLedgerUpgradeNotice() async {
    try {
      final counts = db.ledgerUpgradeCounts;
      if (counts != null) {
        db.ledgerUpgradeCounts = null;
        if (counts.opening + counts.correction + counts.uncategorised > 0) {
          final staged = File('${_ledgerUpgradeFile.path}.tmp');
          await staged.writeAsString(ledgerUpgradeNoticeText(counts), flush: true);
          await staged.rename(_ledgerUpgradeFile.path);
        }
      }
      if (await _ledgerUpgradeFile.exists()) {
        ledgerUpgradeNotice.value = await _ledgerUpgradeFile.readAsString();
      }
    } on FileSystemException catch (e) {
      debugPrint('Orbit: could not read the ledger upgrade notice: ${e.runtimeType}');
    }
  }

  Future<void> dismissLedgerUpgradeNotice() async {
    try {
      if (await _ledgerUpgradeFile.exists()) await _ledgerUpgradeFile.delete();
      ledgerUpgradeNotice.value = null;
    } on FileSystemException catch (e) {
      debugPrint('Orbit: could not dismiss the ledger upgrade notice: ${e.runtimeType}');
    }
  }

  /// F1 automatic capture: the native holding area (NoCaptureBridge off Android and in host tests).
  final CaptureBridge captureBridge;

  /// False when no bridge was passed (host and widget tests): capture then does no work at all, not even a
  /// settings read, so test harnesses never start capture database work.
  StreamSubscription<Set<String>>? _recurringCapture;
  final bool _captureWired;

  void _watchRecurringCapture() {
    if (startup.value is! StartupReady) {
      unawaited(_recurringCapture?.cancel());
      _recurringCapture = null;
      return;
    }
    final repository = CaptureRepository(db, boundary, datasetGeneration);
    var seen = const <String>{};
    _recurringCapture = repository.watchRecurringEntries().listen((ids) {
      final added = ids.any((id) => !seen.contains(id));
      seen = ids;
      if (added) processCapture();
    });
  }

  Future<void>? _captureRun;
  bool _captureAgain = false;
  bool _capturePaused = false;
  int _captureEpoch = 0;

  void _captureSettingsChanged() {
    final paused = ModuleSelection.decode(settings.value.modules).choices[OrbitModule.capture] == false;
    if (paused == _capturePaused) return;
    _capturePaused = paused;
    _captureEpoch++;
    if (!paused) processCapture();
  }

  bool get _captureAvailable =>
      !sampleMode && !_capturePaused && startup.value is StartupReady && !_replacingDataset.value;

  /// A background or inbox pass becomes stale when Capture is toggled or its dataset is replaced.
  /// An unchosen module still follows the existing Capture configuration.
  CapturePassGuard capturePassGuard() {
    final epoch = _captureEpoch;
    final generation = datasetGeneration.value;
    return () => _captureAvailable && _captureEpoch == epoch && datasetGeneration.value == generation;
  }

  /// F1 phase C (R1 ruling 35): trusted auto-save after each capture pass; set by the app once its LedgerStore exists.
  Future<void> Function()? captureAfterIntake;

  /// Capture passes started so far (tests only).
  @visibleForTesting
  int capturePasses = 0;

  /// Completes when the capture pass started by [processCapture] ends (tests only).
  @visibleForTesting
  Future<void> get captureIdle => _captureRun ?? Future.value();

  /// F1 (R1, 13 Nov): drain captured messages after startup is ready, on app resume, when a message
  /// arrives and after the dataset generation changes. Never awaited on the startup path; skipped while
  /// capture is off; one pass at a time, and a trigger during a pass runs one more pass after it; errors
  /// are logged and never shown.
  void processCapture() {
    if (!_captureWired || !_captureAvailable) return;
    if (_captureRun != null) {
      _captureAgain = true;
      return;
    }
    capturePasses++;
    _captureRun = _processCapture(capturePassGuard()).whenComplete(() {
      _captureRun = null;
      if (_captureAgain) {
        _captureAgain = false;
        processCapture();
      }
    });
  }

  Future<void> _processCapture(CapturePassGuard canProcess) async {
    final generation = datasetGeneration.value;
    try {
      final repository = CaptureRepository(db, boundary, datasetGeneration);
      try {
        await repository.syncNativeSources(captureBridge);
      } catch (e) {
        debugPrint('Orbit: capture source configuration failed: $e');
      }
      if (!canProcess() || !(await boundary.read(repository.config)).settings.enabled) return;
      await repository.drainAndProcess(captureBridge, canProcess: canProcess);
      await repository.reassess(expectedGeneration: generation, canProcess: canProcess);
      if (canProcess()) await captureAfterIntake?.call();
    } catch (e) {
      debugPrint('Orbit: capture processing failed: $e');
    }
  }

  /// Called once from startup; later calls are no-ops.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await _recover();
  }

  /// Retry after a failure (the gate's "Try again").
  Future<void> retry() async {
    if (startup.value is StartupRecoveryFailed) await _recover();
  }

  Future<void> _recover() async {
    startup.value = const StartupRecovering();
    try {
      if (!sampleMode) await boundary.mutate(storage.recoverBeforeStartup);
      settings.value = await settingsStore.load();
      startup.value = const StartupReady();
      if (!sampleMode) unawaited(_loadLedgerUpgradeNotice());
      processCapture();
    } catch (e) {
      debugPrint('Orbit: restore recovery failed: $e');
      startup.value = const StartupRecoveryFailed(
        'Orbit could not finish an interrupted restore. Your data has not been opened. Try again; if it keeps '
        'failing, keep the app installed and ask for help.',
      );
    }
  }
}

class _GatedGateway implements RestoreGateway {
  _GatedGateway(this.inner, this.runtime);
  final RestoreCoordinator inner;
  final OrbitRuntime runtime;
  @override
  Future<RestoreCommitResult> commit(String token) async {
    if (runtime.sampleMode) return const RestoreBlocked(sampleUnavailable);
    runtime._replacementsInProgress++;
    try {
      runtime._replacingDataset.value = true;
      final result = await inner.commit(token);
      if (result is RestoreRecoveryRequired) runtime.startup.value = StartupRecoveryFailed(result.reason);
      return result;
    } finally {
      if (--runtime._replacementsInProgress == 0) runtime._replacingDataset.value = false;
    }
  }

  @override
  void discard(String token) => inner.discard(token);
  @override
  Future<IntegrityReport> inspectCurrent() async {
    if (runtime.sampleMode) throw StateError(sampleUnavailable);
    return inner.inspectCurrent();
  }

  @override
  Future<PreparedRestore> prepare(RestoreCandidate candidate) async {
    if (runtime.sampleMode) throw StateError(sampleUnavailable);
    return inner.prepare(candidate);
  }

  @override
  Future<PreparedRestore> refresh(String token) async {
    if (runtime.sampleMode) throw StateError(sampleUnavailable);
    return inner.refresh(token);
  }
}
