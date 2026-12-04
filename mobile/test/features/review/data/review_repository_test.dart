import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/features/backup/data/restore_storage.dart';
import 'package:orbit/features/review/data/review_module.dart';
import 'package:orbit/features/review/data/review_repository.dart';
import 'package:orbit/features/review/domain/review_note.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show OrbitData, Currency;

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List value) async => value;
  @override
  Future<Uint8List> seal(Uint8List value) async => value;
}

class _Settings implements RestoreSettingsPort {
  @override
  Future<Settings> load() async => const Settings();
  @override
  Future<void> saveChecked(Settings settings) async {}
}

class _Undo implements RestoreUndoPort {
  @override
  Future<String> saveBaseline() async => 'synthetic-undo';
  @override
  void delete(String name) {}
}

const fingerprint = ReviewFingerprint(
  monthStartDay: 1,
  monthStartWeekend: 'none',
  income: 120000,
  spending: 58400,
  entryCount: 4,
  categories: {'food': 58400},
);

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late ReviewRepository repository;
  var now = 100;
  void listener() {}

  Future<void> until(bool Function() predicate) async {
    final limit = DateTime.now().add(const Duration(seconds: 5));
    while (!predicate()) {
      if (DateTime.now().isAfter(limit)) {
        fail('Review notes did not reach the expected state');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  setUp(() async {
    now = 100;
    tmp = Directory.systemTemp.createTempSync('orbit_review_test');
    db = OrbitDatabase(NativeDatabase.memory());
    runtime = await OrbitRuntime.create(
      db,
      tmp,
      settingsFile: MemoryKeyValueStore(),
      backupPrefs: MemoryKeyValueStore(),
      cipher: _Cipher(),
    );
    await runtime.start();
    repository = ReviewRepository(runtime, clock: () => now);
  });
  tearDown(() async {
    await repository.dispose();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  test(
    'note and marker round trip independently without changing the ledger',
    () async {
      final before = await OrbitDao(db).snapshot();
      await repository.saveNote(
        '2026-10',
        'Trip month',
        expectedDatasetGeneration: 0,
      );
      now = 200;
      await repository.markReviewed(
        '2026-10',
        fingerprint,
        expectedDatasetGeneration: 0,
      );
      expect((await repository.load('2026-10'))!.note, 'Trip month');
      now = 300;
      await repository.saveNote(
        '2026-10',
        'Updated note',
        expectedDatasetGeneration: 0,
      );
      final note = (await repository.load('2026-10'))!;
      expect(note.note, 'Updated note');
      expect(note.fingerprint, fingerprint);
      expect(note.reviewedAt, 200);
      expect(note.updatedAt, 300);
      final after = await OrbitDao(db).snapshot();
      expect(after.txs, before.txs);
      expect(after.accounts, before.accounts);
      expect(after.budgets, before.budgets);
    },
  );

  test('clearing an unreviewed note removes its row; clearing a reviewed note keeps totals', () async {
    await repository.saveNote('2026-10', 'Draft', expectedDatasetGeneration: 0);
    await repository.saveNote('2026-10', '', expectedDatasetGeneration: 0);
    expect(await repository.load('2026-10'), isNull);
    await repository.markReviewed(
      '2026-10',
      fingerprint,
      expectedDatasetGeneration: 0,
    );
    await repository.saveNote('2026-10', '', expectedDatasetGeneration: 0);
    expect((await repository.load('2026-10'))!.fingerprint, fingerprint);
  });

  test(
    'a save queued behind restore rechecks generation and writes nothing',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      final replacing = runtime.boundary.mutate(() async {
        entered.complete();
        await release.future;
        runtime.datasetGeneration.value++;
      });
      await entered.future;
      final save = repository.saveNote(
        '2026-10',
        'Stale draft',
        expectedDatasetGeneration: 0,
      );
      final refusal = expectLater(
        save,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('replaced'),
          ),
        ),
      );
      release.complete();
      await replacing;
      await refusal;
      expect(await repository.load('2026-10'), isNull);
    },
  );

  test('startup gate refuses saving and loading notes', () async {
    runtime.startup.value = const StartupRecovering();
    await expectLater(
      repository.saveNote('2026-10', 'No', expectedDatasetGeneration: 0),
      throwsStateError,
    );
    await expectLater(repository.load('2026-10'), throwsStateError);
    runtime.startup.value = const StartupReady();
    expect(await repository.load('2026-10'), isNull);
  });

  test('invalid note and fingerprint cannot overwrite saved notes', () async {
    await repository.saveNote('2026-10', 'Keep', expectedDatasetGeneration: 0);
    await expectLater(
      repository.saveNote('2026-10', 'x' * 4001, expectedDatasetGeneration: 0),
      throwsFormatException,
    );
    await expectLater(
      repository.saveNote('2026-13', 'No', expectedDatasetGeneration: 0),
      throwsFormatException,
    );
    await expectLater(
      repository.markReviewed(
        '2026-10',
        const ReviewFingerprint(
          monthStartDay: 0,
          monthStartWeekend: 'none',
          income: 0,
          spending: 0,
          entryCount: 0,
          categories: {},
        ),
        expectedDatasetGeneration: 0,
      ),
      throwsFormatException,
    );
    expect((await repository.load('2026-10'))!.note, 'Keep');
  });

  test('observed state refreshes on writes and generation changes, with no eager read', () async {
    expect(repository.state.value.loaded, isFalse);
    await repository.saveNote(
      '2026-10',
      'Before restore',
      expectedDatasetGeneration: 0,
    );
    expect(repository.state.value.loaded, isFalse);
    repository.state.addListener(listener);
    await until(() => repository.state.value.loaded);
    expect(repository.state.value.notes['2026-10']!.note, 'Before restore');
    await runtime.boundary.mutate(() async {
      await db.transaction(() => ReviewModule(db).replace(const {}));
      runtime.datasetGeneration.value++;
      expect(repository.state.value.loaded, isFalse);
    });
    await until(
      () => repository.state.value.loaded && repository.state.value.notes.isEmpty,
    );
    await repository.saveNote(
      '2026-11',
      'New dataset',
      expectedDatasetGeneration: 1,
    );
    await until(() => repository.state.value.notes.containsKey('2026-11'));
    repository.state.removeListener(listener);
  });

  test('registered backup module restores notes and missing older module clears them', () async {
    await repository.saveNote(
      '2026-10',
      'Synthetic backup note',
      expectedDatasetGeneration: 0,
    );
    await repository.markReviewed(
      '2026-10',
      fingerprint,
      expectedDatasetGeneration: 0,
    );
    final module = runtime.portableModules.singleWhere(
      (m) => m.name == ReviewModule.moduleName,
    );
    final rows = await PortableModules.backupRows(runtime.portableModules);
    final incoming = PortableModules.fromBackup(
      ReviewModule.moduleName,
      rows[ReviewModule.moduleName]!,
    );
    expect(incoming.findings, isEmpty);
    await db.transaction(() => module.replace(const {}));
    expect(await repository.load('2026-10'), isNull);
    await db.transaction(() => module.replace(incoming.rows));
    expect((await repository.load('2026-10'))!.fingerprint, fingerprint);
    // OrbitRestoreStorage replaces an absent module with this empty map for older backups.
    await db.transaction(() => module.replace(const {}));
    expect(await repository.load('2026-10'), isNull);
  });

  test('real restore protocol restores reviewed notes, then an older backup clears them', () async {
    const ledger = OrbitData(
      groups: [],
      accounts: [],
      categories: [],
      txs: [],
      recurring: [],
      currencies: [
        Currency(
          code: 'INR',
          name: 'Synthetic rupees',
          symbol: 'INR ',
          rate: 1,
          main: true,
        ),
      ],
    );
    const original = ReviewNote(
      month: '2026-10',
      note: 'Restored note',
      reviewedAt: 100,
      fingerprint: fingerprint,
      updatedAt: 100,
    );
    final incoming = ReviewModule.fromBackup([ReviewModule.toJson(original)]);
    final gateway = RestoreCoordinator(
      OrbitRestoreStorage(
        db,
        _Settings(),
        _Undo(),
        RestoreJournal(Directory('${tmp.path}/protocol-journal'), _Cipher()),
        runtime.boundary,
        modules: runtime.portableModules,
        clock: () => now,
        afterReplacementHook: (_) async => runtime.datasetGeneration.value++,
      ),
    );
    Future<void> restore(List<RestoreModuleSnapshot> modules) async {
      final prepared = await gateway.prepare(
        RestoreCandidate(
          'Synthetic backup',
          RestoreSnapshot(ledger, const Settings(), 0, modules: modules),
          true,
        ),
      );
      expect(await gateway.commit(prepared.token), isA<RestoreSuccess>());
    }

    repository.state.addListener(listener);
    await until(() => repository.state.value.loaded);
    await restore([incoming]);
    expect(runtime.datasetGeneration.value, 1);
    await until(
      () => repository.state.value.loaded && repository.state.value.notes.containsKey('2026-10'),
    );
    expect(repository.state.value.notes['2026-10'], original);
    await restore([]); // A 0.4.x backup has no review_notes section.
    expect(runtime.datasetGeneration.value, 2);
    await until(
      () => repository.state.value.loaded && repository.state.value.notes.isEmpty,
    );
    expect(await repository.load('2026-10'), isNull);
    repository.state.removeListener(listener);
  });

  test(
    'damaged restore rows are refused before deleting existing notes',
    () async {
      await repository.saveNote(
        '2026-10',
        'Keep',
        expectedDatasetGeneration: 0,
      );
      await expectLater(
        db.transaction(() => ReviewModule(db).replace({'2026-10': '{}'})),
        throwsFormatException,
      );
      expect((await repository.load('2026-10'))!.note, 'Keep');
    },
  );

  test(
    'a damaged stored row yields an error, never a loaded empty state',
    () async {
      await db.customStatement(
        "INSERT INTO monthly_review VALUES ('bad', '', NULL, NULL, 100)",
      );
      repository.state.addListener(listener);
      await until(() => repository.state.value.error != null);
      expect(repository.state.value.loaded, isFalse);
      await expectLater(ReviewModule(db).backupRows(), throwsStateError);
      repository.state.removeListener(listener);
    },
  );
}
