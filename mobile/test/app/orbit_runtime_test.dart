import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/onboarding/domain/setup_progress.dart';
import 'package:sqlite3/sqlite3.dart';

final _roomSql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('orbit_runtime');
    final raw = sqlite3.open('${tmp.path}/orbit.db');
    for (final line in _roomSql.split('\n')) {
      if (line.startsWith('CREATE') || line.startsWith('INSERT')) raw.execute(line);
    }
    raw.execute('PRAGMA user_version = 13');
    raw.close();
    db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  Future<OrbitRuntime> runtime() => OrbitRuntime.create(
    db,
    tmp,
    settingsFile: MemoryKeyValueStore(),
    backupPrefs: MemoryKeyValueStore(),
    cipher: _Cipher(),
  );

  test('clean start opens the gate', () async {
    final r = await runtime();
    expect(r.startup.value, isA<StartupRecovering>());
    await r.start();
    expect(r.startup.value, isA<StartupReady>());
  });

  test('a successful restore finishes local setup and discards the prior checkpoint', () async {
    final r = await runtime();
    await r.start();
    final progress = SetupProgress.start().advance(SetupStep.accounts);
    await r.settingsStore.saveSetupProgress(progress.encode());
    final snapshot = await r.storage.capture();
    final prepared = await r.gateway.prepare(RestoreCandidate('Synthetic restore', snapshot, true));
    expect(await r.gateway.commit(prepared.token), isA<RestoreSuccess>());
    expect(await r.settingsStore.setupDone(), isTrue);
    expect(await r.settingsStore.setupProgress(), isNull);
    expect(r.datasetGeneration.value, 1);
  });

  test('a damaged journal keeps the ledger closed and blocks backups; retry succeeds once it is resolved', () async {
    final dir = Directory('${tmp.path}/restore-journal')..createSync(recursive: true);
    final bad = File('${dir.path}/op.journal')..writeAsBytesSync([9, 9, 9]);
    final r = await runtime();
    await r.start();
    expect(r.startup.value, isA<StartupRecoveryFailed>());
    await expectLater(
      r.backups.runNow(),
      throwsA(isA<StateError>().having((e) => e.message, 'm', AutoBackup.restorePending)),
    );
    bad.deleteSync();
    await r.retry();
    expect(r.startup.value, isA<StartupReady>());
  });
}
